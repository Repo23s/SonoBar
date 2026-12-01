import AppKit
import CoreBluetooth
import Foundation
import IOBluetooth
import Observation
import os
import UserNotifications

private let connectLog = Logger(subsystem: "com.repo23s.sonobar", category: "connect")

/// Menu-bar model and the RFCOMM control link.
///
/// The socket sequence follows Budsy (MIT, Vedat Kılıç): CoreBluetooth is
/// created first so macOS can show the Bluetooth prompt, SDP is read from the
/// full record list (UUID-filtered queries fail silently since Ventura), and
/// the RFCOMM channel is confirmed with `isOpen` because the async open status
/// is not reliable. The bytes on that channel are Sony's, via `ControlSession`.
@Observable
@MainActor
final class HeadphoneController: NSObject {
    var isConnected = false
    var isConnecting = false
    var status = HeadphoneState()
    var model: HeadphoneModel?
    var deviceName: String?
    var connectionError: String?
    var bluetoothReady = false
    var autoConnectEnabled = true
    var page: PanelPage = .quick
    var logLines: [String] = []
    var demo = false

    var onAutoConnected: (() -> Void)?
    var statusLine = "Not connected"
    var candidates: [SonyCandidate] = []
    var savedPresets: [SavedEQPreset] = []
    var appRules: [AppRule] = []
    var appAutomationEnabled = false
    var lowBatteryAlertsEnabled = true
    var lowBatteryThreshold = 20
    var lowBatteryIncludeCase = false

    @ObservationIgnored private var session: ControlSession?
    @ObservationIgnored private var rfcommChannel: IOBluetoothRFCOMMChannel?
    @ObservationIgnored private var connectedDevice: IOBluetoothDevice?
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var connectNotification: IOBluetoothUserNotification?
    @ObservationIgnored private var nudgeTimer: Timer?
    @ObservationIgnored private var resendCount = 0
    @ObservationIgnored private var connectGeneration = 0
    @ObservationIgnored private var lastAutoAttempt = Date.distantPast
    @ObservationIgnored private var silentConnect = false
    @ObservationIgnored private let autoConnectCooldown: TimeInterval = 15
    @ObservationIgnored private var previousBattery = BatteryReading()
    @ObservationIgnored private var alertedLevels: [String: Int] = [:]
    @ObservationIgnored private var didAskForNotifications = false

    private static let alertsKey = "lowBatteryAlerts"
    private static let thresholdKey = "lowBatteryThreshold"
    private static let caseKey = "lowBatteryIncludeCase"
    private static let presetsKey = "savedEQPresets"
    private static let rulesKey = "appRules"
    private static let automationKey = "appAutomation"

    func start() {
        autoConnectEnabled = UserDefaults.standard.object(forKey: "autoConnect") as? Bool ?? true
        loadLibrary()
        requestNotificationPermission()
        observeFrontmostApp()
        central = CBCentralManager(delegate: self, queue: nil)
        nudgeTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.nudge() }
        }
    }

    func setAutoConnect(_ enabled: Bool) {
        autoConnectEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "autoConnect")
        if enabled { pollAutoConnect() }
    }

    func connectToPaired() {
        guard !demo else {
            report("Demo mode does not open a headset.", error: true)
            return
        }
        switch central?.state {
        case .unauthorized:
            report("Bluetooth permission denied. Allow SonoBar under System Settings → Privacy & Security → Bluetooth.", error: true)
            return
        case .poweredOff:
            report("Bluetooth is off.", error: true)
            return
        case .poweredOn:
            break
        default:
            report("Bluetooth isn’t ready yet. Allow SonoBar under System Settings → Privacy & Security → Bluetooth.", error: true)
            return
        }
        report("Looking for a paired Sony headset…", error: false)
        isConnecting = true
        Thread.detachNewThread { [weak self] in
            let found = Self.inventory()
            Task { @MainActor in
                self?.finishInventory(found)
            }
        }
    }

    func connectGeneric(_ candidate: SonyCandidate, generation: ProtocolGeneration) {
        let model: HeadphoneModel = generation == .v3 ? .genericV3 : .genericV2
        candidates = []
        report("Connecting to \(candidate.name) with protocol \(generation.rawValue)…", error: false)
        connect(device: candidate.device, model: model, silent: false)
    }

    func disconnect() {
        connectGeneration &+= 1
        rfcommChannel?.close()
        rfcommChannel = nil
        if !demo { connectedDevice?.closeConnection() }
        connectedDevice = nil
        session = nil
        isConnected = false
        isConnecting = false
        demo = false
        model = nil
        deviceName = nil
        status = HeadphoneState()
        page = .quick
        candidates = []
        previousBattery = BatteryReading()
        alertedLevels = [:]
        report("Disconnected.", error: false)
    }

    func pollAutoConnect() {
        guard autoConnectEnabled, bluetoothReady, !demo, !isConnected, !isConnecting else { return }
        guard Date().timeIntervalSince(lastAutoAttempt) >= autoConnectCooldown else { return }
        guard let match = preferredDevice() else { return }
        lastAutoAttempt = Date()
        connect(device: match.0, model: match.1, silent: true)
    }

    func prepareForSleep() {
        guard !demo else { return }
        log("sleep: closing control channel")
        connectGeneration &+= 1
        rfcommChannel?.close()
        rfcommChannel = nil
        session = nil
        isConnected = false
        isConnecting = false
    }

    func resumeAfterWake() {
        guard !demo else { return }
        lastAutoAttempt = Date().addingTimeInterval(5 - autoConnectCooldown)
    }

    func enterDemo(_ model: HeadphoneModel) {
        disconnect()
        demo = true
        self.model = model
        deviceName = model.displayName
        let session = ControlSession(model: model)
        self.session = session
        let generation: [UInt8] = model.generation == .v1
            ? [0x01, 0x00, 0x70, 0x00]
            : [0x01, 0x00, 0x03, 0x00, 0x20, 0x16, 0x00, 0x00]
        push(generation, to: session)
        if model.isEarbud {
            push([0x23, 0x01, 0x4E, 0x00, 0x46, 0x01], to: session)
            push([0x23, 0x02, 0x64, 0x00], to: session)
        } else {
            push([model.generation == .v1 ? 0x11 : 0x23, 0x00, 0x4C, 0x00], to: session)
        }
        if model.generation == .v1 {
            push([0x67, 0x02, 0x01, 0x02, 0x02, 0x01, 0x00, 0x0A], to: session)
            push([0x57, 0x01, 0x16, 0x00], to: session)
            push([0xE7, 0x02, 0x00, 0x01], to: session)
            push([0xF7, 0x05, 0x00, 0x00], to: session)
            push([0xF7, 0x04, 0x01, 0x11, 0x00], to: session)
        } else if model.generation == .v3 {
            push([0x69, 0x19, 0x01, 0x01, 0x00, 0x00, 0x14, 0x00, 0x00], to: session)
            let preset: UInt8 = 0x30
            push([0x57, 0x00, preset, 0x00], to: session)
            push([0xE7, 0x01, 0x01], to: session)
            push([0xF7, 0x0C, 0x01, 0x01], to: session)
            push([0x27, 0x05, 0x11, 0x00], to: session)
        } else {
            push([0x67, 0x17, 0x01, 0x01, 0x00, 0x00, 0x14], to: session)
            if model.supportsAutoAmbient {
                push([0x69, 0x19, 0x01, 0x01, 0x00, 0x00, 0x14, 0x01, 0x00], to: session)
            }
            let preset: UInt8 = model == .wh1000xm6 ? 0x30 : 0x10
            push([0x57, 0x00, preset, 0x00], to: session)
            push([0xE7, 0x01, 0x01], to: session)
            push([0xF7, 0x0C, 0x01, 0x01], to: session)
            push([0x27, 0x05, 0x11, 0x00], to: session)
        }
        push([0x05, 0x02, 0x05] + Array("2.0.0".utf8), to: session)
        isConnected = true
        refresh()
        log("demo: \(model.displayName)")
    }

    func setNoise(_ mode: NoiseMode) {
        var noise = status.noise ?? NoiseState(mode: mode, ambientLevel: 10, focusOnVoice: false)
        noise.mode = mode
        send(.noise(noise))
    }

    func setAmbientLevel(_ level: Int) {
        var noise = status.noise ?? NoiseState(mode: .ambient, ambientLevel: level, focusOnVoice: false)
        noise.mode = .ambient
        noise.ambientLevel = level
        send(.noise(noise))
    }

    func setFocusOnVoice(_ enabled: Bool) {
        var noise = status.noise ?? NoiseState(mode: .ambient, ambientLevel: 10, focusOnVoice: enabled)
        noise.focusOnVoice = enabled
        send(.noise(noise))
    }

    func setAutoAmbient(_ enabled: Bool) {
        send(.autoAmbient(enabled))
    }

    func setEqualizer(_ preset: EqualizerPreset) {
        send(.equalizer(preset, bands: status.equalizer?.bands ?? []))
    }

    func setBands(_ bands: [Int]) {
        send(.equalizer(.custom, bands: bands))
    }

    func setDSEE(_ enabled: Bool) { send(.dsee(enabled)) }
    func setSpeakToChat(_ enabled: Bool) { send(.speakToChat(enabled)) }

    func setSpeakSensitivity(_ sensitivity: SpeakSensitivity) {
        let timeout = status.speakTimeout ?? .standard
        send(.speakToChatConfig(sensitivity, timeout))
    }

    func setSpeakTimeout(_ timeout: SpeakTimeout) {
        let sensitivity = status.speakSensitivity ?? .auto
        send(.speakToChatConfig(sensitivity, timeout))
    }

    func setAutoPowerOff(_ mode: AutoPowerOff) { send(.autoPowerOff(mode)) }

    func switchMultipoint(to device: MultipointDevice) {
        log("multipoint switch \(device.name)")
        send(.switchMultipoint(address: device.addressBytes))
    }

    func setMultipointConnected(_ connected: Bool, device: MultipointDevice) {
        log("multipoint \(connected ? "connect" : "disconnect") \(device.name)")
        send(.setMultipointConnected(address: device.addressBytes, connected: connected))
    }

    func setLowBatteryAlerts(_ enabled: Bool) {
        lowBatteryAlertsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.alertsKey)
        if enabled { previousBattery = status.battery }
        log("low-battery alerts \(enabled ? "on" : "off")")
    }

    func setLowBatteryThreshold(_ value: Int) {
        lowBatteryThreshold = min(50, max(5, value))
        UserDefaults.standard.set(lowBatteryThreshold, forKey: Self.thresholdKey)
    }

    func setLowBatteryIncludeCase(_ enabled: Bool) {
        lowBatteryIncludeCase = enabled
        UserDefaults.standard.set(enabled, forKey: Self.caseKey)
    }

    func savePreset(name: String, bands: [Int]) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, bands.count == 10 else { return }
        if let index = savedPresets.firstIndex(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            savedPresets[index].bands = bands
        } else {
            savedPresets.append(SavedEQPreset(id: UUID(), name: trimmed, bands: bands))
        }
        persistLibrary()
        log("saved equalizer preset \(trimmed)")
    }

    func renamePreset(_ preset: SavedEQPreset, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = savedPresets.firstIndex(where: { $0.id == preset.id }) else { return }
        savedPresets[index].name = trimmed
        persistLibrary()
    }

    func deletePreset(_ preset: SavedEQPreset) {
        savedPresets.removeAll { $0.id == preset.id }
        appRules.removeAll { $0.presetID == preset.id && $0.mode == nil }
        persistLibrary()
    }

    func applyPreset(_ preset: SavedEQPreset) {
        log("apply equalizer preset \(preset.name)")
        setBands(preset.bands)
    }

    func setAppAutomation(_ enabled: Bool) {
        appAutomationEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.automationKey)
    }

    func addAppRule(bundleID: String, presetID: UUID?, mode: NoiseMode?) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, presetID != nil || mode != nil else { return }
        appRules.removeAll { $0.bundleID.caseInsensitiveCompare(trimmed) == .orderedSame }
        appRules.append(AppRule(id: UUID(), bundleID: trimmed, presetID: presetID, mode: mode))
        persistLibrary()
        log("app rule \(trimmed)")
    }

    func deleteAppRule(_ rule: AppRule) {
        appRules.removeAll { $0.id == rule.id }
        persistLibrary()
    }

    func copyDiagnostics() {
        let text = ([
            "SonoBar \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0")",
            "Model: \(model?.displayName ?? "none")",
            "Device: \(deviceName ?? "none")",
            "Protocol: \(status.generation?.rawValue ?? "unknown")",
            "Connected: \(isConnected)",
        ] + logLines).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func send(_ request: HostRequest) {
        guard let session, isConnected else { return }
        session.enqueue(request)
        refresh()
        flush()
    }

    private func push(_ payload: [UInt8], to session: ControlSession) {
        let frame = Frame(dataType: Frame.DataType.command, sequence: 0, payload: payload).encoded()
        _ = session.receive(frame)
    }

    private func refresh() {
        let previousDevices = status.multipointDevices.count
        let previousSupport = status.multipointSupported
        if let session { status = session.state }
        if status.multipointSupported != previousSupport || status.multipointDevices.count != previousDevices {
            let supported = status.multipointSupported.map { $0 ? "yes" : "no" } ?? "unknown"
            log("multipoint supported=\(supported) devices=\(status.multipointDevices.count)")
        }
        noteBattery(status.battery)
    }

    private func connect(device: IOBluetoothDevice, model: HeadphoneModel, silent: Bool) {
        if isConnected {
            if !silent { report("Already connected to \(deviceName ?? model.displayName).", error: false) }
            return
        }
        if isConnecting {
            if !silent { report("Already connecting to \(deviceName ?? model.displayName).", error: false) }
            return
        }
        isConnecting = true
        silentConnect = silent
        if !silent { connectionError = nil }
        self.model = model
        deviceName = device.name ?? model.displayName
        connectGeneration &+= 1
        let generation = connectGeneration
        let uuids = model.serviceUUIDCandidates
        report("Connecting to \(deviceName ?? model.displayName)…", error: false)
        log("connecting to \(deviceName ?? model.displayName) via \(model.serviceUUID) protocol \(model.generation.rawValue)")
        Thread.detachNewThread { [weak self] in
            let resolved = Self.resolveChannel(device: device, uuidStrings: uuids)
            Task { @MainActor in
                guard let self, self.connectGeneration == generation else { return }
                guard let channelID = resolved else {
                    self.failConnect("RFCOMM channel not found. The headphones need to be paired and connected for audio.")
                    return
                }
                self.openChannel(device: device, channelID: channelID, generation: generation)
            }
        }
    }

    private func openChannel(device: IOBluetoothDevice, channelID: BluetoothRFCOMMChannelID, generation: Int) {
        var channel: IOBluetoothRFCOMMChannel?
        _ = device.openRFCOMMChannelAsync(&channel, withChannelID: channelID, delegate: self)
        rfcommChannel = channel
        connectedDevice = device
        Task { @MainActor in
            for _ in 0..<80 {
                try? await Task.sleep(for: .milliseconds(100))
                guard self.connectGeneration == generation else { return }
                if self.isConnected { return }
                if self.rfcommChannel?.isOpen() == true {
                    self.markConnected()
                    return
                }
            }
            guard self.connectGeneration == generation, self.isConnecting else { return }
            self.failConnect("RFCOMM channel not found. The control channel did not open. Audio can still play; try again in a few seconds.")
        }
    }

    private func markConnected() {
        guard !isConnected else { return }
        isConnecting = false
        isConnected = true
        connectionError = nil
        resendCount = 0
        let active = model ?? .wh1000xm5
        statusLine = "Connected to \(deviceName ?? active.displayName)."
        let session = ControlSession(model: active)
        self.session = session
        session.start()
        log("control channel open, \(active.displayName), \(active.generation.rawValue)")
        flush()
        if silentConnect {
            silentConnect = false
            onAutoConnected?()
        }
    }

    private func failConnect(_ message: String) {
        isConnecting = false
        rfcommChannel?.close()
        rfcommChannel = nil
        let silent = silentConnect
        silentConnect = false
        if silent {
            log(message)
        } else {
            report(message, error: true)
        }
    }

    private func report(_ message: String, error: Bool) {
        statusLine = message
        connectionError = error ? message : nil
        log(message)
    }

    private func finishInventory(_ found: [PairedSnapshot]) {
        isConnecting = false
        let summary = found.map { item in
            let model = item.model?.rawValue ?? "none"
            return "\(item.name) vendor=\(String(format: "%04X", item.vendorID)) pid=\(String(format: "%04X", item.productID)) audio=\(item.audioConnected) model=\(model)"
        }.joined(separator: "; ")
        log("paired scan: \(found.count) device(s). \(summary)")
        let known = found.filter { $0.model != nil }
        if let match = known.first(where: \.audioConnected) ?? known.first, let model = match.model {
            candidates = []
            connect(device: match.device, model: model, silent: false)
            return
        }
        let sony = found.filter { HeadphoneModel.isSonyVendor($0.vendorID) }
        candidates = sony.map { item in
            SonyCandidate(
                id: item.address,
                name: item.name.isEmpty ? "Sony headset" : item.name,
                productID: item.productID,
                device: item.device
            )
        }
        if found.isEmpty {
            report("Pair the headphones in System Settings → Bluetooth first. SonoBar uses the audio connection macOS already has.", error: true)
        } else if sony.isEmpty {
            report("Unsupported model. No paired Sony headset was found.", error: true)
        } else {
            report("Unsupported model. Try generic protocol v2 or v3.", error: true)
        }
    }

    private func flush() {
        guard let session, let channel = rfcommChannel, channel.isOpen() else { return }
        guard let frame = session.takeOutgoing() else { return }
        write(frame, to: channel)
        resendCount = 0
    }

    private func nudge() {
        guard isConnected, !demo, session?.isWaitingForAck == true else {
            resendCount = 0
            return
        }
        resendCount += 1
        if resendCount > 3 {
            if session?.giveUpUnansweredTable2() == true {
                log("gave up on an unanswered multipoint command")
                refresh()
                flush()
            }
            resendCount = 0
            return
        }
        guard let frame = session?.resendInFlight(), let channel = rfcommChannel else { return }
        log("resending unanswered command (\(resendCount))")
        write(frame, to: channel)
    }

    private func write(_ bytes: [UInt8], to channel: IOBluetoothRFCOMMChannel) {
        guard !bytes.isEmpty else { return }
        let limit = max(1, Int(channel.getMTU()))
        let count = bytes.count
        var mutable = bytes
        mutable.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var offset = 0
            while offset < count {
                let size = min(limit, count - offset)
                channel.writeSync(base.advanced(by: offset), length: UInt16(size))
                offset += size
            }
        }
    }

    private func preferredDevice() -> (IOBluetoothDevice, HeadphoneModel)? {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return nil }
        let matches = paired.compactMap { device -> (IOBluetoothDevice, HeadphoneModel)? in
            guard let model = HeadphoneModel.detect(name: device.name ?? "") else { return nil }
            return (device, model)
        }
        return matches.first { $0.0.isConnected() } ?? matches.first
    }

    private func loadLibrary() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.alertsKey) != nil {
            lowBatteryAlertsEnabled = defaults.bool(forKey: Self.alertsKey)
        }
        if defaults.object(forKey: Self.thresholdKey) != nil {
            lowBatteryThreshold = defaults.integer(forKey: Self.thresholdKey)
        }
        lowBatteryIncludeCase = defaults.bool(forKey: Self.caseKey)
        appAutomationEnabled = defaults.bool(forKey: Self.automationKey)
        if let data = defaults.data(forKey: Self.presetsKey),
           let decoded = try? JSONDecoder().decode([SavedEQPreset].self, from: data) {
            savedPresets = decoded
        }
        if let data = defaults.data(forKey: Self.rulesKey),
           let decoded = try? JSONDecoder().decode([AppRule].self, from: data) {
            appRules = decoded
        }
    }

    private func persistLibrary() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(savedPresets) {
            defaults.set(data, forKey: Self.presetsKey)
        }
        if let data = try? JSONEncoder().encode(appRules) {
            defaults.set(data, forKey: Self.rulesKey)
        }
    }

    private func requestNotificationPermission() {
        guard !didAskForNotifications else { return }
        didAskForNotifications = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            Task { @MainActor in
                if let error {
                    self.log("notification permission error \(error.localizedDescription)")
                } else {
                    self.log("notification permission \(granted ? "granted" : "denied")")
                }
            }
        }
    }

    private func observeFrontmostApp() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self?.frontmostAppChanged(app?.bundleIdentifier)
            }
        }
    }

    private func frontmostAppChanged(_ bundleID: String?) {
        guard appAutomationEnabled, isConnected, let bundleID else { return }
        guard let rule = appRules.first(where: { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }) else { return }
        log("frontmost app \(bundleID)")
        if let mode = rule.mode {
            setNoise(mode)
        }
        if let presetID = rule.presetID, let preset = savedPresets.first(where: { $0.id == presetID }) {
            applyPreset(preset)
        }
    }

    private func noteBattery(_ battery: BatteryReading) {
        defer { previousBattery = battery }
        guard lowBatteryAlertsEnabled, isConnected else { return }
        var tracker = BatteryAlertTracker(
            threshold: lowBatteryThreshold,
            includeCase: lowBatteryIncludeCase,
            lastAlerted: alertedLevels
        )
        let drops = tracker.drops(from: previousBattery, to: battery)
        alertedLevels = tracker.lastAlerted
        for drop in drops {
            log("low battery \(drop.place.rawValue) \(drop.level)%")
            postBatteryAlert(drop)
        }
    }

    private func postBatteryAlert(_ alert: BatteryAlert) {
        let place: String
        switch alert.place {
        case .single: place = "Headphones"
        case .left: place = "Left earbud"
        case .right: place = "Right earbud"
        case .case: place = "Case"
        }
        let content = UNMutableNotificationContent()
        content.title = "SonoBar"
        content.body = "\(place) at \(alert.level)%"
        let request = UNNotificationRequest(
            identifier: "battery-\(alert.place.rawValue)-\(alert.level)-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                connectLog.error("notification failed \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func log(_ line: String) {
        connectLog.info("\(line, privacy: .public)")
        let stamp = ISO8601DateFormatter().string(from: Date())
        logLines.append("\(stamp)  \(line)")
        if logLines.count > 80 { logLines.removeFirst(logLines.count - 80) }
    }

    /// Runs off the main thread. PnP ids often stay zero until an SDP query.
    private nonisolated static func inventory() -> [PairedSnapshot] {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else {
            return []
        }
        var snapshots: [PairedSnapshot] = []
        for device in paired {
            let name = device.name ?? ""
            if HeadphoneModel.isLowEnergyName(name) { continue }
            var vendor = pnp(device, key: "PnPVendorID")
            var product = pnp(device, key: "PnPProductID")
            if HeadphoneModel.detect(name: name) == nil && vendor == 0 {
                _ = device.performSDPQuery(nil)
                for _ in 0..<10 {
                    vendor = pnp(device, key: "PnPVendorID")
                    product = pnp(device, key: "PnPProductID")
                    if vendor != 0 { break }
                    Thread.sleep(forTimeInterval: 0.2)
                }
            }
            let model = HeadphoneModel.detect(name: name, vendorID: vendor, productID: product)
            snapshots.append(PairedSnapshot(
                device: device,
                name: name,
                address: (device.value(forKey: "addressString") as? String) ?? name,
                vendorID: vendor,
                productID: product,
                audioConnected: device.isConnected(),
                model: model
            ))
        }
        return snapshots
    }

    private nonisolated static func pnp(_ device: IOBluetoothDevice, key: String) -> UInt16 {
        (device.value(forKey: key) as? NSNumber)?.uint16Value ?? 0
    }

    /// Runs off the main thread. `openConnection` can block, and the service
    /// record often shows up a few seconds after the audio link.
    private nonisolated static func resolveChannel(
        device: IOBluetoothDevice,
        uuidStrings: [String]
    ) -> BluetoothRFCOMMChannelID? {
        if !device.isConnected() {
            _ = device.openConnection()
        }
        let uuids: [(String, IOBluetoothSDPUUID)] = uuidStrings.map { string in
            let bytes = uuidBytes(string)
            return (string, IOBluetoothSDPUUID(bytes: bytes, length: bytes.count))
        }
        if let found = channelID(on: device, uuids: uuids) { return found }
        _ = device.performSDPQuery(nil)
        for _ in 0..<40 {
            Thread.sleep(forTimeInterval: 0.2)
            if let found = channelID(on: device, uuids: uuids) { return found }
        }
        return nil
    }

    private nonisolated static func channelID(
        on device: IOBluetoothDevice,
        uuids: [(String, IOBluetoothSDPUUID)]
    ) -> BluetoothRFCOMMChannelID? {
        for (_, uuid) in uuids {
            guard let record = device.getServiceRecord(for: uuid) else { continue }
            var channel: BluetoothRFCOMMChannelID = 0
            if record.getRFCOMMChannelID(&channel) == kIOReturnSuccess {
                return channel
            }
        }
        return nil
    }

    private nonisolated static func uuidBytes(_ uuid: String) -> [UInt8] {
        var bytes: [UInt8] = []
        let hex = uuid.replacingOccurrences(of: "-", with: "")
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            if let byte = UInt8(hex[index..<next], radix: 16) { bytes.append(byte) }
            index = next
        }
        return bytes
    }

    @objc nonisolated func deviceDidConnect(
        _ notification: IOBluetoothUserNotification?,
        device: IOBluetoothDevice?
    ) {
        let name = device?.name ?? ""
        Task { @MainActor in
            guard HeadphoneModel.detect(name: name) != nil else { return }
            self.lastAutoAttempt = .distantPast
            self.pollAutoConnect()
        }
    }
}

extension HeadphoneController: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            switch state {
            case .poweredOn:
                self.bluetoothReady = true
                self.connectionError = nil
                if self.connectNotification == nil {
                    self.connectNotification = IOBluetoothDevice.register(
                        forConnectNotifications: self,
                        selector: #selector(self.deviceDidConnect(_:device:))
                    )
                }
                self.pollAutoConnect()
            case .unauthorized:
                self.bluetoothReady = false
                self.report("Bluetooth permission denied. Allow SonoBar under System Settings → Privacy & Security → Bluetooth.", error: true)
            case .poweredOff:
                self.bluetoothReady = false
                self.report("Bluetooth is off.", error: true)
            default:
                self.bluetoothReady = false
            }
        }
    }
}

extension HeadphoneController: IOBluetoothRFCOMMChannelDelegate {
    nonisolated func rfcommChannelOpenComplete(
        _ rfcommChannel: IOBluetoothRFCOMMChannel!,
        status error: IOReturn
    ) {
        Task { @MainActor in
            if error == kIOReturnSuccess || rfcommChannel?.isOpen() == true {
                self.rfcommChannel = rfcommChannel
                self.markConnected()
            }
        }
    }

    nonisolated func rfcommChannelData(
        _ rfcommChannel: IOBluetoothRFCOMMChannel!,
        data dataPointer: UnsafeMutableRawPointer!,
        length dataLength: Int
    ) {
        guard dataPointer != nil, dataLength > 0 else { return }
        let received = Array(UnsafeBufferPointer(
            start: dataPointer.assumingMemoryBound(to: UInt8.self),
            count: dataLength
        ))
        Task { @MainActor in
            guard let session = self.session else { return }
            let acks = session.receive(received)
            if let channel = self.rfcommChannel, !acks.isEmpty {
                self.write(acks, to: channel)
            }
            self.refresh()
            self.flush()
        }
    }

    nonisolated func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        Task { @MainActor in
            guard !self.demo else { return }
            self.isConnected = false
            self.rfcommChannel = nil
            self.session = nil
            self.log("control channel closed")
        }
    }
}

struct SavedEQPreset: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var bands: [Int]
}

struct AppRule: Identifiable, Codable, Equatable {
    var id: UUID
    var bundleID: String
    var presetID: UUID?
    var mode: NoiseMode?
}

struct SonyCandidate: Identifiable {
    let id: String
    let name: String
    let productID: UInt16
    let device: IOBluetoothDevice
}

struct PairedSnapshot {
    let device: IOBluetoothDevice
    let name: String
    let address: String
    let vendorID: UInt16
    let productID: UInt16
    let audioConnected: Bool
    let model: HeadphoneModel?
}

enum PanelPage: String, Equatable {
    case quick
    case sound
    case equalizer
    case power
    case about
    case devices
}
