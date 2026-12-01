import Foundation

public enum HostRequest: Equatable, Sendable {
    case noise(NoiseState)
    case autoAmbient(Bool)
    case equalizer(EqualizerPreset, bands: [Int])
    case dsee(Bool)
    case speakToChat(Bool)
    case autoPowerOff(AutoPowerOff)
}

/// One control-channel conversation. Owns framing, the alternating sequence
/// bit, and the one-command-at-a-time queue. It does not open a socket.
public final class ControlSession {
    public let model: HeadphoneModel
    public private(set) var state = HeadphoneState()
    public private(set) var rejectedFrames = 0

    private var buffer: [UInt8] = []
    private var nextSequence: UInt8 = 0
    private var queue: [[UInt8]] = []
    private var inFlight: [UInt8]?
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
        queue.append(Commands.protocolInfo())
        pump()
    }

    public func enqueue(_ request: HostRequest) {
        let bytes = payload(for: request)
        applyLocal(request)
        queue.insert(bytes, at: 0)
        pump()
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
                    accept(frame.payload)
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
        guard let payload = inFlight else { return nil }
        return Frame(dataType: Frame.DataType.command, sequence: nextSequence, payload: payload).encoded()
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
        case .autoPowerOff(let mode):
            state.autoPowerOff = mode
        }
    }

    private func accept(_ payload: [UInt8]) {
        if let reported = Commands.generation(ofProtocolInfo: payload) {
            // WF-1000XM6 answers the same 8-byte init as v2, then uses the v3
            // ambient and equalizer blocks on that link.
            let effective: ProtocolGeneration = (model.generation == .v3 && reported == .v2) ? .v3 : reported
            state.generation = effective
            state.generationAgreesWithModel = effective == model.generation
            schedulePollIfNeeded(effective)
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
            queue.append(Commands.batteryGet(generation: generation, kind: Commands.batteryLeftRight))
            queue.append(Commands.batteryGet(generation: generation, kind: Commands.batteryCase))
        } else {
            queue.append(Commands.batteryGet(generation: generation, kind: Commands.batterySingle))
        }
        if model.supportsNoiseControl {
            queue.append(Commands.noiseGet(generation: generation))
        }
        if model.supportsAutoAmbient && generation != .v3 {
            queue.append(Commands.autoAmbientGet())
        }
        if model.supportsEqualizer {
            queue.append(Commands.equalizerGet(generation: generation))
        }
        if model.supportsDSEE {
            queue.append(Commands.dseeGet(generation: generation))
        }
        if model.supportsSpeakToChat {
            queue.append(Commands.speakToChatGet(generation: generation))
        }
        if model.supportsAutoPowerOff {
            queue.append(Commands.autoPowerOffGet(generation: generation))
        }
        queue.append(Commands.firmwareGet())
    }

    private func payload(for request: HostRequest) -> [UInt8] {
        let generation = state.generation ?? model.generation
        let noise = state.noise ?? NoiseState(mode: .noiseCancelling, ambientLevel: 10, focusOnVoice: false)
        switch request {
        case .noise(let requested):
            switch generation {
            case .v1: return Commands.noiseSetV1(requested)
            case .v2: return Commands.noiseSetV2(requested)
            case .v3: return Commands.noiseSetV3(requested)
            }
        case .autoAmbient(let enabled):
            if generation == .v3 {
                var updated = noise
                updated.autoAmbient = enabled
                return Commands.noiseSetV3(updated)
            }
            return Commands.autoAmbientSet(
                noise: noise,
                enabled: enabled,
                sensitivity: autoAmbientSensitivity
            )
        case .equalizer(let preset, let bands):
            return Commands.equalizerSet(
                generation: generation,
                preset: preset,
                bands: bands,
                profile: model.equalizer
            )
        case .dsee(let enabled):
            return Commands.dseeSet(generation: generation, enabled: enabled)
        case .speakToChat(let enabled):
            return Commands.speakToChatSet(generation: generation, enabled: enabled)
        case .autoPowerOff(let mode):
            return Commands.autoPowerOffSet(generation: generation, mode: mode)
        }
    }

    private func pump() {
        guard inFlight == nil, !queue.isEmpty else { return }
        let payload = queue.removeFirst()
        let frame = Frame(dataType: Frame.DataType.command, sequence: nextSequence, payload: payload)
        inFlight = payload
        inFlightEncoded = frame.encoded()
    }
}
