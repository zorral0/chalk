import Foundation

public enum Muscle: String, Codable, CaseIterable, Sendable {
    case chest, shoulders, triceps, biceps, forearms, upperBack, lats, lowerBack, abs, glutes, quads, hamstrings, calves, hips
}

/// Something you do in the gym.
public struct Exercise: Codable, Hashable, Identifiable, Sendable {
    /// What the number on a set means.
    /// Assisted means the machine takes weight off you, so less is better. Distance is for sleds and carries.
    public enum Kind: String, Codable, CaseIterable, Sendable { case weight, eachHand, bodyweight, assisted, time, distance }

    public var id: String
    public var name: String
    public var kind: Kind
    /// What you do it with. Nil in what older versions kept, and `equipment` looks it up then.
    public var gear: Gear?
    /// What it's for, and what helps.
    public var main, helpers: [Muscle]

    public init(id: String, name: String, kind: Kind = .weight, gear: Gear? = nil, main: [Muscle], helpers: [Muscle] = []) {
        self.id = id
        self.name = name
        self.kind = kind
        self.gear = gear
        self.main = main
        self.helpers = helpers
    }
}

public struct Lift: Codable, Hashable, Identifiable, Sendable {
    /// Failed is a set taken until no more would go. A drop is done right after the set before it, with less on.
    public enum Kind: String, Codable, CaseIterable, Sendable { case warmUp, working, failed, drop }

    public var id: UUID
    public var kind: Kind
    /// Kilograms, in each hand if that's how the exercise is counted, or added to bodyweight.
    public var kilograms: Double
    public var reps: Int
    /// For planks and the like.
    public var seconds: TimeInterval?
    /// For sleds and carries.
    public var meters: Double?
    /// How many more you could have done.
    public var left: Int?
    public var done: Date?

    public init(id: UUID = UUID(), kind: Kind = .working, kilograms: Double = 0, reps: Int = 0, seconds: TimeInterval? = nil, meters: Double? = nil, left: Int? = nil, done: Date? = nil) {
        self.id = id
        self.kind = kind
        self.kilograms = kilograms
        self.reps = reps
        self.seconds = seconds
        self.meters = meters
        self.left = left
        self.done = done
    }

    public var counts: Bool { kind != .warmUp && done != nil && (reps > 0 || (seconds ?? 0) > 0 || (meters ?? 0) > 0) }
    /// A drop belongs to the set before it, so it adds weight moved but isn't a set of its own.
    public var isSet: Bool { counts && kind != .drop }

    /// The most you could probably lift once (Brzycki, 1993). Past 10 reps the published formulas drift apart, so there isn't one.
    public var best: Double? {
        guard counts, kilograms > 0, (1...10).contains(reps) else { return nil }
        return reps == 1 ? kilograms : kilograms * 36 / Double(37 - reps)
    }
}

/// One exercise in a session, with its sets.
public struct Block: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var exercise: Exercise
    public var lifts: [Lift]
    public var note: String
    /// Exercises with the same number are done in turn, without resting in between.
    public var group: Int?

    public init(id: UUID = UUID(), exercise: Exercise, lifts: [Lift] = [], note: String = "", group: Int? = nil) {
        self.group = group
        self.id = id
        self.exercise = exercise
        self.lifts = lifts
        self.note = note
    }

    public var working: [Lift] { lifts.filter(\.counts) }
    public var sets: Int { lifts.count(where: \.isSet) }
    public var best: Double? { working.compactMap(\.best).max() }
    /// Kilograms moved in working sets, both hands counted.
    public var volume: Double {
        guard ![.time, .assisted, .distance].contains(exercise.kind) else { return 0 }
        return working.reduce(0) { $0 + $1.kilograms * Double($1.reps) } * (exercise.kind == .eachHand ? 2 : 1)
    }
}

public struct GymSession: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var start: Date
    public var end: Date?
    public var blocks: [Block]
    /// How hard all of it felt, 1 to 10.
    public var effort: Double?
    public var note: String
    /// What the place it came from calls it, so bringing it in twice doesn't make two.
    public var key: String?
    /// Nil without a watch on.
    public var pulse: Pulse?
    /// The routine it was started from.
    public var routine: UUID?

    public init(id: UUID = UUID(), name: String, start: Date, end: Date? = nil, blocks: [Block] = [], effort: Double? = nil, note: String = "", key: String? = nil) {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
        self.blocks = blocks
        self.effort = effort
        self.note = note
        self.key = key
    }

    /// Anything added later is allowed to be missing, so old files always open.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decodeIfPresent(Date.self, forKey: .end)
        blocks = try c.decodeIfPresent([Block].self, forKey: .blocks) ?? []
        effort = try c.decodeIfPresent(Double.self, forKey: .effort)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        key = try c.decodeIfPresent(String.self, forKey: .key)
        pulse = try? c.decodeIfPresent(Pulse.self, forKey: .pulse)
        routine = try? c.decodeIfPresent(UUID.self, forKey: .routine)
    }

    public var length: TimeInterval { max(0, (end ?? start).timeIntervalSince(start)) }
    public var volume: Double { blocks.reduce(0) { $0 + $1.volume } }
    public var sets: Int { blocks.reduce(0) { $0 + $1.sets } }

    /// Lifting barely shows in heart rate, so how hard it felt decides. Without that, sets stand in: about 4 for each.
    /// Without a rating it goes by the sets. Without those either, as from another app, it counts as a middling session, since nothing at all is surely wrong.
    public var load: Double {
        if let effort { return Load.fromFeel(effort, lasting: length) }
        return sets > 0 ? min(120, Double(sets) * 4) : Load.fromFeel(5, lasting: min(length, 5400))
    }
}

public enum Gym {
    /// Sets for each muscle: a whole one for what an exercise is for, half for what helps.
    public static func sets(_ sessions: [GymSession]) -> [Muscle: Double] {
        var out: [Muscle: Double] = [:]
        for block in sessions.flatMap(\.blocks) {
            let n = Double(block.sets)
            for m in Set(block.exercise.main) { out[m, default: 0] += n }
            for m in Set(block.exercise.helpers).subtracting(block.exercise.main) { out[m, default: 0] += n / 2 }
        }
        return out.filter { $0.value > 0 }
    }

    /// The working sets from the last time you did this, newest session first.
    public static func lastTime(_ exercise: Exercise.ID, in sessions: [GymSession]) -> [Lift]? {
        sessions.sorted { $0.start > $1.start }.lazy.compactMap { $0.blocks.first { $0.exercise.id == exercise && !$0.working.isEmpty }?.working }.first
    }

    /// What to try next: one more rep until every set reaches the top of the range, then a little more weight from the bottom of it.
    public static func next(after last: [Lift], reps: ClosedRange<Int> = 6...10, step: Double = 2.5) -> (kilograms: Double, reps: Int)? {
        guard let weight = last.map(\.kilograms).max(), let fewest = last.filter({ $0.kilograms == weight }).map(\.reps).min() else { return nil }
        if fewest >= reps.upperBound { return (weight + step, reps.lowerBound) }
        // Missing the bottom of the range by a lot means it's too heavy.
        if fewest < reps.lowerBound - 2 { return (max(0, weight - step), reps.lowerBound) }
        return (weight, max(reps.lowerBound, fewest + 1))
    }

    /// Plates for each side of the bar, heaviest first, and what couldn't be made.
    public static func plates(for kilograms: Double, bar: Double = 20, having: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]) -> (each: [Double], short: Double) {
        var side = max(0, (kilograms - bar) / 2), out: [Double] = []
        for p in having.sorted(by: >) { while side >= p - 0.001 { out.append(p); side -= p } }
        return (out, max(0, side * 2))
    }
}
