import Foundation

/// One part of a workout, such as "800 m at 4:10".
public struct Step: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case warmUp, work, rest, coolDown }
    public enum Goal: Codable, Hashable, Sendable { case distance(Double), time(TimeInterval), open }

    public var kind: Kind
    public var goal: Goal
    /// Seconds for each meter, quickest first.
    public var pace: ClosedRange<Double>?

    public init(_ kind: Kind, _ goal: Goal, pace: ClosedRange<Double>? = nil) { self.kind = kind; self.goal = goal; self.pace = pace }
}

public struct Workout: Codable, Hashable, Identifiable, Sendable {
    /// A few steps done several times over.
    public struct Set: Codable, Hashable, Sendable {
        public var times: Int
        public var steps: [Step]
        public init(_ times: Int = 1, _ steps: [Step]) { self.times = times; self.steps = steps }
    }

    public var id: UUID
    public var name: String
    public var sets: [Set]
    public init(id: UUID = UUID(), name: String, sets: [Set]) { self.id = id; self.name = name; self.sets = sets }

    /// Every step in the order you do them.
    public var steps: [Step] { sets.flatMap { s in (0..<max(1, s.times)).flatMap { _ in s.steps } } }

    /// Roughly how far it goes, taking an easy pace where none is set.
    public func distance(easy: Double) -> Double {
        steps.reduce(0) { sum, s in
            switch s.goal {
            case .distance(let d): sum + d
            case .time(let t): sum + t / (s.pace.map { ($0.lowerBound + $0.upperBound) / 2 } ?? easy * (s.kind == .rest ? 1.25 : 1))
            case .open: sum
            }
        }
    }
}

/// Follows a workout while you run it.
public struct Coach: Codable, Hashable, Sendable {
    public let steps: [Step]
    public private(set) var index = 0
    private var fromDistance = 0.0
    private var fromTime = 0.0

    public init(_ workout: Workout) { steps = workout.steps }

    public var step: Step? { steps.indices.contains(index) ? steps[index] : nil }
    public var next: Step? { steps.indices.contains(index + 1) ? steps[index + 1] : nil }
    public var isOver: Bool { index >= steps.count }

    /// Tells it how far you've gone. Answers true when that began a new step.
    public mutating func update(distance: Double, time: TimeInterval) -> Bool {
        var moved = false
        while let step {
            switch step.goal {
            case .distance(let d) where distance - fromDistance >= d: fromDistance += d; fromTime = time
            case .time(let t) where time - fromTime >= t: fromTime += t; fromDistance = distance
            default: return moved
            }
            index += 1
            moved = true
        }
        return moved
    }

    public mutating func skip(distance: Double, time: TimeInterval) {
        guard !isOver else { return }
        index += 1; fromDistance = distance; fromTime = time
    }

    /// What's left of this step, in meters or seconds, and how much of it is done.
    public func left(distance: Double, time: TimeInterval) -> (goal: Step.Goal, done: Double)? {
        guard let step else { return nil }
        switch step.goal {
        case .distance(let d): return (.distance(max(0, d - (distance - fromDistance))), min(1, max(0, (distance - fromDistance) / d)))
        case .time(let t): return (.time(max(0, t - (time - fromTime))), min(1, max(0, (time - fromTime) / t)))
        case .open: return (.open, 0)
        }
    }

    /// How far and how long this step has gone on.
    public func soFar(distance: Double, time: TimeInterval) -> (distance: Double, time: TimeInterval) { (distance - fromDistance, time - fromTime) }
}

/// Paces to train at, from how fast you can race (Daniels' shares of your best oxygen use).
public enum Effortful: String, Codable, CaseIterable, Sendable {
    case easy, marathon, threshold, interval, fast

    var share: ClosedRange<Double> {
        switch self {
        case .easy: 0.62...0.72
        case .marathon: 0.77...0.82
        case .threshold: 0.86...0.89
        case .interval: 0.96...1.0
        case .fast: 1.05...1.1
        }
    }

    /// Seconds for each meter, quickest first.
    public func pace(_ score: Double) -> ClosedRange<Double> {
        let quick = 60 / Race.speed(score * share.upperBound), slow = 60 / Race.speed(score * share.lowerBound)
        return quick...max(quick, slow)
    }
}

extension Race {
    /// Meters a minute that need this much oxygen.
    static func speed(_ oxygen: Double) -> Double {
        let a = 0.000104, b = 0.182258, c = -4.60 - oxygen
        return (-b + sqrt(b * b - 4 * a * c)) / (2 * a)
    }

    /// Meters each second you could hold for an hour.
    public static func threshold(_ score: Double) -> Double { speed(score * share(60)) / 60 }
}
