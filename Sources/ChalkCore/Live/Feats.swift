import Foundation

/// What your heart did while you lifted, as the watch saw it.
public struct Pulse: Codable, Hashable, Sendable {
    public var average, highest: Double
    /// Seconds in each heart rate zone.
    public var zones: [Double]
    /// Calories.
    public var energy: Double?
    public init(average: Double, highest: Double, zones: [Double], energy: Double? = nil) { self.average = average; self.highest = highest; self.zones = zones; self.energy = energy }

    public init?(_ b: Board) {
        guard let average = b.averageRate, let highest = b.highestRate else { return nil }
        self.init(average: average.rounded(), highest: highest.rounded(), zones: b.zones, energy: b.now.energy)
    }
}

extension Gym {
    /// The best you've done of one exercise so far.
    public struct Top: Codable, Hashable, Sendable {
        /// Sessions it comes from.
        public var times = 0
        public var heaviest = 0.0
        /// The most you could probably lift once.
        public var best: Double?
        public var reps = 0
        public var seconds = 0.0
        public var meters = 0.0
        /// The least help from the machine, for assisted exercises.
        public var least: Double?
        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            times = try c.decode(Int.self, forKey: .times); heaviest = try c.decode(Double.self, forKey: .heaviest)
            best = try c.decodeIfPresent(Double.self, forKey: .best); reps = try c.decode(Int.self, forKey: .reps); seconds = try c.decode(Double.self, forKey: .seconds)
            meters = try c.decodeIfPresent(Double.self, forKey: .meters) ?? 0; least = try c.decodeIfPresent(Double.self, forKey: .least)
        }

        public mutating func take(_ l: Lift) {
            guard l.counts else { return }
            heaviest = max(heaviest, l.kilograms)
            if let b = l.best { best = max(best ?? b, b) }
            if l.kilograms <= 0 { reps = max(reps, l.reps) }
            seconds = max(seconds, l.seconds ?? 0)
            meters = max(meters, l.meters ?? 0)
            least = min(least ?? l.kilograms, l.kilograms)
        }
    }

    /// Something you've never done before.
    public enum Feat: Codable, Hashable, Sendable {
        case heaviest(Double), strongest(Double), mostReps(Int), longest(TimeInterval), leastHelp(Double), farthest(Double)
    }

    public static func tops(_ sessions: [GymSession]) -> [Exercise.ID: Top] {
        var out: [Exercise.ID: Top] = [:]
        for s in sessions { for b in s.blocks where !b.working.isEmpty { var t = out[b.exercise.id] ?? Top(); t.times += 1; b.working.forEach { t.take($0) }; out[b.exercise.id] = t } }
        return out
    }

    /// Whether a set beats all there was. The first few times you do something, everything would, so those don't count.
    public static func feat(_ lift: Lift, _ kind: Exercise.Kind, over top: Top) -> Feat? {
        guard lift.counts, top.times >= 3 else { return nil }
        if kind == .time { return (lift.seconds ?? 0) > top.seconds && top.seconds > 0 ? .longest(lift.seconds ?? 0) : nil }
        if kind == .distance, lift.kilograms <= top.heaviest + 0.01 { return (lift.meters ?? 0) > top.meters + 0.5 && lift.kilograms >= top.heaviest - 0.01 && top.meters > 0 ? .farthest(lift.meters ?? 0) : nil }
        if kind == .assisted { return top.least.map { lift.kilograms < $0 - 0.01 } == true ? .leastHelp(lift.kilograms) : nil }
        if lift.kilograms > top.heaviest + 0.01 { return .heaviest(lift.kilograms) }
        if let best = lift.best, let old = top.best, best > old * 1.005 { return .strongest(best) }
        if lift.kilograms <= 0, top.heaviest <= 0, top.reps > 0, lift.reps > top.reps { return .mostReps(lift.reps) }
        return nil
    }
}
