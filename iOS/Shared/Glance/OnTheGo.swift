import ActivityKit
import Foundation

/// What the Lock Screen and the Dynamic Island show during a run or a gym session.
/// The words are made by the app, because a widget can't see which units you chose.
struct OnTheGo: ActivityAttributes {
    struct Number: Codable, Hashable, Sendable { var value, name, symbol: String }

    struct ContentState: Codable, Hashable, Sendable {
        var title: String
        var detail: String?
        var numbers: [Number]
        /// The clock counts from here by itself, or stands still at `stopped`.
        var from: Date
        var stopped: TimeInterval?
        var restStart, restEnd: Date?
        /// In the gym: the exercise and the set that come next, which a button ticks.
        var next, set: String?
        var isPaused: Bool { stopped != nil }
    }

    var isRun: Bool
}
