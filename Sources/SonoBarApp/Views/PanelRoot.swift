import SwiftUI

struct PanelRoot: View {
    var headphones: HeadphoneController
    var relayout: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch headphones.page {
            case .quick:
                QuickPanel(headphones: headphones)
            case .sound:
                DetailPage(title: "Sound", back: { headphones.page = .quick }) {
                    SoundPage(headphones: headphones)
                }
            case .equalizer:
                DetailPage(title: "Equalizer", back: { headphones.page = .quick }) {
                    EqualizerPage(headphones: headphones)
                }
            case .power:
                DetailPage(title: "Power", back: { headphones.page = .quick }) {
                    PowerPage(headphones: headphones)
                }
            case .about:
                DetailPage(title: "About", back: { headphones.page = .quick }) {
                    AboutPage(headphones: headphones)
                }
            case .devices:
                DetailPage(title: "Devices", back: { headphones.page = .quick }) {
                    DevicesPage(headphones: headphones)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
        .padding(8)
        .onAppear(perform: relayout)
        .onChange(of: headphones.page) { _, _ in relayout() }
        .onChange(of: headphones.isConnected) { _, _ in relayout() }
        .onChange(of: headphones.isConnecting) { _, _ in relayout() }
        .onChange(of: headphones.statusLine) { _, _ in relayout() }
        .onChange(of: headphones.connectionError) { _, _ in relayout() }
        .onChange(of: headphones.candidates.count) { _, _ in relayout() }
    }
}

private struct QuickPanel: View {
    var headphones: HeadphoneController

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if !headphones.isConnected || headphones.connectionError != nil {
                Text(headphones.statusLine)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(headphones.connectionError == nil ? Color.secondary : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }
            if headphones.isConnected {
                batterySection
                noiseSection
                link("Sound", subtitle: soundSubtitle, page: .sound)
                link("Equalizer", subtitle: headphones.status.equalizer?.preset.title ?? "Preset", page: .equalizer)
                link("Power", subtitle: headphones.status.autoPowerOff?.title ?? "Auto off", page: .power)
                if headphones.status.multipointSupported == true {
                    link("Devices", subtitle: deviceSubtitle, page: .devices)
                }
            } else {
                disconnected
            }
            Divider().padding(.horizontal, 10).padding(.vertical, 6)
            link("About", subtitle: "Budsy credit, protocol, diagnostics", page: .about)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: headphones.model?.symbolName ?? "headphones")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.accentColor))
            VStack(alignment: .leading, spacing: 2) {
                Text(headphones.deviceName ?? "Sony headphones")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(connectionLine)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private var connectionLine: String {
        if headphones.demo { return "Demo · not a live headset" }
        if headphones.isConnected {
            let generation = headphones.status.generation?.rawValue.uppercased() ?? headphones.model?.generation.rawValue.uppercased() ?? ""
            return "Connected\(generation.isEmpty ? "" : " · protocol \(generation)")"
        }
        if headphones.isConnecting { return "Opening the control channel…" }
        return "Not connected"
    }

    private var deviceSubtitle: String {
        let playing = headphones.status.multipointDevices.first { $0.isPlaying }?.name
        if let playing { return "Playing from \(playing)" }
        let connected = headphones.status.multipointDevices.filter(\.isConnected).count
        return connected == 0 ? "Paired devices" : "\(connected) connected"
    }

    @ViewBuilder
    private var batterySection: some View {
        sectionTitle("Battery")
        let battery = headphones.status.battery
        if headphones.model?.showsSingleBattery == true {
            batteryLine("Headphones", level: battery.single, charging: battery.singleCharging)
        }
        if headphones.model?.showsPerBudBattery == true {
            batteryLine("Left", level: battery.left, charging: battery.leftCharging)
            batteryLine("Right", level: battery.right, charging: battery.rightCharging)
        }
        if headphones.model?.showsCaseBattery == true {
            batteryLine("Case", level: battery.caseLevel, charging: battery.caseCharging)
        }
    }

    private func batteryLine(_ title: String, level: Int?, charging: Bool) -> some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            Text(batteryValue(level, charging: charging))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 26)
    }

    private func batteryValue(_ level: Int?, charging: Bool) -> String {
        guard let level else { return "—" }
        return charging ? "\(level)% · charging" : "\(level)%"
    }

    private var soundSubtitle: String {
        var parts: [String] = []
        if let noise = headphones.status.noise { parts.append(noise.mode.title) }
        if headphones.status.dseeEnabled == true { parts.append("DSEE") }
        if headphones.status.speakToChat == true { parts.append("Speak-to-chat") }
        return parts.isEmpty ? "Noise cancelling and extras" : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var noiseSection: some View {
        if let model = headphones.model, model.supportsNoiseControl {
            sectionTitle("Listening")
            ForEach(modes(for: model)) { mode in
                CheckRow(title: mode.title, checked: headphones.status.noise?.mode == mode) {
                    headphones.setNoise(mode)
                }
            }
            if headphones.status.noise?.mode == .ambient, model.supportsAmbientLevel {
                AmbientSlider(headphones: headphones)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
            }
        }
    }

    private func modes(for model: HeadphoneModel) -> [NoiseMode] {
        var modes: [NoiseMode] = [.noiseCancelling, .ambient, .off]
        if model.supportsWindReduction { modes.insert(.wind, at: 2) }
        return modes
    }

    private var disconnected: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pair the headphones with this Mac, then connect them for audio. SonoBar opens Sony’s control channel next to that link. It does not replace the audio driver.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: headphones.connectToPaired) {
                Text(headphones.isConnecting ? "Connecting…" : "Connect")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(headphones.isConnecting)
            Toggle("Connect when the headphones appear", isOn: Binding(
                get: { headphones.autoConnectEnabled },
                set: { headphones.setAutoConnect($0) }
            ))
            .font(.system(size: 12))
            .toggleStyle(.switch)
            if !headphones.candidates.isEmpty {
                ForEach(headphones.candidates) { candidate in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(candidate.name)
                            .font(.system(size: 12, weight: .semibold))
                        Text(String(format: "Sony PID %04X", candidate.productID))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Button("Try generic protocol v2") {
                            headphones.connectGeneric(candidate, generation: .v2)
                        }
                        .buttonStyle(.bordered)
                        Button("Try generic protocol v3") {
                            headphones.connectGeneric(candidate, generation: .v3)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.top, 6)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.top, 2)
            .padding(.bottom, 2)
    }

    private func link(_ title: String, subtitle: String, page: PanelPage) -> some View {
        Button {
            headphones.page = page
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13))
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct AmbientSlider: View {
    var headphones: HeadphoneController
    @State private var level: Double = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Ambient level").font(.system(size: 12))
                Spacer()
                Text("\(Int(level))").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Slider(value: $level, in: 0...20, step: 1) { editing in
                if !editing { headphones.setAmbientLevel(Int(level)) }
            }
        }
        .onAppear { level = Double(headphones.status.noise?.ambientLevel ?? 10) }
        .onChange(of: headphones.status.noise?.ambientLevel) { _, newValue in
            if let newValue { level = Double(newValue) }
        }
    }
}

private struct DetailPage<Content: View>: View {
    let title: String
    let back: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button(action: back) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Text(title).font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    content()
                }
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 480)
        }
    }
}

private struct SoundPage: View {
    var headphones: HeadphoneController

    var body: some View {
        if let model = headphones.model {
            if model.supportsFocusOnVoice {
                ToggleRow(title: "Focus on voice", subtitle: "Heard while ambient sound is on") {
                    headphones.status.noise?.focusOnVoice ?? false
                } set: { headphones.setFocusOnVoice($0) }
            }
            if model.supportsSpeakToChat {
                ToggleRow(title: "Speak-to-chat", subtitle: "Pauses your audio when you talk") {
                    headphones.status.speakToChat ?? false
                } set: { headphones.setSpeakToChat($0) }
            }
            if model.supportsSpeakToChatConfig {
                Text("Sensitivity")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                ForEach(SpeakSensitivity.allCases) { sensitivity in
                    CheckRow(title: sensitivity.title, checked: headphones.status.speakSensitivity == sensitivity) {
                        headphones.setSpeakSensitivity(sensitivity)
                    }
                }
                Text("Resume after")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                ForEach(SpeakTimeout.allCases) { timeout in
                    CheckRow(title: timeout.title, checked: headphones.status.speakTimeout == timeout) {
                        headphones.setSpeakTimeout(timeout)
                    }
                }
            }
            if model.supportsAutoAmbient {
                ToggleRow(title: "Auto ambient", subtitle: "WH-1000XM6 adjusts ambient sound on its own") {
                    headphones.status.noise?.autoAmbient ?? false
                } set: { headphones.setAutoAmbient($0) }
            }
            if model.supportsDSEE {
                ToggleRow(title: "DSEE", subtitle: "Upscales compressed audio") {
                    headphones.status.dseeEnabled ?? false
                } set: { headphones.setDSEE($0) }
            }
            if !model.supportsAutoAmbient {
                Footnote(text: "Adaptive Sound Control in Sony’s phone app uses the phone’s sensors. It is not a command on this headset, so SonoBar does not show a switch for it.")
            }
        } else {
            Footnote(text: "Connect a headset to change sound settings.")
        }
    }
}

private struct EqualizerPage: View {
    var headphones: HeadphoneController

    var body: some View {
        if let model = headphones.model {
            ForEach(model.equalizer.presets) { preset in
                CheckRow(title: preset.title, checked: headphones.status.equalizer?.preset == preset) {
                    headphones.setEqualizer(preset)
                }
            }
            if headphones.status.equalizer?.preset == .custom || headphones.status.equalizer?.bands.isEmpty == false {
                BandEditor(headphones: headphones, profile: model.equalizer)
            } else {
                Footnote(text: "Choose Custom to edit the band sliders.")
            }
            if model.supportsTenBandPresets {
                SavedPresetEditor(headphones: headphones)
            }
        } else {
            Footnote(text: "Connect a headset to change the equalizer.")
        }
    }
}

private struct BandEditor: View {
    var headphones: HeadphoneController
    var profile: EqualizerProfile
    @State private var bands: [Double] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(profile.bandLabels.indices, id: \.self) { index in
                if bands.indices.contains(index) {
                    HStack {
                        Text(profile.bandLabels[index])
                            .font(.system(size: 11))
                            .frame(width: 78, alignment: .leading)
                        Slider(value: $bands[index], in: Double(profile.gainRange.lowerBound)...Double(profile.gainRange.upperBound), step: 1)
                        Text("\(Int(bands[index]))")
                            .font(.system(size: 11).monospacedDigit())
                            .frame(width: 28, alignment: .trailing)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Button("Apply custom curve") {
                headphones.setBands(bands.map { Int($0.rounded()) })
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .onAppear(perform: load)
        .onChange(of: headphones.status.equalizer?.bands) { _, _ in load() }
    }

    private func load() {
        let stored = headphones.status.equalizer?.bands ?? []
        bands = (0..<profile.bandCount).map { index in
            Double(index < stored.count ? stored[index] : 0)
        }
    }
}

private struct PowerPage: View {
    var headphones: HeadphoneController

    var body: some View {
        if headphones.model?.supportsAutoPowerOff == true {
            ForEach(AutoPowerOff.allCases) { mode in
                CheckRow(title: mode.title, checked: headphones.status.autoPowerOff == mode) {
                    headphones.setAutoPowerOff(mode)
                }
            }
        }
        ToggleRow(title: "Launch at login", subtitle: "So the menu bar icon is there when the headphones connect") {
            LaunchAtLogin.isEnabled || LaunchAtLogin.wantsLaunch
        } set: { LaunchAtLogin.set($0) }
        ToggleRow(title: "Low battery alert", subtitle: "One notice each time the level falls, at or below the threshold") {
            headphones.lowBatteryAlertsEnabled
        } set: { headphones.setLowBatteryAlerts($0) }
        if headphones.lowBatteryAlertsEnabled {
            HStack {
                Text("Threshold").font(.system(size: 13))
                Spacer()
                Text("\(headphones.lowBatteryThreshold)%")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            Slider(
                value: Binding(
                    get: { Double(headphones.lowBatteryThreshold) },
                    set: { headphones.setLowBatteryThreshold(Int($0.rounded())) }
                ),
                in: 5...50,
                step: 5
            )
            .padding(.horizontal, 14)
            if headphones.model?.showsCaseBattery == true {
                ToggleRow(title: "Include the case", subtitle: "Off unless you want a case alert too") {
                    headphones.lowBatteryIncludeCase
                } set: { headphones.setLowBatteryIncludeCase($0) }
            }
        }
        Footnote(text: "Login items for an ad-hoc app usually need the app to live in /Applications, and macOS may ask you to approve it in System Settings.")
    }
}

private struct DevicesPage: View {
    var headphones: HeadphoneController

    var body: some View {
        if headphones.status.multipointDevices.isEmpty {
            Footnote(text: "No paired devices were reported yet.")
        } else {
            ForEach(headphones.status.multipointDevices) { device in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(device.name.isEmpty ? device.address : device.name)
                            .font(.system(size: 13))
                        Spacer()
                        if device.isPlaying {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    Text(device.isConnected ? (device.isPlaying ? "Connected · playing" : "Connected") : "Paired")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    if headphones.status.multipointCanSwitch {
                        HStack {
                            if device.isConnected && !device.isPlaying {
                                Button("Play here") { headphones.switchMultipoint(to: device) }
                                    .buttonStyle(.bordered)
                            }
                            Button(device.isConnected ? "Disconnect" : "Connect") {
                                headphones.setMultipointConnected(!device.isConnected, device: device)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
            }
            if !headphones.status.multipointCanSwitch {
                Footnote(text: "This headset listed its devices, and did not offer switching.")
            }
        }
    }
}

private struct SavedPresetEditor: View {
    var headphones: HeadphoneController
    @State private var name = ""
    @State private var bundleID = ""
    @State private var mode: NoiseMode = .ambient

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Saved curves")
            TextField("Preset name", text: $name)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 14)
            Button("Save current 10 bands") {
                headphones.savePreset(name: name, bands: headphones.status.equalizer?.bands ?? Array(repeating: 0, count: 10))
                name = ""
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 14)
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            ForEach(headphones.savedPresets) { preset in
                HStack {
                    Button(preset.name) { headphones.applyPreset(preset) }
                        .buttonStyle(.plain)
                    Spacer()
                    Button("Rename") { headphones.renamePreset(preset, to: name) }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Delete") { headphones.deletePreset(preset) }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                }
                .padding(.horizontal, 14)
            }
            sectionLabel("When an app comes forward")
            ToggleRow(title: "Apply a rule", subtitle: "Uses the frontmost app. No Accessibility permission.") {
                headphones.appAutomationEnabled
            } set: { headphones.setAppAutomation($0) }
            TextField("Bundle id, for example us.zoom.xos", text: $bundleID)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 14)
            Picker("Listening", selection: $mode) {
                ForEach(NoiseMode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .padding(.horizontal, 14)
            Button("Save app rule") {
                headphones.addAppRule(bundleID: bundleID, presetID: nil, mode: mode)
                bundleID = ""
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 14)
            .disabled(bundleID.trimmingCharacters(in: .whitespaces).isEmpty)
            ForEach(headphones.appRules) { rule in
                HStack {
                    VStack(alignment: .leading) {
                        Text(rule.bundleID).font(.system(size: 12))
                        Text(rule.mode?.title ?? "Preset").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Delete") { headphones.deleteAppRule(rule) }
                        .font(.system(size: 11))
                }
                .padding(.horizontal, 14)
            }
        }
        .padding(.vertical, 6)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.top, 6)
    }
}

private struct AboutPage: View {
    var headphones: HeadphoneController
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Unofficial project")
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 14)
            Text("SonoBar is an unofficial project. It is not made or endorsed by Vedat Kılıç, Nivorbit, or Sony.")
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 14)
                .fixedSize(horizontal: false, vertical: true)
            Text("It is based on Budsy by Vedat Kılıç. The menu-bar shell — the status item, the panel under it, launch at login, and a second Bluetooth channel beside macOS audio — comes from Budsy. The Sony control protocol is a separate implementation written for SonoBar.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .fixedSize(horizontal: false, vertical: true)
            Link("Budsy by Vedat Kılıç", destination: URL(string: "https://github.com/vedatkilic/budsy")!)
                .font(.system(size: 12))
                .padding(.horizontal, 14)
            Divider().padding(.horizontal, 10)
            info("Model", headphones.model?.displayName ?? "—")
            info("Name", headphones.deviceName ?? "—")
            info("Protocol", headphones.status.generation?.rawValue ?? "—")
            info("Firmware", headphones.status.firmware ?? "—")
            info("Service", headphones.model?.serviceUUID ?? "—")
            Divider().padding(.horizontal, 10)
            Text("Not affiliated with Sony. WH-1000XM and WF-1000XM are trademarks of Sony. Nothing in this app updates firmware.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .fixedSize(horizontal: false, vertical: true)
            Button(copied ? "Copied" : "Copy connection log") {
                headphones.copyDiagnostics()
                copied = true
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
        }
    }

    private func info(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.system(size: 12)).multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
    }
}

private struct CheckRow: View {
    let title: String
    var checked = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: 13))
                Spacer()
                if checked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ToggleRow: View {
    let title: String
    var subtitle: String?
    var get: () -> Bool
    var set: (Bool) -> Void

    var body: some View {
        Toggle(isOn: Binding(get: get, set: set)) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13))
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .toggleStyle(.switch)
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

private struct Footnote: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
    }
}
