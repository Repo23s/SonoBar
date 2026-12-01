import Foundation

public struct BatteryAlert: Equatable, Sendable {
    public enum Place: String, Equatable, Sendable {
        case single
        case left
        case right
        case `case`
    }

    public var place: Place
    public var level: Int

    public init(place: Place, level: Int) {
        self.place = place
        self.level = level
    }
}

/// One notification each time a bud or the single battery falls to a new level
/// at or below the threshold. The case is skipped unless `includeCase` is on.
public struct BatteryAlertTracker: Equatable, Sendable {
    public var threshold: Int
    public var includeCase: Bool
    public var lastAlerted: [String: Int]

    public init(threshold: Int = 20, includeCase: Bool = false, lastAlerted: [String: Int] = [:]) {
        self.threshold = min(100, max(1, threshold))
        self.includeCase = includeCase
        self.lastAlerted = lastAlerted
    }

    public mutating func drops(from previous: BatteryReading, to current: BatteryReading) -> [BatteryAlert] {
        var alerts: [BatteryAlert] = []
        consider(.single, previous: previous.single, current: current.single, into: &alerts)
        consider(.left, previous: previous.left, current: current.left, into: &alerts)
        consider(.right, previous: previous.right, current: current.right, into: &alerts)
        if includeCase {
            consider(.case, previous: previous.caseLevel, current: current.caseLevel, into: &alerts)
        }
        return alerts
    }

    private mutating func consider(
        _ place: BatteryAlert.Place,
        previous: Int?,
        current: Int?,
        into alerts: inout [BatteryAlert]
    ) {
        guard let current, current <= threshold else { return }
        guard previous == nil || current < previous! else { return }
        if lastAlerted[place.rawValue] == current { return }
        lastAlerted[place.rawValue] = current
        alerts.append(BatteryAlert(place: place, level: current))
    }
}
