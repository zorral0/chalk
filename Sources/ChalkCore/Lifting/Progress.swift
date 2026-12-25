import Foundation

/// What a routine asks of an exercise.
public struct Ask: Codable, Hashable, Sendable {
    public var low, high: Int
    /// Seconds between sets.
    public var rest: TimeInterval
    /// Reps to keep back. Nil when it's up to you.
    public var left: Int?
    /// An easy week: fewer sets, a little lighter, nowhere near your limit.
    public var isLight: Bool
    public init(low: Int = 8, high: Int = 12, rest: TimeInterval = 120, left: Int? = nil, isLight: Bool = false) { self.low = low; self.high = max(low, high); self.rest = rest; self.left = left; self.isLight = isLight }
    public init(_ item: Routine.Item) { self.init(low: item.low, high: item.high, rest: item.rest, left: item.left) }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(low: try c.decodeIfPresent(Int.self, forKey: .low) ?? 8, high: try c.decodeIfPresent(Int.self, forKey: .high) ?? 12, rest: try c.decodeIfPresent(TimeInterval.self, forKey: .rest) ?? 120, left: try c.decodeIfPresent(Int.self, forKey: .left), isLight: try c.decodeIfPresent(Bool.self, forKey: .isLight) ?? false)
    }
}

extension Gym {
    /// About how many times a weight would go, from a set you did. Epley's formula (1985), which also holds past ten reps, unlike the one for records.
    static func reach(_ kilograms: Double, from l: Lift) -> Double {
        guard kilograms > 0, l.kilograms > 0 else { return 0 }
        return 30 * (l.kilograms * (1 + Double(l.reps + (l.left ?? 0)) / 30) / kilograms - 1)
    }

    /// The same set last time, for each set of an exercise: warm-ups beside warm-ups, drops beside drops.
    public static func before(_ lifts: [Lift], last: [Lift]) -> [Lift.ID: Lift] {
        func pile(_ k: Lift.Kind) -> Int { k == .warmUp ? 0 : k == .drop ? 2 : 1 }
        let old = Dictionary(grouping: last.filter { $0.done != nil }) { pile($0.kind) }
        var seen: [Int: Int] = [:], out: [Lift.ID: Lift] = [:]
        for l in lifts {
            let p = pile(l.kind), n = seen[p, default: 0]
            seen[p] = n + 1
            if let o = old[p], o.indices.contains(n) { out[l.id] = o[n] }
        }
        return out
    }

    /// Every set from the last time, warm-ups too. From this routine if you've done it there, since squats on a heavy day say little about a light one.
    public static func lastBlock(_ exercise: Exercise.ID, in sessions: [GymSession], named routine: String? = nil) -> (block: Block, date: Date)? {
        let all = sessions.sorted { $0.start > $1.start }.lazy.compactMap { s in s.blocks.first { $0.exercise.id == exercise && !$0.working.isEmpty }.map { (block: $0, date: s.start, name: s.name) } }
        let found = routine.flatMap { r in all.first { $0.name == r } }, newest = all.first
        // Unless that was long ago.
        if let found, let newest, newest.date.timeIntervalSince(found.date) < 21 * 86400 { return (found.block, found.date) }
        return newest.map { ($0.block, $0.date) }
    }

    /// What to try for every set.
    ///
    /// Every set that fell short gets one more rep, until all of them reach the top. Then the next weight there is, but only once you could do it for the bottom of the range:
    /// where the next dumbbell is a big jump, a few more reps come first.
    public static func targets(_ e: Exercise, _ ask: Ask, sets: Int, last: [Lift]?, at place: GymPlace) -> [Lift] {
        let done = (last ?? []).filter(\.isSet), count = ask.isLight ? max(1, Int((Double(sets) * 0.6).rounded())) : max(1, sets)
        func all(_ make: (Int) -> Lift) -> [Lift] { (0..<count).map(make) }
        func old(_ n: Int) -> Lift? { done.indices.contains(n) ? done[n] : done.last }

        if e.kind == .time {
            return all { n in
                guard let o = old(n)?.seconds else { return Lift(kilograms: 0, reps: 1, seconds: 30) }
                // Five seconds more when all of them were held as long as the first.
                let held = done.compactMap(\.seconds), even = (held.max() ?? 0) - (held.min() ?? 0) < 3
                return Lift(kilograms: old(n)?.kilograms ?? 0, reps: 1, seconds: ask.isLight ? (o * 0.7 / 5).rounded() * 5 : even && o < 180 ? o + 5 : o)
            }
        }
        if e.kind == .distance { return all { n in Lift(kilograms: old(n)?.kilograms ?? 0, reps: 1, meters: old(n)?.meters ?? 20) } }
        guard let top = e.kind == .assisted ? done.map(\.kilograms).min() : done.map(\.kilograms).max() else { return all { _ in Lift(reps: ask.low) } }

        let best = done.filter { $0.kilograms == top }, fewest = best.map(\.reps).min() ?? ask.low, keep = ask.left ?? 0
        if ask.isLight { return all { _ in Lift(kilograms: e.kind == .assisted ? top : place.near(top * 0.9, e), reps: ask.low) } }
        // Nothing to add weight to: one more rep, past the range too.
        if top <= 0, e.kind == .bodyweight { return all { n in Lift(reps: max(1, (old(n)?.reps ?? ask.low) + ((old(n)?.reps ?? 0) <= (done.first?.reps ?? 0) ? 1 : 0))) } }
        if fewest >= ask.high {
            if e.kind == .assisted { return all { _ in Lift(kilograms: place.down(top, e) ?? 0, reps: ask.low) } }
            if let next = place.up(top, e), let ref = best.max(by: { $0.reps < $1.reps }) {
                let could = Int(reach(next, from: ref).rounded(.down)) - keep
                // Lifting a little closer to the limit is fine for one step of the weight.
                if could >= ask.low - 1 || e.kind == .bodyweight { return all { _ in Lift(kilograms: next, reps: min(ask.high, max(ask.low, could))) } }
            }
            return all { n in Lift(kilograms: top, reps: (old(n)?.reps ?? fewest) + 1) }
        }
        // Missing the bottom by a lot means it's too heavy.
        if fewest < ask.low - 2 {
            if e.kind == .assisted { return all { _ in Lift(kilograms: place.up(top, e) ?? top, reps: ask.low) } }
            return all { _ in Lift(kilograms: place.down(top, e) ?? top, reps: ask.low) }
        }
        let first = best.first?.reps ?? ask.low
        return all { n in
            let o = done.indices.contains(n) && done[n].kilograms == top ? done[n].reps : fewest
            // A set that went better than the first already is asked for no more than that.
            return Lift(kilograms: top, reps: min(max(ask.high, first), max(ask.low, o + 1)))
        }
    }

    /// Something to change in the sets that are left, after how the last one went.
    public struct Advice: Hashable, Sendable {
        public var kilograms: Double
        public var reps: Int
        public var isLighter: Bool
    }

    /// Nil when the plan still fits. The next set usually goes about a rep worse than the one before.
    public static func advice(after l: Lift, _ e: Exercise, _ ask: Ask, next: Lift, at place: GymPlace) -> Advice? {
        guard [.weight, .eachHand].contains(e.kind), l.isSet, l.kilograms > 0, next.kilograms > 0, !ask.isLight else { return nil }
        let keep = ask.left ?? 0, could = reach(next.kilograms, from: l) - 1 - Double(keep)
        if could < Double(ask.low) - 1 {
            var w = next.kilograms
            while let down = place.down(w, e), down > next.kilograms * 0.7 { w = down; if reach(w, from: l) - 1 - Double(keep) >= Double(ask.low) { break } }
            guard w < next.kilograms else { return nil }
            return Advice(kilograms: w, reps: max(ask.low, min(ask.high, Int(reach(w, from: l) - 1 - Double(keep)))), isLighter: true)
        }
        if could > Double(ask.high) + 3, next.kilograms <= l.kilograms, let up = place.up(next.kilograms, e), reach(up, from: l) - 1 - Double(keep) >= Double(ask.low) {
            return Advice(kilograms: up, reps: max(ask.low, min(ask.high, Int(reach(up, from: l) - 1 - Double(keep)))), isLighter: false)
        }
        return nil
    }

    /// Lighter sets to work up with: a share of the weight and how many times.
    public struct WarmUp: Codable, Hashable, Sendable {
        public var share: Double
        public var reps: Int
        public init(_ share: Double, _ reps: Int) { self.share = share; self.reps = reps }
        public static let usual: [WarmUp] = [.init(0.4, 8), .init(0.6, 5), .init(0.8, 3)]
    }

    /// Nothing lighter than the empty bar, and nothing twice.
    public static func warmUps(to kilograms: Double, _ e: Exercise, _ plan: [WarmUp] = WarmUp.usual, at place: GymPlace) -> [Lift] {
        guard kilograms > 0, [.weight, .eachHand].contains(e.kind) else { return [] }
        var out: [Lift] = []
        for w in plan {
            let kg = place.near(kilograms * w.share, e)
            guard kg > 0, kg < kilograms - 0.01, kg > (out.last?.kilograms ?? 0) + 0.01 else { continue }
            out.append(Lift(kind: .warmUp, kilograms: kg, reps: w.reps))
        }
        return out
    }

    /// Drops go down by a fifth each time.
    public static func drop(after l: Lift, _ e: Exercise, at place: GymPlace) -> Lift { Lift(kind: .drop, kilograms: e.kind == .bodyweight ? 0 : place.near(l.kilograms * 0.8, e), reps: l.reps, seconds: l.seconds, meters: l.meters) }

    /// A lift that hasn't gone up for a while.
    public struct Stall: Hashable, Sendable { public var sessions: Int; public var since: Date; public var best: Double }

    /// Four sessions and three weeks without a better one, from the newest back. A light week or two isn't enough to say so.
    public static func stall(_ days: [(date: Date, best: Double)], now: Date = .now) -> Stall? {
        guard days.count >= 6, let last = days.last, now.timeIntervalSince(last.date) < 28 * 86400, let top = days.max(by: { $0.best < $1.best * 1.003 }) else { return nil }
        let after = days.filter { $0.date > top.date }
        guard after.count >= 4, last.date.timeIntervalSince(top.date) >= 21 * 86400 else { return nil }
        return Stall(sessions: after.count, since: top.date, best: top.best)
    }
}
