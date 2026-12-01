import Foundation

/// One device the headphones know about, from command table 2.
///
/// These commands are sent only with data type `0x0E`. On table 1 the same
/// command numbers belong to a different family, including firmware update,
/// which SonoBar never sends.
public struct MultipointDevice: Equatable, Sendable, Identifiable {
    /// Seventeen ASCII bytes, echoed back unchanged when switching or disconnecting.
    public var addressBytes: [UInt8]
    public var name: String
    /// Zero while the device is only paired. Non-zero while it is connected.
    public var connectionSlot: UInt8
    public var isPlaying: Bool

    public init(addressBytes: [UInt8], name: String, connectionSlot: UInt8, isPlaying: Bool) {
        self.addressBytes = addressBytes
        self.name = name
        self.connectionSlot = connectionSlot
        self.isPlaying = isPlaying
    }

    public var id: String { address }
    public var address: String { String(decoding: addressBytes, as: UTF8.self) }
    public var isConnected: Bool { connectionSlot != 0 }
}

public enum Multipoint {
    public static let listFunction: UInt8 = 0x32
    public static let classicListFunction: UInt8 = 0x30
    public static let switchFunction: UInt8 = 0x31

    public static let supportRequest: [UInt8] = [0x06, 0x00]
    public static let deviceListRequest: [UInt8] = [0x36, 0x02]

    public static func switchSource(address: [UInt8]) -> [UInt8]? {
        guard address.count == 17 else { return nil }
        return [0x3C, 0x01] + address
    }

    public static func setConnected(_ connected: Bool, address: [UInt8]) -> [UInt8]? {
        guard address.count == 17 else { return nil }
        return [0x3C, 0x02, connected ? 0x01 : 0x00] + address
    }

    public enum Event: Equatable, Sendable {
        case support(list: Bool, canSwitch: Bool)
        case devices([MultipointDevice])
        case ignored
    }

    /// Parses a command-table-2 payload. Returns nil when the bytes are not a multipoint message.
    public static func parse(_ payload: [UInt8]) -> Event? {
        guard let command = payload.first else { return nil }
        switch command {
        case 0x07:
            return parseSupport(payload)
        case 0x37, 0x39:
            return parseDeviceList(payload)
        case 0x3D:
            return .ignored
        default:
            return nil
        }
    }

    private static func parseSupport(_ payload: [UInt8]) -> Event? {
        guard payload.count >= 3, payload[0] == 0x07 else { return nil }
        let count = Int(payload[2])
        guard payload.count >= 3 + count * 2 else { return nil }
        var functions = Set<UInt8>()
        for index in 0..<count {
            functions.insert(payload[3 + index * 2])
        }
        let list = functions.contains(listFunction) || functions.contains(classicListFunction)
        return .support(list: list, canSwitch: functions.contains(switchFunction))
    }

    private static func parseDeviceList(_ payload: [UInt8]) -> Event? {
        guard payload.count >= 3, payload[1] == 0x02 || payload[1] == 0x00 else { return nil }
        let withClass = payload[1] == 0x02
        var index = 3
        let count = Int(payload[2])
        var devices: [MultipointDevice] = []
        for _ in 0..<count {
            guard index + 18 <= payload.count else { return nil }
            let address = Array(payload[index..<(index + 17)])
            index += 17
            let slot = payload[index]
            index += 1
            if withClass {
                guard index + 3 <= payload.count else { return nil }
                index += 3
            }
            guard index < payload.count else { return nil }
            let nameLength = Int(payload[index])
            index += 1
            guard index + nameLength <= payload.count else { return nil }
            let nameBytes = Array(payload[index..<(index + nameLength)])
            index += nameLength
            let name = String(bytes: nameBytes, encoding: .utf8) ?? ""
            devices.append(MultipointDevice(
                addressBytes: address,
                name: name,
                connectionSlot: slot,
                isPlaying: false
            ))
        }
        let playbackSlot: UInt8 = index < payload.count ? payload[index] : 0
        for offset in devices.indices where devices[offset].isConnected {
            devices[offset].isPlaying = devices[offset].connectionSlot == playbackSlot
        }
        return .devices(devices)
    }
}
