import ChalkCore
import Foundation

// How sets, records and exercises are put in words, the same on the phone and the watch.

extension Lift {
    /// "82.5 kg × 8", "+10 kg × 5", "12 reps", "0:45" or "40 kg, 20 m".
    func words(_ kind: Exercise.Kind) -> String {
        switch kind {
        case .time: return kilograms > 0 ? "\(Show.weight(kilograms)), \(Show.clock(seconds ?? 0))" : Show.clock(seconds ?? 0)
        case .distance: return kilograms > 0 ? "\(Show.weight(kilograms)), \(Show.stretch(meters ?? 0))" : Show.stretch(meters ?? 0)
        case .assisted: return kilograms > 0 ? "−\(Show.weight(kilograms)) × \(reps)" : Show.count(reps, "rep")
        case .bodyweight: return kilograms > 0 ? "+\(Show.weight(kilograms)) × \(reps)" : Show.count(reps, "rep")
        case .weight, .eachHand: return kilograms > 0 ? "\(Show.weight(kilograms)) × \(reps)" : Show.count(reps, "rep")
        }
    }

    /// To tell which of two sets was the bigger one.
    func size(_ kind: Exercise.Kind) -> (Double, Double) {
        switch kind {
        case .time: (seconds ?? 0, kilograms)
        case .distance: (kilograms, meters ?? 0)
        case .assisted: (-kilograms, Double(reps))
        case .weight, .eachHand, .bodyweight: (kilograms, Double(reps))
        }
    }

    /// The same without the unit, for a narrow column: "82.5 × 8".
    func brief(_ kind: Exercise.Kind) -> String {
        let w = Show.weightOnly(kilograms)
        switch kind {
        case .time: return Show.clock(seconds ?? 0)
        case .distance: return Show.stretch(meters ?? 0)
        case .assisted: return kilograms > 0 ? "−\(w) × \(reps)" : "\(reps)"
        case .bodyweight: return kilograms > 0 ? "+\(w) × \(reps)" : "\(reps)"
        case .weight, .eachHand: return kilograms > 0 ? "\(w) × \(reps)" : "\(reps)"
        }
    }
}

extension Show {
    /// How far a sled went or a weight was carried: "20 m" or "22 yd".
    static func stretch(_ meters: Double) -> String { "\(stretchOnly(meters)) \(stretchName)" }
    static func stretchOnly(_ meters: Double) -> String { "\(Int((metric ? meters : meters / 0.9144).rounded()))" }
    static var stretchName: String { metric ? "m" : "yd" }
    static func stretched(_ shown: Double) -> Double { metric ? shown : shown * 0.9144 }
    /// "8–12", or "5" when both ends are the same.
    static func reps(_ low: Int, _ high: Int) -> String { low >= high ? "\(low)" : "\(low)–\(high)" }
}

extension Gym.Feat {
    /// What to call it: "Heaviest yet".
    var title: String {
        switch self {
        case .heaviest: "Heaviest yet"
        case .strongest: "Strongest yet"
        case .mostReps: "Most reps yet"
        case .longest: "Longest yet"
        case .leastHelp: "Least help yet"
        case .farthest: "Farthest yet"
        }
    }
    func words(_ lift: Lift, _ kind: Exercise.Kind) -> String {
        if case .strongest(let best) = self { return "\(lift.words(kind)), about \(Show.rounded(best)) for one" }
        return lift.words(kind)
    }
    /// Without the set beside it: "82.5 kg" or "about 101 kg for one".
    var amount: String {
        switch self {
        case .heaviest(let w): Show.weight(w)
        case .strongest(let w): "about \(Show.rounded(w)) for one"
        case .mostReps(let n): Show.count(n, "rep")
        case .longest(let t): Show.clock(t)
        case .leastHelp(let w): w > 0 ? "\(Show.weight(w)) of help" : "no help at all"
        case .farthest(let m): Show.stretch(m)
        }
    }
}

extension Exercise.Kind {
    var name: String {
        switch self {
        case .weight: "Weight and reps"
        case .eachHand: "Weight in each hand"
        case .bodyweight: "Your own weight"
        case .assisted: "With help from a machine"
        case .time: "Time"
        case .distance: "Weight and distance"
        }
    }
    /// Heads the column of weights.
    var weightHead: String {
        switch self {
        case .bodyweight: "+\(Show.weightName)"
        case .assisted: "−\(Show.weightName)"
        case .eachHand: "\(Show.weightName) each"
        default: Show.weightName
        }
    }
}
