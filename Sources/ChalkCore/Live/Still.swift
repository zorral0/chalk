import Foundation

/// Notices when you stop and when you set off again, from the speed GPS gives.
public struct Still: Codable, Hashable, Sendable {
    public enum Change: Hashable, Sendable {
        /// You stopped at this moment, a few seconds ago.
        case stopped(TimeInterval)
        case moving
    }

    public private(set) var isStill = false
    private var slow: TimeInterval?
    private var quick = 0
    private var rested: Place?
    /// Slower than a stroll, and as quick as a brisk walk.
    private static let stop = 0.6, go = 1.3, wait = 4.0

    public init() {}

    /// - Parameter speed: meters a second. Less than nothing means GPS doesn't know.
    public mutating func look(speed: Double, place: Place, time: TimeInterval) -> Change? {
        if isStill {
            // One quick reading can be a mistake, and so can a drift of a few meters.
            quick = speed > Self.go ? quick + 1 : 0
            let far = rested.map { $0.meters(to: place) } ?? 0
            guard quick >= 2 || (speed < 0 && far > 20) || (far > 12 && speed > 0.8) else { return nil }
            (isStill, slow, quick, rested) = (false, nil, 0, nil)
            return .moving
        }
        guard speed >= 0, speed < Self.stop else { slow = nil; return nil }
        let since = slow ?? time
        slow = since
        guard time - since >= Self.wait else { return nil }
        (isStill, quick, rested) = (true, 0, place)
        return .stopped(since)
    }

    /// After you carried on by hand.
    public mutating func reset() { self = Still() }
}
