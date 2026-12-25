import ChalkCore
import Foundation

/// What you set out to do. Everything in it is optional.
struct RunPlan: Codable, Hashable, Sendable {
    var isIndoor = false
    var workout: Workout?
    /// A distance or a time to reach.
    var goal: Step.Goal?
    /// What you're running against.
    var chase: Chase?
    /// The way round, drawn on the map.
    var way: Way?
    /// Seconds ahead of the chase when you passed its end. Written down then, since you may run on.
    var lead: Double?

    /// The aim in a few words, for the countdown.
    var aim: String? {
        if let chase { return "Beat \(Show.clock(chase.time))" }
        if let goal { return goal.words }
        if let workout { return Show.count(workout.steps.count, "step") }
        return way.map { Show.distance($0.distance) }
    }
    var name: String { workout?.name ?? way?.name ?? "" }
    /// Meters to the end, when there is one.
    var distance: Double? { if case .distance(let d) = goal { return d }; return way?.distance ?? chase?.distance }
}
