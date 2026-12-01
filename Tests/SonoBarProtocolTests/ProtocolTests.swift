import XCTest
@testable import SonoBarProtocol

final class ProtocolTests: XCTestCase {
    func testInitFrameMatchesPublishedBytes() {
        let frame = Frame(dataType: 0x0C, sequence: 0, payload: [0x00, 0x00])
        XCTAssertEqual(hex(frame.encoded()), "3e0c000000000200000e3c")
    }

    func testAckFlipsTheSequenceBit() {
        XCTAssertEqual(hex(Frame.acknowledge(receivedSequence: 0).encoded()), "3e010100000000023c")
        XCTAssertEqual(hex(Frame.acknowledge(receivedSequence: 1).encoded()), "3e010000000000013c")
    }

    func testEscapingAndChecksumMatchThePublishedExample() {
        let frame = Frame(dataType: 0x0C, sequence: 0, payload: [0x3E, 0x3C, 0x3D])
        XCTAssertEqual(hex(frame.encoded()), "3e0c00000000033d2e3d2c3d2dc63c")
    }

    func testAmbientSetFrameMatchesTheWH1000XM5Capture() {
        let noise = NoiseState(mode: .ambient, ambientLevel: 10, focusOnVoice: false)
        let frame = Frame(dataType: 0x0C, sequence: 1, payload: Commands.noiseSetV2(noise))
        XCTAssertEqual(hex(frame.encoded()), "3e0c01000000076817010101000aa03c")
    }

    func testV1NoiseWritesMatchTheWH1000XM4Capture() {
        XCTAssertEqual(
            hex(Commands.noiseSetV1(NoiseState(mode: .off, ambientLevel: 0, focusOnVoice: false))),
            "6802000100010000"
        )
        XCTAssertEqual(
            hex(Commands.noiseSetV1(NoiseState(mode: .noiseCancelling, ambientLevel: 20, focusOnVoice: false))),
            "6802110102010000"
        )
        XCTAssertEqual(
            hex(Commands.noiseSetV1(NoiseState(mode: .ambient, ambientLevel: 20, focusOnVoice: false))),
            "6802110100010014"
        )
        XCTAssertEqual(
            hex(Commands.noiseSetV1(NoiseState(mode: .ambient, ambientLevel: 8, focusOnVoice: true))),
            "6802110100010108"
        )
        XCTAssertEqual(
            hex(Commands.noiseSetV1(NoiseState(mode: .wind, ambientLevel: 0, focusOnVoice: false))),
            "6802110101010000"
        )
    }

    func testRoundTripSurvivesASplitAndAGluedBuffer() {
        let first = Frame(dataType: 0x0C, sequence: 0, payload: [0x00, 0x00]).encoded()
        let second = Frame.acknowledge(receivedSequence: 0).encoded()
        var buffer = Array(first.prefix(4))
        XCTAssertEqual(Frame.pull(&buffer), .needMore)
        buffer.append(contentsOf: first.dropFirst(4))
        buffer.append(contentsOf: second)
        guard case .frame(let handshake) = Frame.pull(&buffer) else {
            return XCTFail("expected the handshake")
        }
        XCTAssertEqual(handshake.payload, [0x00, 0x00])
        guard case .frame(let ack) = Frame.pull(&buffer) else {
            return XCTFail("expected the ack")
        }
        XCTAssertEqual(ack.dataType, Frame.DataType.ack)
        XCTAssertEqual(ack.sequence, 1)
        XCTAssertEqual(Frame.pull(&buffer), .needMore)
        XCTAssertTrue(buffer.isEmpty)
    }

    func testBadChecksumIsRejectedAndDoesNotConsumeTheNextFrame() {
        var bad = Frame(dataType: 0x0C, sequence: 0, payload: [0x00, 0x00]).encoded()
        bad[bad.count - 2] ^= 0xFF
        let good = Frame.acknowledge(receivedSequence: 1).encoded()
        var buffer = bad + good
        XCTAssertEqual(Frame.pull(&buffer), .rejected)
        guard case .frame(let ack) = Frame.pull(&buffer) else {
            return XCTFail("the following frame should still decode")
        }
        XCTAssertEqual(ack.sequence, 0)
    }

    func testParsersForEachModel() {
        var xm4 = HeadphoneState()
        XCTAssertTrue(Commands.apply([0x67, 0x02, 0x01, 0x02, 0x02, 0x01, 0x00, 0x00], to: &xm4, profile: .classic))
        XCTAssertEqual(xm4.noise?.mode, .noiseCancelling)
        XCTAssertTrue(Commands.apply([0x11, 0x00, 0x50, 0x00], to: &xm4, profile: .classic))
        XCTAssertEqual(xm4.battery.single, 80)
        XCTAssertFalse(xm4.battery.singleCharging)
        XCTAssertTrue(Commands.apply([0x57, 0x01, 0x16, 0x00], to: &xm4, profile: .classic))
        XCTAssertEqual(xm4.equalizer?.preset, .bass)
        XCTAssertTrue(Commands.apply([0xE7, 0x02, 0x00, 0x01], to: &xm4, profile: .classic))
        XCTAssertEqual(xm4.dseeEnabled, true)
        XCTAssertTrue(Commands.apply([0xF7, 0x05, 0x00, 0x01], to: &xm4, profile: .classic))
        XCTAssertEqual(xm4.speakToChat, true)
        XCTAssertTrue(Commands.apply([0xF7, 0x04, 0x01, 0x10, 0x00], to: &xm4, profile: .classic))
        XCTAssertEqual(xm4.autoPowerOff, .whenRemoved)

        var xm5 = HeadphoneState()
        XCTAssertEqual(Commands.generation(ofProtocolInfo: [0x01, 0x00, 0x03, 0x00, 0x20, 0x16, 0x00, 0x00]), .v2)
        XCTAssertEqual(Commands.generation(ofProtocolInfo: [0x01, 0x00, 0x70, 0x00]), .v1)
        XCTAssertTrue(Commands.apply([0x67, 0x17, 0x01, 0x01, 0x01, 0x00, 0x14], to: &xm5, profile: .classic))
        XCTAssertEqual(xm5.noise?.mode, .ambient)
        XCTAssertEqual(xm5.noise?.ambientLevel, 20)
        XCTAssertEqual(xm5.noise?.focusOnVoice, false)
        XCTAssertTrue(Commands.apply([0x23, 0x00, 0x42, 0x01], to: &xm5, profile: .classic))
        XCTAssertEqual(xm5.battery.single, 66)
        XCTAssertTrue(xm5.battery.singleCharging)
        XCTAssertTrue(Commands.apply([0xF9, 0x0C, 0x00, 0x01], to: &xm5, profile: .classic))
        XCTAssertEqual(xm5.speakToChat, true)
        XCTAssertTrue(Commands.apply([0xF9, 0x0C, 0x01, 0x01], to: &xm5, profile: .classic))
        XCTAssertEqual(xm5.speakToChat, false)
        XCTAssertTrue(Commands.apply([0xE7, 0x01, 0x00], to: &xm5, profile: .classic))
        XCTAssertEqual(xm5.dseeEnabled, false)
        XCTAssertTrue(Commands.apply([0x27, 0x05, 0x01, 0x00], to: &xm5, profile: .classic))
        XCTAssertEqual(xm5.autoPowerOff, .minutes30)

        var xm6 = HeadphoneState()
        XCTAssertTrue(Commands.apply(
            [0x69, 0x19, 0x01, 0x01, 0x00, 0x01, 0x0A, 0x00, 0x01],
            to: &xm6,
            profile: .xm6
        ))
        XCTAssertEqual(xm6.noise?.mode, .noiseCancelling)
        XCTAssertEqual(xm6.noise?.focusOnVoice, true)
        XCTAssertEqual(xm6.noise?.autoAmbient, true)
        XCTAssertEqual(xm6.noise?.ambientLevel, 10)
        XCTAssertTrue(Commands.apply([0x57, 0x00, 0x32, 0x00], to: &xm6, profile: .xm6))
        XCTAssertEqual(xm6.equalizer?.preset, .hard)

        var wf = HeadphoneState()
        XCTAssertTrue(Commands.apply([0x23, 0x01, 0x46, 0x00, 0x3C, 0x01], to: &wf, profile: .classic))
        XCTAssertEqual(wf.battery.left, 70)
        XCTAssertEqual(wf.battery.right, 60)
        XCTAssertTrue(wf.battery.rightCharging)
        XCTAssertFalse(wf.battery.leftCharging)
        XCTAssertTrue(Commands.apply([0x25, 0x02, 0x64, 0x01], to: &wf, profile: .classic))
        XCTAssertEqual(wf.battery.caseLevel, 100)
        XCTAssertTrue(wf.battery.caseCharging)
    }

    func testCommandBuildersPerGeneration() {
        XCTAssertEqual(Commands.batteryGet(generation: .v1, kind: 0x00), [0x10, 0x00])
        XCTAssertEqual(Commands.batteryGet(generation: .v2, kind: 0x00), [0x22, 0x00])
        XCTAssertEqual(Commands.batteryGet(generation: .v2, kind: 0x01), [0x22, 0x01])
        XCTAssertEqual(Commands.equalizerGet(generation: .v1), [0x56, 0x01])
        XCTAssertEqual(Commands.equalizerGet(generation: .v2), [0x56, 0x00])
        XCTAssertEqual(
            Commands.equalizerSet(generation: .v1, preset: .bright, bands: [], profile: .classic),
            [0x58, 0x01, 0x10, 0x00]
        )
        XCTAssertEqual(
            Commands.equalizerSet(generation: .v1, preset: .custom, bands: [0, 1, -2], profile: .classic),
            [0x58, 0x01, 0xFF, 0x03, 10, 11, 8]
        )
        XCTAssertEqual(
            Commands.equalizerSet(generation: .v2, preset: .custom, bands: [6, -6], profile: .xm6),
            [0x58, 0x00, 0xA0, 0x02, 16, 4]
        )
        XCTAssertEqual(Commands.noiseGet(generation: .v3), [0x66, 0x19])
        XCTAssertEqual(
            Commands.noiseSetV3(NoiseState(mode: .ambient, ambientLevel: 12, focusOnVoice: true, autoAmbient: true)),
            [0x68, 0x19, 0x01, 0x01, 0x01, 0x01, 12, 0x01, 0x00]
        )
        XCTAssertEqual(
            Commands.equalizerSet(generation: .v3, preset: .custom, bands: [6, -6], profile: .wf1000xm6),
            [0x58, 0x04, 0xA0, 0x02, 12, 0]
        )
        var wf6 = HeadphoneState()
        XCTAssertTrue(Commands.apply(
            [0x69, 0x19, 0x01, 0x01, 0x01, 0x00, 0x0A, 0x01, 0x00],
            to: &wf6,
            profile: .wf1000xm6,
            autoAmbientOn: 0x01
        ))
        XCTAssertEqual(wf6.noise?.mode, .ambient)
        XCTAssertEqual(wf6.noise?.ambientLevel, 10)
        XCTAssertEqual(wf6.noise?.autoAmbient, true)
        XCTAssertEqual(Commands.dseeSet(generation: .v1, enabled: true), [0xE8, 0x02, 0x00, 0x01])
        XCTAssertEqual(Commands.dseeSet(generation: .v2, enabled: false), [0xE8, 0x01, 0x00])
        XCTAssertEqual(Commands.speakToChatSet(generation: .v1, enabled: true), [0xF8, 0x05, 0x00, 0x01])
        XCTAssertEqual(Commands.speakToChatSet(generation: .v2, enabled: true), [0xF8, 0x0C, 0x00, 0x01])
        XCTAssertEqual(Commands.speakToChatSet(generation: .v2, enabled: false), [0xF8, 0x0C, 0x01, 0x01])
        XCTAssertEqual(Commands.autoPowerOffSet(generation: .v1, mode: .whenRemoved), [0xF8, 0x04, 0x01, 0x10, 0x00])
        XCTAssertEqual(Commands.autoPowerOffSet(generation: .v1, mode: .disabled), [0xF8, 0x04, 0x01, 0x11, 0x00])
        XCTAssertEqual(Commands.autoPowerOffSet(generation: .v2, mode: .minutes15), [0x28, 0x05, 0x04, 0x04])
        let ambient = NoiseState(mode: .ambient, ambientLevel: 12, focusOnVoice: true)
        XCTAssertEqual(
            Commands.autoAmbientSet(noise: ambient, enabled: true, sensitivity: 0x01),
            [0x68, 0x19, 0x01, 0x01, 0x01, 0x01, 12, 0x00, 0x01]
        )
    }

    func testGainClampsToTheModelRange() {
        XCTAssertEqual(Commands.encodeGain(99, profile: .classic), 20)
        XCTAssertEqual(Commands.encodeGain(-99, profile: .xm6), 4)
        XCTAssertEqual(Commands.encodeGain(6, profile: .wf1000xm6), 12)
        XCTAssertEqual(Commands.encodeGain(-6, profile: .wf1000xm6), 0)
        XCTAssertEqual(Commands.decodeGain(6, profile: .wf1000xm6), 0)
        XCTAssertEqual(Commands.decodeGain(10, profile: .classic), 0)
        XCTAssertEqual(Commands.decodeGain(0, profile: .xm6), -6)
    }

    func testModelDetectionAndCapabilities() {
        XCTAssertEqual(HeadphoneModel.detect(name: "WH-1000XM4"), .wh1000xm4)
        XCTAssertEqual(HeadphoneModel.detect(name: "Sony WH-1000XM5"), .wh1000xm5)
        XCTAssertEqual(HeadphoneModel.detect(name: "WH1000XM6"), .wh1000xm6)
        XCTAssertEqual(HeadphoneModel.detect(name: "WF-1000XM5"), .wf1000xm5)
        XCTAssertEqual(HeadphoneModel.detect(name: "WF-1000XM6"), .wf1000xm6)
        XCTAssertEqual(HeadphoneModel.detect(name: "Sony WF-1000XM6"), .wf1000xm6)
        XCTAssertEqual(
            HeadphoneModel.detect(name: "Jordan buds", vendorID: HeadphoneModel.sonyVendorID, productID: 0x0F86),
            .wf1000xm6
        )
        XCTAssertNil(HeadphoneModel.detect(name: "LE_WF-1000XM6", vendorID: HeadphoneModel.sonyVendorID, productID: 0x0F86))
        XCTAssertNil(HeadphoneModel.detect(name: "LE_WH-1000XM5"))
        XCTAssertTrue(HeadphoneModel.isSonyVendor(0x054C))
        XCTAssertFalse(HeadphoneModel.isSonyVendor(0x004C))
        XCTAssertEqual(HeadphoneModel.wf1000xm6.generation, .v3)
        XCTAssertEqual(HeadphoneModel.wf1000xm6.serviceUUID, HeadphoneModel.v2ServiceUUID)
        XCTAssertTrue(HeadphoneModel.wf1000xm6.serviceUUIDCandidates.first == HeadphoneModel.v2ServiceUUID)
        XCTAssertTrue(HeadphoneModel.wf1000xm6.isEarbud)
        XCTAssertTrue(HeadphoneModel.wf1000xm6.supportsAutoAmbient)
        XCTAssertEqual(HeadphoneModel.wf1000xm6.equalizer.bandCount, 10)
        XCTAssertEqual(HeadphoneModel.wf1000xm6.equalizer.gainOffset, 6)
        XCTAssertNil(HeadphoneModel.detect(name: "AirPods Pro"))
        XCTAssertEqual(HeadphoneModel.wh1000xm6.detectOrder(), "WH-1000XM6")

        XCTAssertEqual(HeadphoneModel.wh1000xm4.generation, .v1)
        XCTAssertEqual(HeadphoneModel.wh1000xm4.serviceUUID, HeadphoneModel.v1ServiceUUID)
        XCTAssertEqual(HeadphoneModel.wh1000xm5.serviceUUID, HeadphoneModel.v2ServiceUUID)
        XCTAssertEqual(HeadphoneModel.wf1000xm5.serviceUUID, HeadphoneModel.v2ServiceUUID)
        XCTAssertTrue(HeadphoneModel.wh1000xm4.serviceUUIDCandidates.first == HeadphoneModel.v1ServiceUUID)

        XCTAssertTrue(HeadphoneModel.wh1000xm4.supportsWindReduction)
        XCTAssertFalse(HeadphoneModel.wh1000xm5.supportsWindReduction)
        XCTAssertFalse(HeadphoneModel.wh1000xm5.supportsAutoAmbient)
        XCTAssertTrue(HeadphoneModel.wh1000xm6.supportsAutoAmbient)
        XCTAssertTrue(HeadphoneModel.wf1000xm5.showsPerBudBattery)
        XCTAssertTrue(HeadphoneModel.wf1000xm5.showsCaseBattery)
        XCTAssertFalse(HeadphoneModel.wh1000xm5.showsCaseBattery)
        XCTAssertEqual(HeadphoneModel.wh1000xm6.equalizer.bandCount, 10)
        XCTAssertEqual(HeadphoneModel.wh1000xm5.equalizer.bandCount, 6)
        XCTAssertEqual(HeadphoneModel.wh1000xm6.equalizer.presets.map(\.title), [
            "Off", "Heavy", "Clear", "Hard", "Soft", "Custom",
        ])
        XCTAssertFalse(HeadphoneModel.wh1000xm4.equalizer.presets.contains(.heavy))
    }

    func testSessionHandshakeThenPollsTheModel() throws {
        let xm5 = ControlSession(model: .wh1000xm5)
        xm5.start()
        let opening = try XCTUnwrap(xm5.takeOutgoing())
        XCTAssertEqual(hex(opening), "3e0c000000000200000e3c")
        XCTAssertNil(xm5.takeOutgoing())

        let acks = xm5.receive(bytes("3e010100000000023c"))
        XCTAssertTrue(acks.isEmpty)
        XCTAssertNil(xm5.takeOutgoing())

        let info = Frame(
            dataType: 0x0C,
            sequence: 0,
            payload: [0x01, 0x00, 0x03, 0x00, 0x20, 0x16, 0x00, 0x00]
        ).encoded()
        let replyAck = xm5.receive(info)
        XCTAssertEqual(hex(replyAck), "3e010100000000023c")
        XCTAssertEqual(xm5.state.generation, .v2)
        let battery = try XCTUnwrap(xm5.takeOutgoing())
        XCTAssertEqual(Frame.pullPayload(battery), [0x22, 0x00])

        let batteryReply = Frame(
            dataType: 0x0C,
            sequence: 1,
            payload: [0x23, 0x00, 0x55, 0x00]
        ).encoded()
        // The battery GET is still in flight, so the reply is applied and the
        // next poll stays queued until the ACK arrives.
        _ = xm5.receive(batteryReply)
        XCTAssertEqual(xm5.state.battery.single, 85)
        _ = xm5.receive(Frame.acknowledge(receivedSequence: 1).encoded())
        XCTAssertEqual(Frame.pullPayload(try XCTUnwrap(xm5.takeOutgoing())), [0x66, 0x17])
    }

    func testWF1000XM6KeepsV3AfterTheV2ShapedInit() throws {
        let session = ControlSession(model: .wf1000xm6)
        session.start()
        _ = session.takeOutgoing()
        _ = session.receive(Frame.acknowledge(receivedSequence: 0).encoded())
        let info = Frame(
            dataType: 0x0C,
            sequence: 0,
            payload: [0x01, 0x00, 0x03, 0x00, 0x20, 0x16, 0x00, 0x00]
        ).encoded()
        _ = session.receive(info)
        XCTAssertEqual(session.state.generation, .v3)
        XCTAssertEqual(Frame.pullPayload(try XCTUnwrap(session.takeOutgoing())), [0x22, 0x01])
        _ = session.receive(Frame.acknowledge(receivedSequence: 1).encoded())
        XCTAssertEqual(Frame.pullPayload(try XCTUnwrap(session.takeOutgoing())), [0x22, 0x02])
        _ = session.receive(Frame.acknowledge(receivedSequence: 0).encoded())
        XCTAssertEqual(Frame.pullPayload(try XCTUnwrap(session.takeOutgoing())), [0x66, 0x19])
    }

    func testEarbudPollAsksForEachBattery() throws {
        let session = ControlSession(model: .wf1000xm5)
        session.start()
        _ = session.takeOutgoing()
        _ = session.receive(Frame.acknowledge(receivedSequence: 0).encoded())
        let info = Frame(dataType: 0x0C, sequence: 0, payload: [0x01, 0x00, 0x03, 0x00, 0x10, 0x02, 0x00, 0x00]).encoded()
        _ = session.receive(info)
        XCTAssertEqual(Frame.pullPayload(try XCTUnwrap(session.takeOutgoing())), [0x22, 0x01])
        _ = session.receive(Frame.acknowledge(receivedSequence: 1).encoded())
        XCTAssertEqual(Frame.pullPayload(try XCTUnwrap(session.takeOutgoing())), [0x22, 0x02])
    }

    func testXM4PollUsesV1Opcodes() throws {
        let session = ControlSession(model: .wh1000xm4)
        session.start()
        _ = session.takeOutgoing()
        _ = session.receive(Frame.acknowledge(receivedSequence: 0).encoded())
        _ = session.receive(Frame(dataType: 0x0C, sequence: 1, payload: [0x01, 0x00, 0x70, 0x00]).encoded())
        XCTAssertEqual(session.state.generation, .v1)
        var payloads: [[UInt8]] = []
        payloads.append(Frame.pullPayload(try XCTUnwrap(session.takeOutgoing())))
        for _ in 0..<8 {
            _ = session.receive(Frame.acknowledge(receivedSequence: payloads.count % 2 == 0 ? 0 : 1).encoded())
            if let next = session.takeOutgoing() {
                payloads.append(Frame.pullPayload(next))
            }
        }
        XCTAssertEqual(payloads.first, [0x10, 0x00])
        XCTAssertTrue(payloads.contains([0x66, 0x02]))
        XCTAssertTrue(payloads.contains([0x56, 0x01]))
        XCTAssertTrue(payloads.contains([0xE6, 0x02]))
        XCTAssertTrue(payloads.contains([0xF6, 0x05]))
        XCTAssertTrue(payloads.contains([0xF6, 0x04]))
        XCTAssertFalse(payloads.contains([0x66, 0x19]))
    }

    func testXM6PollIncludesAutoAmbient() throws {
        let session = ControlSession(model: .wh1000xm6)
        session.start()
        _ = session.takeOutgoing()
        _ = session.receive(Frame.acknowledge(receivedSequence: 0).encoded())
        _ = session.receive(Frame(dataType: 0x0C, sequence: 0, payload: [0x01, 0x00, 0x03, 0x00, 0x20, 0x16, 0x00, 0x00]).encoded())
        var payloads: [[UInt8]] = []
        if let first = session.takeOutgoing() { payloads.append(Frame.pullPayload(first)) }
        for _ in 0..<10 {
            _ = session.receive(Frame.acknowledge(receivedSequence: 1).encoded())
            if let next = session.takeOutgoing() { payloads.append(Frame.pullPayload(next)) }
        }
        XCTAssertTrue(payloads.contains([0x66, 0x17]))
        XCTAssertTrue(payloads.contains([0x66, 0x19]))
        XCTAssertTrue(payloads.contains([0x56, 0x00]))
        XCTAssertTrue(payloads.contains([0x28, 0x05]) == false)
        XCTAssertTrue(payloads.contains([0x26, 0x05]))
    }

    func testUserCommandIsQueuedAheadOfTheRemainingPoll() throws {
        let session = ControlSession(model: .wh1000xm5)
        session.start()
        _ = session.takeOutgoing()
        _ = session.receive(Frame.acknowledge(receivedSequence: 0).encoded())
        _ = session.receive(Frame(dataType: 0x0C, sequence: 0, payload: [0x01, 0x00, 0x03, 0x00, 0x20, 0x16, 0x00, 0x00]).encoded())
        _ = session.takeOutgoing()
        session.enqueue(.dsee(true))
        _ = session.receive(Frame.acknowledge(receivedSequence: 1).encoded())
        XCTAssertEqual(Frame.pullPayload(try XCTUnwrap(session.takeOutgoing())), [0xE8, 0x01, 0x01])
        XCTAssertEqual(session.state.dseeEnabled, true)
    }

    func testSpeakToChatConfigPackets() {
        XCTAssertEqual(Commands.speakToChatConfigGet(generation: .v1), [0xFA, 0x05])
        XCTAssertEqual(Commands.speakToChatConfigGet(generation: .v3), [0xFA, 0x0C])
        XCTAssertEqual(
            Commands.speakToChatConfigSet(generation: .v1, sensitivity: .low, timeout: .long),
            [0xFC, 0x05, 0x00, 0x02, 0x00, 0x02]
        )
        XCTAssertEqual(
            Commands.speakToChatConfigSet(generation: .v2, sensitivity: .high, timeout: .short),
            [0xFC, 0x0C, 0x01, 0x00]
        )
        var state = HeadphoneState()
        XCTAssertTrue(Commands.apply([0xFB, 0x0C, 0x01, 0x02], to: &state, profile: .wf1000xm6))
        XCTAssertEqual(state.speakSensitivity, .high)
        XCTAssertEqual(state.speakTimeout, .long)
        XCTAssertTrue(Commands.apply([0xFD, 0x05, 0x00, 0x00, 0x01, 0x01], to: &state, profile: .classic))
        XCTAssertEqual(state.speakSensitivity, .auto)
        XCTAssertEqual(state.speakTimeout, .standard)
    }

    func testMultipointDeviceListAndSwitch() {
        let address = Array("AA:BB:CC:DD:EE:FF".utf8)
        XCTAssertEqual(address.count, 17)
        XCTAssertEqual(Multipoint.deviceListRequest, [0x36, 0x02])
        XCTAssertEqual(Multipoint.switchSource(address: address), [0x3C, 0x01] + address)
        XCTAssertEqual(Multipoint.setConnected(false, address: address), [0x3C, 0x02, 0x00] + address)
        XCTAssertNil(Multipoint.switchSource(address: [0x01]))

        var payload: [UInt8] = [0x37, 0x02, 0x01]
        payload.append(contentsOf: address)
        payload.append(0x01)
        payload.append(contentsOf: [0x00, 0x04, 0x04])
        let name = Array("Phone".utf8)
        payload.append(UInt8(name.count))
        payload.append(contentsOf: name)
        payload.append(0x01)
        guard case .devices(let devices) = Multipoint.parse(payload) else {
            return XCTFail("expected a device list")
        }
        XCTAssertEqual(devices.map(\.name), ["Phone"])
        XCTAssertTrue(devices[0].isConnected)
        XCTAssertTrue(devices[0].isPlaying)

        guard case .support(let list, let canSwitch) = Multipoint.parse([0x07, 0x00, 0x02, 0x32, 0x01, 0x31, 0x01]) else {
            return XCTFail("expected support functions")
        }
        XCTAssertTrue(list)
        XCTAssertTrue(canSwitch)
        guard case .support(let hidden, _) = Multipoint.parse([0x07, 0x00, 0x01, 0x10, 0x01]) else {
            return XCTFail("expected an empty capability")
        }
        XCTAssertFalse(hidden)
    }

    func testLowBatteryAlertsOncePerDropAndSkipsTheCase() {
        var tracker = BatteryAlertTracker(threshold: 20)
        var was = BatteryReading()
        var now = BatteryReading()
        now.left = 18
        now.right = 30
        now.caseLevel = 5
        XCTAssertEqual(tracker.drops(from: was, to: now), [BatteryAlert(place: .left, level: 18)])
        XCTAssertTrue(tracker.drops(from: now, to: now).isEmpty)
        was = now
        now.left = 15
        XCTAssertEqual(tracker.drops(from: was, to: now), [BatteryAlert(place: .left, level: 15)])
        tracker.includeCase = true
        was = now
        now.caseLevel = 4
        XCTAssertEqual(tracker.drops(from: was, to: now), [BatteryAlert(place: .case, level: 4)])
    }

    func testRejectedFrameDoesNotAcknowledge() {
        var bad = Frame(dataType: 0x0C, sequence: 0, payload: [0x67, 0x17, 0x01, 0x01, 0x00, 0x00, 0x05]).encoded()
        bad[bad.count - 2] = bad[bad.count - 2] &+ 1
        let session = ControlSession(model: .wh1000xm5)
        let acks = session.receive(bad)
        XCTAssertTrue(acks.isEmpty)
        XCTAssertEqual(session.rejectedFrames, 1)
        XCTAssertNil(session.state.noise)
    }
}

private func bytes(_ hex: String) -> [UInt8] {
    var out: [UInt8] = []
    var index = hex.startIndex
    while index < hex.endIndex {
        let next = hex.index(index, offsetBy: 2)
        out.append(UInt8(hex[index..<next], radix: 16)!)
        index = next
    }
    return out
}

private func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
}

private extension HeadphoneModel {
    func detectOrder() -> String { rawValue }
}

private extension Frame {
    static func pullPayload(_ encoded: [UInt8]) -> [UInt8] {
        var buffer = encoded
        guard case .frame(let frame) = pull(&buffer) else { return [] }
        return frame.payload
    }
}
