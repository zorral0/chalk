import Foundation

/// What an exercise is done with.
public enum Gear: String, Codable, CaseIterable, Sendable {
    case barbell, dumbbell, machine, cable, smith, ezBar, trapBar, kettlebell, bench, pullUpBar, bars, band, plate, sled, other, none

    public var name: String {
        switch self {
        case .barbell: "Barbell"
        case .dumbbell: "Dumbbells"
        case .machine: "Machine"
        case .cable: "Cable"
        case .smith: "Smith machine"
        case .ezBar: "EZ bar"
        case .trapBar: "Trap bar"
        case .kettlebell: "Kettlebell"
        case .bench: "Bench"
        case .pullUpBar: "Pull-up bar"
        case .bars: "Dip bars"
        case .band: "Band"
        case .plate: "Plate"
        case .sled: "Sled"
        case .other: "Something else"
        case .none: "Nothing"
        }
    }

    /// Loaded with plates on both ends.
    public var isBar: Bool { [.barbell, .ezBar, .trapBar, .smith].contains(self) }
    /// What the empty bar weighs, in pounds and in kilograms, the way each is sold.
    public func bar(kilos: Bool) -> Double? {
        switch self {
        case .barbell: kilos ? 20 : 45
        case .trapBar: kilos ? 25 : 55
        case .ezBar: kilos ? 10 : 20
        case .smith: kilos ? 10 : 20
        default: nil
        }
    }
}

extension Exercise {
    public var equipment: Gear { gear ?? Self.byID[id]?.gear ?? .other }
    /// Loaded with plates on both ends of a bar. An inverted row only hangs from one.
    public var usesBar: Bool { equipment.isBar && [.weight, .eachHand].contains(kind) }
    public var move: Move? { Self.moves[id] }

    /// Others that train the same thing, the closest first.
    public func similar(in all: [Exercise] = Exercise.known, having gear: Set<Gear>? = nil) -> [Exercise] {
        func score(_ e: Exercise) -> Double {
            let same = Set(main).intersection(e.main).count
            guard same > 0 else { return 0 }
            var n = Double(same) / Double(Set(main).union(e.main).count) * 4 + Double(Set(helpers).intersection(e.helpers).count) * 0.4
            if let move, e.move == move { n += 1.5 } else if let a = move?.family, a == e.move?.family { n += 1.5 }
            if main.first == e.main.first { n += 1 }
            return n
        }
        return all.filter { $0.id != id && (gear?.contains($0.equipment) ?? true) }.map { ($0, score($0)) }.filter { $0.1 >= 2 }.sorted { ($0.1, $1.0.name) > ($1.1, $0.0.name) }.map(\.0)
    }
}

/// A place you lift, with what it has.
public struct GymPlace: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var gear: Set<Gear>
    /// Plates it has, in the unit on its floor.
    public var plates: [Double]
    public var isMetric: Bool
    /// The step from one dumbbell to the next, and one pin of a stack to the next, in that unit.
    public var dumbbells, stack: Double
    /// The heaviest dumbbell. Nil when you've never run out.
    public var heaviestDumbbell: Double?
    /// What the empty bars weigh, where that's not the usual.
    public var bars: [String: Double]

    public init(id: UUID = UUID(), name: String = "My Gym", isMetric: Bool) {
        self.id = id
        self.name = name
        self.isMetric = isMetric
        gear = Set(Gear.allCases)
        plates = isMetric ? [25, 20, 15, 10, 5, 2.5, 1.25] : [45, 35, 25, 10, 5, 2.5]
        dumbbells = isMetric ? 2 : 5
        stack = isMetric ? 5 : 10
        bars = [:]
    }

    public static let pounds = 2.2046226218
    private var unit: Double { isMetric ? 1 : 1 / Self.pounds }

    public func bar(_ g: Gear) -> Double { bars[g.rawValue] ?? g.bar(kilos: isMetric) ?? 0 }

    /// Up to the next weight there is, in kilograms. Nil when there's nothing heavier, or nothing to count in steps.
    public func up(_ kilograms: Double, _ e: Exercise) -> Double? { step(kilograms, e, 1) }
    public func down(_ kilograms: Double, _ e: Exercise) -> Double? { step(kilograms, e, -1) }

    /// The closest one can get, in kilograms.
    public func near(_ kilograms: Double, _ e: Exercise) -> Double {
        guard kilograms > 0 else { return 0 }
        let by = every(e), from = start(e), n = ((kilograms / unit - from) / by).rounded()
        return max(from, cap(e, from + n * by)) * unit
    }

    private func start(_ e: Exercise) -> Double { e.usesBar ? bar(e.equipment) : 0 }
    private func cap(_ e: Exercise, _ x: Double) -> Double { if let top = heaviestDumbbell, e.equipment == .dumbbell { return min(top, x) }; return x }
    /// How far apart weights are, in the gym's unit.
    public func every(_ e: Exercise) -> Double {
        switch e.equipment {
        case .barbell, .ezBar, .trapBar, .smith: (plates.min() ?? (isMetric ? 1.25 : 2.5)) * 2
        case .dumbbell, .kettlebell: dumbbells
        case .machine, .cable: stack
        default: plates.min() ?? (isMetric ? 1.25 : 2.5)
        }
    }

    private func step(_ kilograms: Double, _ e: Exercise, _ way: Double) -> Double? {
        let by = every(e), from = start(e), now = kilograms / unit
        guard by > 0 else { return nil }
        // From something in between, the next real one counts, not a whole step past it.
        let n = (now - from) / by, next = from + (way > 0 ? (n + 0.02).rounded(.down) + 1 : (n - 0.02).rounded(.up) - 1) * by
        guard next >= from, cap(e, next) == next else { return nil }
        return next * unit
    }

    /// Plates for each side of the bar, and what couldn't be made, in the gym's unit.
    public func load(_ kilograms: Double, _ e: Exercise) -> (each: [Double], short: Double) { Gym.plates(for: kilograms / unit, bar: bar(e.equipment), having: plates) }
}
