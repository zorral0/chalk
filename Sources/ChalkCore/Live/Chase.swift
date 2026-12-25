import Foundation

/// Something to run against: an even pace, or one of your own runs.
public struct Chase: Codable, Hashable, Sendable {
    public var name: String
    /// Meters from start to finish.
    public var distance: Double
    /// Seconds at each of the equal steps from the start to the end.
    private var marks: [Double]

    /// The same pace all the way.
    public init(name: String, distance: Double, time: TimeInterval) { (self.name, self.distance, marks) = (name, distance, [0, time]) }

    /// One of your runs, just as you ran it.
    /// - Parameter from: where in the run to begin, for a best effort inside a longer one.
    public init?(name: String, track: Track, from: Double = 0, distance length: Double? = nil, steps: Int = 60) {
        let length = min(length ?? track.distance, track.distance - from)
        guard length >= 100, let start = track.moving(at: from) else { return nil }
        self.name = name
        distance = length
        marks = (0...steps).map { (track.moving(at: min(track.distance, from + length * Double($0) / Double(steps))) ?? track.moving) - start }
        guard let last = marks.last, last > 0 else { return nil }
    }

    public var time: TimeInterval { marks[marks.count - 1] }
    /// The same pace all the way. Anything else is one of your own runs, which leaves out the time you stood still.
    public var isEven: Bool { marks.count == 2 }
    public var pace: Double { time / distance }

    /// When it passed this distance. Past its end it carries on at its own average.
    public func time(at meters: Double) -> TimeInterval {
        guard meters < distance else { return time + (meters - distance) * pace }
        let at = max(0, meters) / distance * Double(marks.count - 1), i = min(marks.count - 2, Int(at))
        return marks[i] + (marks[i + 1] - marks[i]) * (at - Double(i))
    }

    /// How far it had got by then.
    public func distance(at seconds: TimeInterval) -> Double {
        guard seconds < time else { return distance + (seconds - time) / pace }
        guard let i = marks.lastIndex(where: { $0 <= max(0, seconds) }), i < marks.count - 1 else { return 0 }
        let gap = marks[i + 1] - marks[i], part = gap > 0 ? (seconds - marks[i]) / gap : 0
        return distance * (Double(i) + max(0, part)) / Double(marks.count - 1)
    }

    /// How far ahead you are, in seconds and in meters. Behind is less than nothing.
    public func lead(distance meters: Double, time seconds: TimeInterval) -> (seconds: Double, meters: Double) { (time(at: meters) - seconds, meters - distance(at: seconds)) }
}
