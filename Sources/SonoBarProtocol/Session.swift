import Foundation

public enum HostRequest: Equatable, Sendable {
    case noise(NoiseState)
    case autoAmbient(Bool)
    case equalizer(EqualizerPreset, bands: [Int])
    case dsee(Bool)
    case speakToChat(Bool)
    case speakToChatConfig(SpeakSensitivity, SpeakTimeout)
    case autoPowerOff(AutoPowerOff)
    case refreshMultipoint
    case switchMultipoint(address: [UInt8])
    case setMultipointConnected(address: [UInt8], connected: Bool)
}

/// One control-channel conversation. Owns framing, the alternating sequence
/// bit, and the one-command-at-a-time queue. It does not open a socket.
public final class ControlSession {
    public let model: HeadphoneModel
    public private(set) var state = HeadphoneState()
    public private(set) var rejectedFrames = 0

    private struct Pending: Equatable {
        var table: UInt8
        var payload: [UInt8]
    }

    private var buffer: [UInt8] = []
    private var nextSequence: UInt8 = 0
    private var queue: [Pending] = []
    private var inFlight: Pending?
    private var inFlightEncoded: [UInt8]?
    private var started = false
    private var didSchedulePoll = false
    private var autoAmbientSensitivity: UInt8 = 0x00

    public init(model: HeadphoneModel) {
        self.model = model
    }

    public var isWaitingForAck: Bool { inFlight != nil }

    /// Queues the protocol-info handshake. The feature poll is queued only
    /// after the headset answers, because that answer says which generation
    /// the following commands must use.
    public func start() {
        guard !started else { return }
        started = true
        enqueueRaw(table: Frame.DataType.command, payload: Commands.protocolInfo(), front: false)
        pump()
    }

    public func enqueue(_ request: HostRequest) {
        guard let pending = payload(for: request) else { return }
        applyLocal(request)
        enqueueRaw(table: pending.table, payload: pending.payload, front: true)
        pump()
    }

    private func enqueueRaw(table: UInt8, payload: [UInt8], front: Bool) {
        let pending = Pending(table: table, payload: payload)
        if front {
            queue.insert(pending, at: 0)
        } else {
            queue.append(pending)
        }
    }

    /// Feeds socket bytes. Returns the ACK frames that must be written before
    /// anything from `takeOutgoing()`.
    public func receive(_ bytes: [UInt8]) -> [UInt8] {
        buffer.append(contentsOf: bytes)
        var acknowledgements: [UInt8] = []
        while true {
            switch Frame.pull(&buffer) {
            case .needMore:
                pump()
                return acknowledgements
            case .rejected:
                rejectedFrames += 1
            case .frame(let frame):
                if frame.dataType == Frame.DataType.ack {
                    inFlight = nil
                    inFlightEncoded = nil
                    nextSequence = frame.sequence
                } else if frame.dataType == Frame.DataType.command
                    || frame.dataType == Frame.DataType.commandTable2 {
                    acknowledgements.append(contentsOf: Frame.acknowledge(receivedSequence: frame.sequence).encoded())
                    accept(frame.payload, table: frame.dataType)
                }
            }
        }
    }

    /// The next command frame, if one is allowed on the wire.
    public func takeOutgoing() -> [UInt8]? {
        pump()
        guard let encoded = inFlightEncoded else { return nil }
        // Hand the frame to the caller once. A resend asks again explicitly.
        inFlightEncoded = nil
        return encoded
    }

    /// Repeats the command that is still waiting for an ACK. The headphones
    /// often ignore the first frame after the channel opens.
    public func resendInFlight() -> [UInt8]? {
        guard let pending = inFlight else { return nil }
        return Frame(dataType: pending.table, sequence: nextSequence, payload: pending.payload).encoded()
    }

    /// Drops a command-table-2 request that the headset never answered, so the
    /// rest of the queue can move. Table 1 commands stay in flight.
    public func giveUpUnansweredTable2() -> Bool {
        guard inFlight?.table == Frame.DataType.commandTable2 else { return false }
        inFlight = nil
        inFlightEncoded = nil
        if state.multipointSupported == nil {
            state.multipointSupported = false
        }
        pump()
        return true
    }

    private func applyLocal(_ request: HostRequest) {
        switch request {
        case .noise(let noise):
            var updated = noise
            updated.autoAmbient = state.noise?.autoAmbient
            state.noise = updated
        case .autoAmbient(let enabled):
            state.noise?.autoAmbient = enabled
        case .equalizer(let preset, let bands):
            state.equalizer = EqualizerState(preset: preset, bands: preset == .custom ? bands : [])
        case .dsee(let enabled):
            state.dseeEnabled = enabled
        case .speakToChat(let enabled):
            state.speakToChat = enabled
        case .speakToChatConfig(let sensitivity, let timeout):
            state.speakSensitivity = sensitivity
            state.speakTimeout = timeout
        case .autoPowerOff(let mode):
            state.autoPowerOff = mode
        case .refreshMultipoint, .switchMultipoint, .setMultipointConnected:
            break
        }
    }

    private func accept(_ payload: [UInt8], table: UInt8) {
        if let reported = Commands.generation(ofProtocolInfo: payload) {
            // WF-1000XM6 answers the same 8-byte init as v2, then uses the v3
            // ambient and equalizer blocks on that link.
            let effective: ProtocolGeneration = (model.generation == .v3 && reported == .v2) ? .v3 : reported
            state.generation = effective
            state.generationAgreesWithModel = effective == model.generation
            schedulePollIfNeeded(effective)
        }
        if table == Frame.DataType.commandTable2 {
            absorbMultipoint(payload)
            return
        }
        let autoOn: UInt8 = (state.generation ?? model.generation) == .v3 ? 0x01 : 0x00
        _ = Commands.apply(payload, to: &state, profile: model.equalizer, autoAmbientOn: autoOn)
        if payload.count >= 9, payload[0] == Commands.Code.noiseReply || payload[0] == Commands.Code.noiseNotify,
           payload[1] == Commands.v2AutoAmbientType {
            autoAmbientSensitivity = payload[8]
        }
    }

    private func schedulePollIfNeeded(_ generation: ProtocolGeneration) {
        guard !didSchedulePoll else { return }
        didSchedulePoll = true
        if model.isEarbud {
            enqueueRaw(table: Frame.DataType.command, payload: Commands.batteryGet(generation: generation, kind: Commands.batteryLeftRight), front: false)
            enqueueRaw(table: Frame.DataType.command, payload: Commands.batteryGet(generation: generation, kind: Commands.batteryCase), front: false)
        } else {
            enqueueRaw(table: Frame.DataType.command, payload: Commands.batteryGet(generation: generation, kind: Commands.batterySingle), front: false)
        }
        if model.supportsNoiseControl {
            enqueueRaw(table: Frame.DataType.command, payload: Commands.noiseGet(generation: generation), front: false)
        }
        if model.supportsAutoAmbient && generation != .v3 {
            enqueueRaw(table: Frame.DataType.command, payload: Commands.autoAmbientGet(), front: false)
        }
        if model.supportsEqualizer {
            enqueueRaw(table: Frame.DataType.command, payload: Commands.equalizerGet(generation: generation), front: false)
        }
        if model.supportsDSEE {
            enqueueRaw(table: Frame.DataType.command, payload: Commands.dseeGet(generation: generation), front: false)
        }
        if model.supportsSpeakToChat {
            enqueueRaw(table: Frame.DataType.command, payload: Commands.speakToChatGet(generation: generation), front: false)
        }
        if model.supportsSpeakToChatConfig {
            enqueueRaw(table: Frame.DataType.command, payload: Commands.speakToChatConfigGet(generation: generation), front: false)
        }
        if model.supportsAutoPowerOff {
            enqueueRaw(table: Frame.DataType.command, payload: Commands.autoPowerOffGet(generation: generation), front: false)
        }
        enqueueRaw(table: Frame.DataType.command, payload: Commands.firmwareGet(), front: false)
        if model.supportsMultipoint {
            enqueueRaw(table: Frame.DataType.commandTable2, payload: Multipoint.supportRequest, front: false)
        }
    }

    private func absorbMultipoint(_ payload: [UInt8]) {
        guard let event = Multipoint.parse(payload) else { return }
        switch event {
        case .support(let list, let canSwitch):
            state.multipointSupported = list
            state.multipointCanSwitch = canSwitch && list
            if list {
                enqueueRaw(table: Frame.DataType.commandTable2, payload: Multipoint.deviceListRequest, front: false)
            }
        case .devices(let devices):
            state.multipointSupported = true
            state.multipointDevices = devices
        case .ignored:
            if state.multipointSupported == true {
                enqueueRaw(table: Frame.DataType.commandTable2, payload: Multipoint.deviceListRequest, front: false)
            }
        }
    }

    private func payload(for request: HostRequest) -> Pending? {
        let generation = state.generation ?? model.generation
        let noise = state.noise ?? NoiseState(mode: .noiseCancelling, ambientLevel: 10, focusOnVoice: false)
        let table1 = Frame.DataType.command
        let table2 = Frame.DataType.commandTable2
        switch request {
        case .noise(let requested):
            let bytes: [UInt8]
            switch generation {
            case .v1: bytes = Commands.noiseSetV1(requested)
            case .v2: bytes = Commands.noiseSetV2(requested)
            case .v3: bytes = Commands.noiseSetV3(requested)
            }
            return Pending(table: table1, payload: bytes)
        case .autoAmbient(let enabled):
            if generation == .v3 {
                var updated = noise
                updated.autoAmbient = enabled
                return Pending(table: table1, payload: Commands.noiseSetV3(updated))
            }
            return Pending(table: table1, payload: Commands.autoAmbientSet(
                noise: noise,
                enabled: enabled,
                sensitivity: autoAmbientSensitivity
            ))
        case .equalizer(let preset, let bands):
            return Pending(table: table1, payload: Commands.equalizerSet(
                generation: generation,
                preset: preset,
                bands: bands,
                profile: model.equalizer
            ))
        case .dsee(let enabled):
            return Pending(table: table1, payload: Commands.dseeSet(generation: generation, enabled: enabled))
        case .speakToChat(let enabled):
            return Pending(table: table1, payload: Commands.speakToChatSet(generation: generation, enabled: enabled))
        case .speakToChatConfig(let sensitivity, let timeout):
            return Pending(table: table1, payload: Commands.speakToChatConfigSet(
                generation: generation,
                sensitivity: sensitivity,
                timeout: timeout
            ))
        case .autoPowerOff(let mode):
            return Pending(table: table1, payload: Commands.autoPowerOffSet(generation: generation, mode: mode))
        case .refreshMultipoint:
            guard state.multipointSupported == true else { return nil }
            return Pending(table: table2, payload: Multipoint.deviceListRequest)
        case .switchMultipoint(let address):
            guard state.multipointCanSwitch, let bytes = Multipoint.switchSource(address: address) else { return nil }
            return Pending(table: table2, payload: bytes)
        case .setMultipointConnected(let address, let connected):
            guard state.multipointCanSwitch, let bytes = Multipoint.setConnected(connected, address: address) else { return nil }
            return Pending(table: table2, payload: bytes)
        }
    }

    private func pump() {
        guard inFlight == nil, !queue.isEmpty else { return }
        let pending = queue.removeFirst()
        let frame = Frame(dataType: pending.table, sequence: nextSequence, payload: pending.payload)
        inFlight = pending
        inFlightEncoded = frame.encoded()
    }
}
