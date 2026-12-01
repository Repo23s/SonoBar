import Foundation

/// Payload builders and parsers for the Sony MDR command set.
///
/// Command bytes are the Headphones Connect message classes: a GET, with the
/// reply, write and notification at +1, +2 and +3. The second byte selects
/// which variant of that class the model implements. v1 and v2 share many
/// command bytes and disagree on those variant bytes, so every builder takes
/// the generation the headset confirmed.
public enum Commands {
    public enum Code {
        public static let protocolInfo: UInt8 = 0x00
        public static let protocolInfoReply: UInt8 = 0x01
        public static let deviceInfo: UInt8 = 0x04
        public static let deviceInfoReply: UInt8 = 0x05

        public static let v1BatteryGet: UInt8 = 0x10
        public static let v1BatteryReply: UInt8 = 0x11
        public static let v1BatteryNotify: UInt8 = 0x13

        public static let v2PowerStatusGet: UInt8 = 0x22
        public static let v2PowerStatusReply: UInt8 = 0x23
        public static let v2PowerStatusNotify: UInt8 = 0x25
        public static let v2PowerParamGet: UInt8 = 0x26
        public static let v2PowerParamReply: UInt8 = 0x27
        public static let v2PowerParamSet: UInt8 = 0x28
        public static let v2PowerParamNotify: UInt8 = 0x29

        public static let equalizerGet: UInt8 = 0x56
        public static let equalizerReply: UInt8 = 0x57
        public static let equalizerSet: UInt8 = 0x58
        public static let equalizerNotify: UInt8 = 0x59

        public static let noiseGet: UInt8 = 0x66
        public static let noiseReply: UInt8 = 0x67
        public static let noiseSet: UInt8 = 0x68
        public static let noiseNotify: UInt8 = 0x69

        public static let audioGet: UInt8 = 0xE6
        public static let audioReply: UInt8 = 0xE7
        public static let audioSet: UInt8 = 0xE8
        public static let audioNotify: UInt8 = 0xE9

        public static let systemGet: UInt8 = 0xF6
        public static let systemReply: UInt8 = 0xF7
        public static let systemSet: UInt8 = 0xF8
        public static let systemNotify: UInt8 = 0xF9
    }

    public static let v1NoiseType: UInt8 = 0x02
    public static let v2NoiseType: UInt8 = 0x17
    public static let v2AutoAmbientType: UInt8 = 0x19
    public static let v1EqualizerType: UInt8 = 0x01
    public static let v2EqualizerType: UInt8 = 0x00
    public static let v1DseeType: UInt8 = 0x02
    public static let v2DseeType: UInt8 = 0x01
    public static let v1SpeakType: UInt8 = 0x05
    public static let v2SpeakType: UInt8 = 0x0C
    public static let v1PowerOffType: UInt8 = 0x04
    public static let v2PowerOffType: UInt8 = 0x05
    public static let batterySingle: UInt8 = 0x00
    public static let batteryLeftRight: UInt8 = 0x01
    public static let batteryCase: UInt8 = 0x02

    public static func protocolInfo() -> [UInt8] { [Code.protocolInfo, 0x00] }

    public static func batteryGet(generation: ProtocolGeneration, kind: UInt8) -> [UInt8] {
        switch generation {
        case .v1: return [Code.v1BatteryGet, kind]
        case .v2, .v3: return [Code.v2PowerStatusGet, kind]
        }
    }

    public static func noiseGet(generation: ProtocolGeneration) -> [UInt8] {
        switch generation {
        case .v1: return [Code.noiseGet, v1NoiseType]
        case .v2: return [Code.noiseGet, v2NoiseType]
        case .v3: return [Code.noiseGet, v2AutoAmbientType]
        }
    }

    public static func autoAmbientGet() -> [UInt8] {
        [Code.noiseGet, v2AutoAmbientType]
    }

    public static func equalizerGet(generation: ProtocolGeneration) -> [UInt8] {
        switch generation {
        case .v1: return [Code.equalizerGet, v1EqualizerType]
        case .v2, .v3: return [Code.equalizerGet, v2EqualizerType]
        }
    }

    public static func dseeGet(generation: ProtocolGeneration) -> [UInt8] {
        switch generation {
        case .v1: return [Code.audioGet, v1DseeType]
        case .v2, .v3: return [Code.audioGet, v2DseeType]
        }
    }

    public static func speakToChatGet(generation: ProtocolGeneration) -> [UInt8] {
        switch generation {
        case .v1: return [Code.systemGet, v1SpeakType]
        case .v2, .v3: return [Code.systemGet, v2SpeakType]
        }
    }

    public static let speakConfigGet: UInt8 = 0xFA
    public static let speakConfigReply: UInt8 = 0xFB
    public static let speakConfigSet: UInt8 = 0xFC
    public static let speakConfigNotify: UInt8 = 0xFD

    public static func speakToChatConfigGet(generation: ProtocolGeneration) -> [UInt8] {
        switch generation {
        case .v1: return [speakConfigGet, v1SpeakType]
        case .v2, .v3: return [speakConfigGet, v2SpeakType]
        }
    }

    public static func speakToChatConfigSet(
        generation: ProtocolGeneration,
        sensitivity: SpeakSensitivity,
        timeout: SpeakTimeout
    ) -> [UInt8] {
        switch generation {
        case .v1:
            return [speakConfigSet, v1SpeakType, 0x00, sensitivity.wireID, 0x00, timeout.wireID]
        case .v2, .v3:
            return [speakConfigSet, v2SpeakType, sensitivity.wireID, timeout.wireID]
        }
    }

    public static func autoPowerOffGet(generation: ProtocolGeneration) -> [UInt8] {
        switch generation {
        case .v1: return [Code.systemGet, v1PowerOffType]
        case .v2, .v3: return [Code.v2PowerParamGet, v2PowerOffType]
        }
    }

    public static func firmwareGet() -> [UInt8] { [Code.deviceInfo, 0x02] }

    /// v1 noise-control write. Captured on a WH-1000XM4: effect `0x11` means
    /// "on, adjustment finished", and the nc-type byte on a write is `0x01`
    /// even though the headset reports `0x02`.
    public static func noiseSetV1(_ noise: NoiseState) -> [UInt8] {
        let effect: UInt8 = noise.mode == .off ? 0x00 : 0x11
        let ncValue: UInt8
        switch noise.mode {
        case .off, .ambient: ncValue = 0x00
        case .wind: ncValue = 0x01
        case .noiseCancelling: ncValue = 0x02
        }
        let level: UInt8 = noise.mode == .ambient ? UInt8(clamping: noise.ambientLevel) : 0x00
        let voice: UInt8 = noise.focusOnVoice ? 0x01 : 0x00
        return [Code.noiseSet, v1NoiseType, effect, 0x01, ncValue, 0x01, voice, level]
    }

    /// v3 noise-control write. Same fields as the wider v2 block, but the
    /// auto-ambient byte is `0x01` when adaptive ambient is on.
    public static func noiseSetV3(_ noise: NoiseState) -> [UInt8] {
        let effect: UInt8 = noise.mode == .off ? 0x00 : 0x01
        let mode: UInt8 = noise.mode == .ambient ? 0x01 : 0x00
        let voice: UInt8 = noise.focusOnVoice ? 0x01 : 0x00
        let autoOn = noise.autoAmbient == true
        return [
            Code.noiseSet, v2AutoAmbientType, 0x01, effect, mode, voice,
            UInt8(clamping: noise.ambientLevel),
            autoOn ? 0x01 : 0x00,
            autoOn ? 0x00 : 0x00,
        ]
    }

    /// v2 noise-control write for inquired type `0x17`.
    public static func noiseSetV2(_ noise: NoiseState) -> [UInt8] {
        let effect: UInt8 = noise.mode == .off ? 0x00 : 0x01
        let mode: UInt8 = noise.mode == .ambient ? 0x01 : 0x00
        let voice: UInt8 = noise.focusOnVoice ? 0x01 : 0x00
        return [
            Code.noiseSet, v2NoiseType, 0x01, effect, mode, voice,
            UInt8(clamping: noise.ambientLevel),
        ]
    }

    /// Wider v2 block the WH-1000XM6 uses for auto ambient. The first fields
    /// match type `0x17`; the extra two are the adaptive switch and sensitivity.
    public static func autoAmbientSet(noise: NoiseState, enabled: Bool, sensitivity: UInt8 = 0x00) -> [UInt8] {
        let effect: UInt8 = noise.mode == .off ? 0x00 : 0x01
        let mode: UInt8 = noise.mode == .ambient ? 0x01 : 0x00
        let voice: UInt8 = noise.focusOnVoice ? 0x01 : 0x00
        let adaptive: UInt8 = enabled ? 0x00 : 0x01
        return [
            Code.noiseSet, v2AutoAmbientType, 0x01, effect, mode, voice,
            UInt8(clamping: noise.ambientLevel), adaptive, sensitivity,
        ]
    }

    public static func equalizerSet(
        generation: ProtocolGeneration,
        preset: EqualizerPreset,
        bands: [Int],
        profile: EqualizerProfile
    ) -> [UInt8] {
        let type: UInt8
        switch generation {
        case .v1: type = v1EqualizerType
        case .v2, .v3: type = v2EqualizerType
        }
        let presetID: UInt8
        let steps: [UInt8]
        if preset == .custom {
            // The WH-1000XM4 capture writes manual bands under preset `0xFF`.
            // WF-1000XM6 writes the ten bands under inquired type `0x04`.
            presetID = generation == .v1 ? 0xFF : EqualizerPreset.custom.wireID
            steps = bands.prefix(profile.bandCount).map { encodeGain($0, profile: profile) }
        } else {
            presetID = preset.wireID
            steps = []
        }
        let inquired: UInt8 = (preset == .custom && profile == .wf1000xm6) ? 0x04 : type
        return [Code.equalizerSet, inquired, presetID, UInt8(steps.count)] + steps
    }

    public static func dseeSet(generation: ProtocolGeneration, enabled: Bool) -> [UInt8] {
        switch generation {
        case .v1:
            return [Code.audioSet, v1DseeType, 0x00, enabled ? 0x01 : 0x00]
        case .v2, .v3:
            return [Code.audioSet, v2DseeType, enabled ? 0x01 : 0x00]
        }
    }

    public static func speakToChatSet(generation: ProtocolGeneration, enabled: Bool) -> [UInt8] {
        switch generation {
        case .v1:
            // v1 booleans use 0x01 for on.
            return [Code.systemSet, v1SpeakType, 0x00, enabled ? 0x01 : 0x00]
        case .v2, .v3:
            // v2 OnOffSettingValue uses 0x00 for on. The following byte is the
            // preview flag; Headphones Connect leaves preview off (0x01).
            return [Code.systemSet, v2SpeakType, enabled ? 0x00 : 0x01, 0x01]
        }
    }

    public static func autoPowerOffSet(generation: ProtocolGeneration, mode: AutoPowerOff) -> [UInt8] {
        let remembered: UInt8
        switch mode {
        case .disabled, .whenRemoved:
            remembered = AutoPowerOff.minutes5.wireID
        default:
            remembered = mode.wireID
        }
        switch generation {
        case .v1:
            return [Code.systemSet, v1PowerOffType, 0x01, mode.wireID, remembered]
        case .v2, .v3:
            return [Code.v2PowerParamSet, v2PowerOffType, mode.wireID, remembered]
        }
    }

    public static func encodeGain(_ gain: Int, profile: EqualizerProfile) -> UInt8 {
        let clamped = min(profile.gainRange.upperBound, max(profile.gainRange.lowerBound, gain))
        return UInt8(clamping: clamped + profile.gainOffset)
    }

    public static func decodeGain(_ byte: UInt8, profile: EqualizerProfile) -> Int {
        let value = Int(byte) - profile.gainOffset
        return min(profile.gainRange.upperBound, max(profile.gainRange.lowerBound, value))
    }

    public static func generation(ofProtocolInfo payload: [UInt8]) -> ProtocolGeneration? {
        guard payload.first == Code.protocolInfoReply else { return nil }
        if payload.count >= 8 { return .v2 }
        if payload.count == 4 { return .v1 }
        return nil
    }

    @discardableResult
    public static func apply(
        _ payload: [UInt8],
        to state: inout HeadphoneState,
        profile: EqualizerProfile,
        autoAmbientOn: UInt8 = 0x00
    ) -> Bool {
        guard payload.count >= 2 else { return false }
        let command = payload[0]
        let type = payload[1]
        switch command {
        case Code.protocolInfoReply:
            if let generation = generation(ofProtocolInfo: payload) {
                // An 8-byte init is the v2 shape. A v3 model keeps that
                // dialect after the session has already recorded it.
                if !(state.generation == .v3 && generation == .v2) {
                    state.generation = generation
                }
                return true
            }
            return false
        case Code.v1BatteryReply, Code.v1BatteryNotify,
             Code.v2PowerStatusReply, Code.v2PowerStatusNotify:
            return applyBattery(payload, type: type, to: &state)
        case Code.noiseReply, Code.noiseNotify:
            return applyNoise(payload, type: type, to: &state, autoAmbientOn: autoAmbientOn)
        case Code.equalizerReply, Code.equalizerNotify:
            return applyEqualizer(payload, type: type, to: &state, profile: profile)
        case Code.audioReply, Code.audioNotify:
            return applyDSEE(payload, type: type, to: &state)
        case Code.systemReply, Code.systemNotify:
            if type == v1SpeakType || type == v2SpeakType {
                return applySpeakToChat(payload, type: type, to: &state)
            }
            if type == v1PowerOffType {
                return applyAutoPower(payload, to: &state)
            }
            return false
        case Code.v2PowerParamReply, Code.v2PowerParamNotify:
            if type == v2PowerOffType || type == 0x04 {
                return applyAutoPower(payload, to: &state)
            }
            return false
        case Code.deviceInfoReply:
            return applyFirmware(payload, to: &state)
        case speakConfigReply, speakConfigNotify:
            return applySpeakConfig(payload, to: &state)
        default:
            return false
        }
    }

    private static func applyBattery(_ payload: [UInt8], type: UInt8, to state: inout HeadphoneState) -> Bool {
        func level(_ index: Int) -> Int? {
            guard payload.count > index else { return nil }
            let value = Int(payload[index])
            guard (0...100).contains(value) else { return nil }
            return value
        }
        func charging(_ index: Int) -> Bool {
            guard payload.count > index else { return false }
            return payload[index] == 0x01
        }
        switch type {
        case batterySingle:
            guard let value = level(2) else { return false }
            state.battery.single = value
            state.battery.singleCharging = charging(3)
            return true
        case batteryLeftRight:
            guard let left = level(2), let right = level(4) else { return false }
            state.battery.left = left
            state.battery.leftCharging = charging(3)
            state.battery.right = right
            state.battery.rightCharging = charging(5)
            return true
        case batteryCase:
            guard let value = level(2) else { return false }
            state.battery.caseLevel = value
            state.battery.caseCharging = charging(3)
            return true
        default:
            return false
        }
    }

    private static func applyNoise(
        _ payload: [UInt8],
        type: UInt8,
        to state: inout HeadphoneState,
        autoAmbientOn: UInt8
    ) -> Bool {
        if type == v1NoiseType {
            guard payload.count >= 8 else { return false }
            let effect = payload[2]
            let ncValue = payload[4]
            let voice = payload[6] == 0x01
            let level = Int(payload[7])
            let mode: NoiseMode
            if effect == 0x00 {
                mode = .off
            } else {
                switch ncValue {
                case 0x02: mode = .noiseCancelling
                case 0x01: mode = .wind
                default: mode = .ambient
                }
            }
            let previous = state.noise
            state.noise = NoiseState(
                mode: mode,
                ambientLevel: level == 0 ? (previous?.ambientLevel ?? level) : level,
                focusOnVoice: voice,
                autoAmbient: previous?.autoAmbient
            )
            if level > 0 { state.noise?.ambientLevel = min(20, level) }
            return true
        }
        if type == v2NoiseType || type == v2AutoAmbientType {
            guard payload.count >= 7 else { return false }
            let effectOn = payload[3] != 0x00
            let ambient = payload[4] == 0x01
            let voice = payload[5] == 0x01
            let level = min(20, Int(payload[6]))
            let mode: NoiseMode = !effectOn ? .off : (ambient ? .ambient : .noiseCancelling)
            var auto = state.noise?.autoAmbient
            if type == v2AutoAmbientType, payload.count >= 8 {
                auto = payload[7] == autoAmbientOn
            }
            state.noise = NoiseState(
                mode: mode,
                ambientLevel: level,
                focusOnVoice: voice,
                autoAmbient: auto
            )
            return true
        }
        return false
    }

    private static func applyEqualizer(
        _ payload: [UInt8],
        type: UInt8,
        to state: inout HeadphoneState,
        profile: EqualizerProfile
    ) -> Bool {
        let expected: UInt8 = type == v1EqualizerType || type == v2EqualizerType || type == 0x04 ? type : 0xFF
        guard expected != 0xFF, payload.count >= 4 else { return false }
        guard let preset = EqualizerPreset.from(wireID: payload[2]) else { return false }
        let count = Int(payload[3])
        guard payload.count >= 4 + count else { return false }
        let bands = payload[4..<(4 + count)].map { decodeGain($0, profile: profile) }
        state.equalizer = EqualizerState(preset: preset, bands: Array(bands))
        return true
    }

    private static func applyDSEE(_ payload: [UInt8], type: UInt8, to state: inout HeadphoneState) -> Bool {
        if type == v1DseeType, payload.count >= 4 {
            state.dseeEnabled = payload[3] == 0x01
            return true
        }
        if type == v2DseeType, payload.count >= 3 {
            state.dseeEnabled = payload[2] == 0x01
            return true
        }
        return false
    }

    private static func applySpeakConfig(_ payload: [UInt8], to state: inout HeadphoneState) -> Bool {
        guard payload.count >= 2 else { return false }
        if payload[1] == v1SpeakType, payload.count >= 6,
           let sensitivity = SpeakSensitivity.from(wireID: payload[3]),
           let timeout = SpeakTimeout.from(wireID: payload[5]) {
            state.speakSensitivity = sensitivity
            state.speakTimeout = timeout
            return true
        }
        if payload[1] == v2SpeakType, payload.count >= 4,
           let sensitivity = SpeakSensitivity.from(wireID: payload[2]),
           let timeout = SpeakTimeout.from(wireID: payload[3]) {
            state.speakSensitivity = sensitivity
            state.speakTimeout = timeout
            return true
        }
        return false
    }

    private static func applySpeakToChat(_ payload: [UInt8], type: UInt8, to state: inout HeadphoneState) -> Bool {
        guard payload.count >= 4 else { return false }
        if type == v1SpeakType {
            state.speakToChat = payload[3] == 0x01
            return true
        }
        if type == v2SpeakType {
            state.speakToChat = payload[2] == 0x00
            return true
        }
        return false
    }

    /// v1 replies are `F7 04 01 <active> <remembered>`. v2 replies are
    /// `27 05 <active> <remembered>`. The byte `0x01` is both the v1 parameter
    /// type and the v2 "30 minutes" element, so the command byte decides which
    /// layout this is.
    private static func applyAutoPower(_ payload: [UInt8], to state: inout HeadphoneState) -> Bool {
        guard payload.count >= 4 else { return false }
        let active: UInt8
        if payload[0] == Code.systemReply || payload[0] == Code.systemNotify {
            guard payload[1] == v1PowerOffType, payload[2] == 0x01 else { return false }
            active = payload[3]
        } else {
            active = payload[2]
        }
        guard let mode = AutoPowerOff.from(wireID: active) else { return false }
        state.autoPowerOff = mode
        return true
    }

    private static func applyFirmware(_ payload: [UInt8], to state: inout HeadphoneState) -> Bool {
        guard payload.count > 2, payload[0] == Code.deviceInfoReply else { return false }
        let rest = Array(payload.dropFirst(2))
        if let text = printableString(rest) {
            state.firmware = text
            return true
        }
        return false
    }

    private static func printableString(_ bytes: [UInt8]) -> String? {
        let body: ArraySlice<UInt8>
        if let length = bytes.first, length > 0, Int(length) < bytes.count,
           bytes.dropFirst().prefix(Int(length)).allSatisfy(isPrintable) {
            body = bytes.dropFirst().prefix(Int(length))
        } else {
            body = bytes.prefix { isPrintable($0) }
        }
        guard body.count >= 3, let text = String(bytes: body, encoding: .utf8) else { return nil }
        return text
    }

    private static func isPrintable(_ byte: UInt8) -> Bool {
        byte >= 32 && byte < 127
    }
}

private extension UInt8 {
    init(clamping value: Int) {
        if value <= 0 { self = 0 }
        else if value >= 255 { self = 255 }
        else { self = UInt8(value) }
    }
}
