import Foundation

/// One kilometer or mile of a run. The last one is usually shorter.
public struct Split: Hashable, Sendable {
    public var number: Int
    public var from, to: Double
    /// Seconds spent moving.
    public var moving: TimeInterval
    /// The clock at each end, for matching with heart rate.
    public var span: Span

    public init(number: Int, from: Double, to: Double, moving: TimeInterval, span: Span) { self.number = number; self.from = from; self.to = to; self.moving = moving; self.span = span }

    public var distance: Double { to - from }
    /// Seconds for each meter.
    public var pace: Double { distance > 0 ? moving / distance : 0 }
}

extension Track {
    /// - Parameter length: 1000 for kilometers, 1609.344 for miles.
    public func splits(every length: Double = 1000) -> [Split] {
        guard length > 0, distance > 0 else { return [] }
        var out: [Split] = [], from = 0.0
        while distance - from > 1 {
            // A few meters left over belong to the split before them.
            let to = distance - from < length + 10 ? distance : from + length
            guard let a = moving(at: from), let b = moving(at: to), let start = time(at: from), let end = time(at: to) else { break }
            out.append(Split(number: out.count + 1, from: from, to: to, moving: b - a, span: Span(start, end)))
            from = to
        }
        return out
    }
}

/// Distances worth a record.
public enum Mark: Double, CaseIterable, Codable, Sendable {
    case m400 = 400, half800 = 804.672, k1 = 1000, mile = 1609.344, mile2 = 3218.688, k5 = 5000, k10 = 10000
    case k15 = 15000, mile10 = 16093.44, k20 = 20000, half = 21097.5, k30 = 30000, marathon = 42195

    public var name: String {
        switch self {
        case .m400: "400 m"
        case .half800: "½ mile"
        case .k1: "1 km"
        case .mile: "1 mile"
        case .mile2: "2 miles"
        case .k5: "5 km"
        case .k10: "10 km"
        case .k15: "15 km"
        case .mile10: "10 miles"
        case .k20: "20 km"
        case .half: "Half marathon"
        case .k30: "30 km"
        case .marathon: "Marathon"
        }
    }
}

/// The fastest stretch of a given length inside a run. The clock doesn't stop at red lights, the same as in a race.
/// It does for a short pause you pressed yourself, as it did on your wrist. A long one counts, or hard bits with rests between them would pass for one run.
public struct Effort: Hashable, Sendable {
    public var distance: Double
    public var span: Span
    /// Meters into the run where it began.
    public var from: Double
    /// Seconds paused in it that were left out.
    public var paused: TimeInterval = 0
    public var time: TimeInterval { span.length - paused }

    /// What's left out for these pauses: all of it up to 2% of the time, else nothing.
    static func leftOut(_ paused: TimeInterval, of time: TimeInterval) -> TimeInterval { paused > 0 && paused <= time * 0.02 ? paused : 0 }
    public var pace: Double { time / distance }
}

extension Track {
    public func best(_ length: Double) -> Effort? {
        guard length > 0, distance >= length else { return nil }
        var best: Effort?
        // Time over a sliding stretch changes in straight lines between readings, so the fastest one starts or ends on a reading.
        func look(_ from: Double) {
            guard from >= 0, from + length <= distance, let start = leaving(from), let end = time(at: from + length), end > start else { return }
            let paused = pauses.isEmpty ? 0 : Effort.leftOut(pauses.reduce(0) { $0 + max(0, min($1.end, end) - max($1.start, start)) }, of: end - start)
            if best.map({ end - start - paused < $0.time }) ?? true { best = Effort(distance: length, span: Span(start, end), from: from, paused: paused) }
        }
        for p in points { look(p.distance); look(p.distance - length) }
        return best
    }

    public func bests() -> [Mark: Effort] {
        Dictionary(uniqueKeysWithValues: Mark.allCases.compactMap { m in best(m.rawValue).map { (m, $0) } })
    }

    /// When you last stood this far in. An effort that begins after a stop doesn't include the stop.
    private func leaving(_ distance: Double) -> TimeInterval? {
        guard distance <= self.distance else { return nil }
        // The last reading at or before it.
        var low = 0, high = points.count - 1
        while low < high { let mid = (low + high + 1) / 2; if points[mid].distance <= distance { low = mid } else { high = mid - 1 } }
        let a = points[low]
        guard low + 1 < points.count, distance > a.distance else { return a.time }
        let b = points[low + 1]
        return a.time + (b.time - a.time) * (distance - a.distance) / (b.distance - a.distance)
    }
}
