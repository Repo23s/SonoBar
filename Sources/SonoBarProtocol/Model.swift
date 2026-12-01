import Foundation

public enum ProtocolGeneration: String, Equatable, Sendable {
    case v1
    case v2
    /// v2 framing on the v2 RFCOMM service, with the wider ambient block and
    /// the 10-band equalizer used by WF-1000XM6.
    case v3
}

/// Headphones this app speaks to. Feature flags are what each model
/// is known to implement. A flag that is off is hidden in the UI.
/// `genericV2` and `genericV3` are the manual fallback for a Sony device
/// whose name and product id are not in the table.
public enum HeadphoneModel: String, CaseIterable, Identifiable, Sendable {
    case wh1000xm4 = "WH-1000XM4"
    case wh1000xm5 = "WH-1000XM5"
    case wh1000xm6 = "WH-1000XM6"
    case wf1000xm5 = "WF-1000XM5"
    case wf1000xm6 = "WF-1000XM6"
    case genericV2 = "Sony (protocol v2)"
    case genericV3 = "Sony (protocol v3)"

    public var id: String { rawValue }

    public var displayName: String { rawValue }

    /// Classic Bluetooth RFCOMM service the control channel is advertised under.
    /// v1 is the older MDR UUID. v2 is the UUID used by the current WH/WF range.
    public var serviceUUID: String {
        switch generation {
        case .v1:
            return Self.v1ServiceUUID
        case .v2, .v3:
            return Self.v2ServiceUUID
        }
    }

    /// UUIDs to probe, preferred one first. A renamed or ambiguous device can
    /// still be reached if the other generation's record is the one present.
    public var serviceUUIDCandidates: [String] {
        let other = generation == .v1 ? Self.v2ServiceUUID : Self.v1ServiceUUID
        return [serviceUUID, other]
    }

    public static let v1ServiceUUID = "96CC203E-5068-46AD-B32D-E316F5E069BA"
    public static let v2ServiceUUID = "956C7B26-D49A-4BA8-B03F-B17D393CB6E2"

    /// USB/Device-ID vendor Sony uses on the PnP SDP record.
    public static let sonyVendorID: UInt16 = 0x054C
    /// WF-1000XM6 product id reported by macOS for a paired set.
    public static let wf1000xm6ProductID: UInt16 = 0x0F86

    public var generation: ProtocolGeneration {
        switch self {
        case .wh1000xm4:
            return .v1
        case .wh1000xm5, .wh1000xm6, .wf1000xm5, .genericV2:
            return .v2
        case .wf1000xm6, .genericV3:
            return .v3
        }
    }

    public var isEarbud: Bool {
        switch self {
        case .wf1000xm5, .wf1000xm6, .genericV3:
            return true
        case .wh1000xm4, .wh1000xm5, .wh1000xm6, .genericV2:
            return false
        }
    }

    public var showsSingleBattery: Bool { !isEarbud }
    public var showsPerBudBattery: Bool { isEarbud }
    public var showsCaseBattery: Bool { isEarbud }

    public var supportsNoiseControl: Bool { true }
    public var supportsAmbientLevel: Bool { true }
    public var supportsFocusOnVoice: Bool { true }
    /// Wind noise reduction is a distinct noise-cancelling value on the v1
    /// WH-1000XM4. The v2 models fold wind handling into noise cancelling.
    public var supportsWindReduction: Bool { self == .wh1000xm4 }
    public var supportsSpeakToChat: Bool { true }
    /// Sensitivity and timeout travel in a second speak-to-chat message.
    /// Every model that has the switch also has that message in the public layouts.
    public var supportsSpeakToChatConfig: Bool { supportsSpeakToChat }
    /// Device list, switch, and connect/disconnect live on command table 2.
    /// v1 headsets do not advertise that table, so the panel hides the section.
    public var supportsMultipoint: Bool { generation != .v1 }
    public var supportsTenBandPresets: Bool { equalizer.bandCount == 10 }
    /// Headset-side auto ambient (noise-adaptive) rides the wider NC block
    /// the WH-1000XM6 notifies. The phone-side Adaptive Sound Control feature
    /// in Sony's app is not a headset command, so it is not offered elsewhere.
    public var supportsAutoAmbient: Bool {
        switch self {
        case .wh1000xm6, .wf1000xm6, .genericV3:
            return true
        case .wh1000xm4, .wh1000xm5, .wf1000xm5, .genericV2:
            return false
        }
    }
    public var supportsEqualizer: Bool { true }
    public var supportsDSEE: Bool { true }
    public var supportsAutoPowerOff: Bool { true }

    public var equalizer: EqualizerProfile {
        switch self {
        case .wh1000xm6:
            return .xm6
        case .wf1000xm6, .genericV3:
            return .wf1000xm6
        case .wh1000xm4, .wh1000xm5, .wf1000xm5, .genericV2:
            return .classic
        }
    }

    public var symbolName: String {
        isEarbud ? "earbuds" : "headphones"
    }

    /// Best-effort match against the Classic Bluetooth name. BLE duplicates
    /// named `LE_WH-1000XM5` are ignored: that address does not serve the
    /// RFCOMM control channel.
    public static func detect(name: String) -> HeadphoneModel? {
        detect(name: name, vendorID: 0, productID: 0)
    }

    /// Name match, with the WF-1000XM6 product id as a second key. BLE
    /// duplicates (`LE_…`) are ignored: that address does not serve RFCOMM.
    public static func detect(name: String, vendorID: UInt16, productID: UInt16) -> HeadphoneModel? {
        if isLowEnergyName(name) { return nil }
        if vendorID == sonyVendorID && productID == wf1000xm6ProductID {
            return .wf1000xm6
        }
        let compact = name.lowercased().filter { $0.isLetter || $0.isNumber }
        let table: [(String, HeadphoneModel)] = [
            ("wf1000xm6", .wf1000xm6),
            ("wf1000xm5", .wf1000xm5),
            ("wh1000xm6", .wh1000xm6),
            ("wh1000xm5", .wh1000xm5),
            ("wh1000xm4", .wh1000xm4),
        ]
        for (needle, model) in table where compact.contains(needle) {
            return model
        }
        return nil
    }

    public static func isLowEnergyName(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return lowered.hasPrefix("le_") || lowered.hasPrefix("le-")
    }

    /// A paired device Sony identifies by vendor id, even when the name is not
    /// one of the models above. The caller offers protocol v2 and v3.
    public static func isSonyVendor(_ vendorID: UInt16) -> Bool {
        vendorID == sonyVendorID
    }
}

public enum EqualizerProfile: Equatable, Sendable {
    case classic
    case xm6
    case wf1000xm6

    public var presets: [EqualizerPreset] {
        switch self {
        case .classic:
            return [
                .off, .bright, .excited, .mellow, .relaxed,
                .vocal, .treble, .bass, .speech, .custom,
            ]
        case .xm6:
            return [.off, .heavy, .clear, .hard, .soft, .custom]
        case .wf1000xm6:
            return [.off, .game, .heavy, .clear, .hard, .soft, .custom]
        }
    }

    public var bandCount: Int {
        switch self {
        case .classic: return 6
        case .xm6, .wf1000xm6: return 10
        }
    }

    /// Added to a signed gain before it is written. WF-1000XM6 stores the
    /// ten bands with a +6 bias. The other profiles use +10.
    public var gainOffset: Int {
        switch self {
        case .classic, .xm6: return 10
        case .wf1000xm6: return 6
        }
    }

    /// Inclusive gain range stored by the headset, in the same steps the
    /// Headphones Connect sliders use.
    public var gainRange: ClosedRange<Int> {
        switch self {
        case .classic: return -10...10
        case .xm6, .wf1000xm6: return -6...6
        }
    }

    public var bandLabels: [String] {
        switch self {
        case .classic:
            return ["Clear bass", "400 Hz", "1 kHz", "2.5 kHz", "6.3 kHz", "16 kHz"]
        case .xm6, .wf1000xm6:
            return (1...10).map { "Band \($0)" }
        }
    }
}

public enum EqualizerPreset: String, CaseIterable, Identifiable, Sendable {
    case off
    case bright
    case excited
    case mellow
    case relaxed
    case vocal
    case treble
    case bass
    case speech
    case game
    case heavy
    case clear
    case hard
    case soft
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Off"
        case .bright: return "Bright"
        case .excited: return "Excited"
        case .mellow: return "Mellow"
        case .relaxed: return "Relaxed"
        case .vocal: return "Vocal"
        case .treble: return "Treble boost"
        case .bass: return "Bass boost"
        case .speech: return "Speech"
        case .game: return "Game"
        case .heavy: return "Heavy"
        case .clear: return "Clear"
        case .hard: return "Hard"
        case .soft: return "Soft"
        case .custom: return "Custom"
        }
    }

    /// Sony preset id. `0xFF` is the manual-band value captured on the
    /// WH-1000XM4; `0xA0` is the custom id in the v2 preset table. Both decode
    /// as custom.
    public var wireID: UInt8 {
        switch self {
        case .off: return 0x00
        case .bright: return 0x10
        case .excited: return 0x11
        case .mellow: return 0x12
        case .relaxed: return 0x13
        case .vocal: return 0x14
        case .treble: return 0x15
        case .bass: return 0x16
        case .speech: return 0x17
        case .game: return 0x20
        case .heavy: return 0x30
        case .clear: return 0x31
        case .hard: return 0x32
        case .soft: return 0x33
        case .custom: return 0xA0
        }
    }

    public static func from(wireID: UInt8) -> EqualizerPreset? {
        if wireID == 0xFF || wireID == 0xA0 { return .custom }
        return allCases.first { $0.wireID == wireID }
    }
}

public enum NoiseMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case noiseCancelling
    case ambient
    case wind

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Off"
        case .noiseCancelling: return "Noise cancelling"
        case .ambient: return "Ambient sound"
        case .wind: return "Wind reduction"
        }
    }
}

public enum AutoPowerOff: String, CaseIterable, Identifiable, Sendable {
    case disabled
    case whenRemoved
    case minutes5
    case minutes15
    case minutes30
    case minutes60
    case minutes180

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .disabled: return "Never"
        case .whenRemoved: return "When taken off"
        case .minutes5: return "After 5 minutes"
        case .minutes15: return "After 15 minutes"
        case .minutes30: return "After 30 minutes"
        case .minutes60: return "After 1 hour"
        case .minutes180: return "After 3 hours"
        }
    }

    /// Element id shared by the v1 auto-off parameter and the v2 wearing-detection list.
    public var wireID: UInt8 {
        switch self {
        case .minutes5: return 0x00
        case .minutes30: return 0x01
        case .minutes60: return 0x02
        case .minutes180: return 0x03
        case .minutes15: return 0x04
        case .whenRemoved: return 0x10
        case .disabled: return 0x11
        }
    }

    public static func from(wireID: UInt8) -> AutoPowerOff? {
        allCases.first { $0.wireID == wireID }
    }
}

public struct BatteryReading: Equatable, Sendable {
    public var single: Int?
    public var singleCharging = false
    public var left: Int?
    public var leftCharging = false
    public var right: Int?
    public var rightCharging = false
    public var caseLevel: Int?
    public var caseCharging = false

    public init() {}
}

public struct EqualizerState: Equatable, Sendable {
    public var preset: EqualizerPreset
    public var bands: [Int]

    public init(preset: EqualizerPreset, bands: [Int] = []) {
        self.preset = preset
        self.bands = bands
    }
}

public struct NoiseState: Equatable, Sendable {
    public var mode: NoiseMode
    public var ambientLevel: Int
    public var focusOnVoice: Bool
    public var autoAmbient: Bool?

    public init(mode: NoiseMode, ambientLevel: Int, focusOnVoice: Bool, autoAmbient: Bool? = nil) {
        self.mode = mode
        self.ambientLevel = min(20, max(0, ambientLevel))
        self.focusOnVoice = focusOnVoice
        self.autoAmbient = autoAmbient
    }
}

public enum SpeakSensitivity: String, CaseIterable, Identifiable, Equatable, Sendable {
    case auto
    case high
    case low

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto: return "Auto"
        case .high: return "High"
        case .low: return "Low"
        }
    }

    public var wireID: UInt8 {
        switch self {
        case .auto: return 0x00
        case .high: return 0x01
        case .low: return 0x02
        }
    }

    public static func from(wireID: UInt8) -> SpeakSensitivity? {
        allCases.first { $0.wireID == wireID }
    }
}

public enum SpeakTimeout: String, CaseIterable, Identifiable, Equatable, Sendable {
    case short
    case standard
    case long
    case off

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .short: return "Short"
        case .standard: return "Standard"
        case .long: return "Long"
        case .off: return "Off"
        }
    }

    public var wireID: UInt8 {
        switch self {
        case .short: return 0x00
        case .standard: return 0x01
        case .long: return 0x02
        case .off: return 0x03
        }
    }

    public static func from(wireID: UInt8) -> SpeakTimeout? {
        allCases.first { $0.wireID == wireID }
    }
}

public struct HeadphoneState: Equatable, Sendable {
    public var battery = BatteryReading()
    public var noise: NoiseState?
    public var equalizer: EqualizerState?
    public var dseeEnabled: Bool?
    public var speakToChat: Bool?
    public var speakSensitivity: SpeakSensitivity?
    public var speakTimeout: SpeakTimeout?
    /// Nil until command table 2 answers. False hides the Devices section.
    public var multipointSupported: Bool?
    public var multipointCanSwitch = false
    public var multipointDevices: [MultipointDevice] = []
    public var autoPowerOff: AutoPowerOff?
    public var firmware: String?
    public var generation: ProtocolGeneration?
    public var generationAgreesWithModel = true

    public init() {}
}
