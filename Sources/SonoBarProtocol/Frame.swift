import Foundation

/// One Sony MDR frame, after byte-unstuffing.
///
/// On the wire a frame is `0x3E`, an escaped body, then `0x3C`. The body is
/// `type | sequence | payload length (uint32 big-endian) | payload | checksum`.
/// The checksum is the sum of those body bytes, modulo 256, taken before
/// escaping. Bytes `0x3C`, `0x3D` and `0x3E` inside the body are written as
/// `0x3D` followed by `byte & 0xEF`.
public struct Frame: Equatable, Sendable {
    public enum DataType {
        public static let ack: UInt8 = 0x01
        public static let command: UInt8 = 0x0C
        public static let commandTable2: UInt8 = 0x0E
    }

    public var dataType: UInt8
    public var sequence: UInt8
    public var payload: [UInt8]

    public init(dataType: UInt8, sequence: UInt8, payload: [UInt8]) {
        self.dataType = dataType
        self.sequence = sequence
        self.payload = payload
    }

    /// ACK for a command the headphones just sent. The sequence byte is the
    /// opposite of the one they used, which is also the sequence our next
    /// command must carry.
    public static func acknowledge(receivedSequence: UInt8) -> Frame {
        Frame(dataType: DataType.ack, sequence: receivedSequence == 0 ? 1 : 0, payload: [])
    }

    public func encoded() -> [UInt8] {
        var body: [UInt8] = [dataType, sequence]
        let length = UInt32(payload.count)
        body.append(UInt8((length >> 24) & 0xFF))
        body.append(UInt8((length >> 16) & 0xFF))
        body.append(UInt8((length >> 8) & 0xFF))
        body.append(UInt8(length & 0xFF))
        body.append(contentsOf: payload)
        body.append(Self.checksum(body))
        var wire: [UInt8] = [0x3E]
        wire.append(contentsOf: Self.escape(body))
        wire.append(0x3C)
        return wire
    }

    public static func checksum(_ bytes: [UInt8]) -> UInt8 {
        var sum = 0
        for byte in bytes {
            sum = (sum + Int(byte)) & 0xFF
        }
        return UInt8(sum)
    }

    public static func escape(_ bytes: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        for byte in bytes {
            if byte == 0x3C || byte == 0x3D || byte == 0x3E {
                out.append(0x3D)
                out.append(byte & 0xEF)
            } else {
                out.append(byte)
            }
        }
        return out
    }

    public static func unescape(_ bytes: [UInt8]) -> [UInt8]? {
        var out: [UInt8] = []
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x3D {
                index += 1
                guard index < bytes.count else { return nil }
                out.append(bytes[index] | 0x10)
            } else {
                out.append(byte)
            }
            index += 1
        }
        return out
    }

    /// Pulls one frame from the front of a receive buffer.
    ///
    /// `needMore` leaves the buffer starting at the candidate `0x3E` so the
    /// next socket read can finish the frame. A rejected frame is discarded
    /// through its end marker.
    public static func pull(_ buffer: inout [UInt8]) -> Pull {
        guard let start = buffer.firstIndex(of: 0x3E) else {
            buffer.removeAll(keepingCapacity: true)
            return .needMore
        }
        if start > buffer.startIndex {
            buffer.removeSubrange(buffer.startIndex..<start)
        }
        guard buffer.count >= 2, let end = buffer.dropFirst().firstIndex(of: 0x3C) else {
            if buffer.count > 8_192 {
                buffer.removeFirst()
            }
            return .needMore
        }
        let interior = Array(buffer[buffer.index(after: buffer.startIndex)..<end])
        let consumed = buffer.distance(from: buffer.startIndex, to: buffer.index(after: end))
        guard let body = unescape(interior) else {
            buffer.removeFirst(consumed)
            return .rejected
        }
        guard let frame = decode(body) else {
            buffer.removeFirst(consumed)
            return .rejected
        }
        buffer.removeFirst(consumed)
        return .frame(frame)
    }

    public enum Pull: Equatable, Sendable {
        case needMore
        case frame(Frame)
        case rejected
    }

    private static func decode(_ body: [UInt8]) -> Frame? {
        guard body.count >= 7 else { return nil }
        let length = (Int(body[2]) << 24) | (Int(body[3]) << 16) | (Int(body[4]) << 8) | Int(body[5])
        guard length >= 0, length < 4_096 else { return nil }
        let expected = 6 + length + 1
        guard body.count == expected else { return nil }
        let covered = Array(body.prefix(6 + length))
        guard checksum(covered) == body[6 + length] else { return nil }
        let payload = Array(body[6..<(6 + length)])
        return Frame(dataType: body[0], sequence: body[1], payload: payload)
    }
}
