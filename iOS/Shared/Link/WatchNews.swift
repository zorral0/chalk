import ChalkCore
import Foundation

/// A way round you've run before, with your own times on it to run against.
struct Way: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var distance: Double
    var times: Int
    /// The last time you ran it.
    var ran = Date.distantPast
    @Packed var path: [Place]
    var best: Chase
    var last: Chase
}

/// A stretch you time yourself on, and the best you've done.
struct Timed: Codable, Hashable, Identifiable, Sendable {
    var stretch: Stretch
    var best: Stretch.Pass?
    var times: Int
    var id: UUID { stretch.id }
}

/// What the phone tells the watch, so the watch works without it. Only the newest one counts.
struct WatchNews: Codable, Equatable, Sendable {
    /// One thing to do on one day. The phone sends a few days ahead, so a morning without the phone still knows its plan.
    struct Day: Codable, Hashable, Identifiable, Sendable {
        /// Any time on that day.
        var date: Date
        /// What the phone calls it, such as "Tempo".
        var name: String
        var planned: Planned
        /// The routine to open on a lifting day.
        var routine: Routine.ID?
        var id: UUID { planned.id }
    }
    /// A distance people race, your best time over it, and what you'd likely run today.
    struct Mark: Codable, Hashable, Identifiable, Sendable {
        var name: String
        var distance: Double
        var best, likely: TimeInterval?
        var id: Double { distance }
    }
    struct Week: Codable, Hashable, Sendable {
        var start: Date
        var distance, load: Double
        var runs, lifts: Int
        /// Meters you want to run in a week, if you've set a goal.
        var goal: Double?
        var fitness, form: Double
    }

    /// A day of the program you're on, the way its week asks for it.
    struct Coming: Codable, Hashable, Identifiable, Sendable {
        var routine: Routine
        var isLight: Bool
        /// "Week 2 of 6, 3 reps in reserve".
        var words: String
        var id: UUID { routine.id }
    }

    var routines = Routine.starters
    /// The next days of your program, in order. All that's new since the first version may be missing.
    var coming: [Coming]?
    /// Where you lift, and what there is.
    var place: GymPlace?
    /// Notes that stay with an exercise.
    var pins: [Exercise.ID: String]?
    var warmUps: [Gym.WarmUp]?
    /// The last sets from one routine, where they differ from the last ones anywhere. By routine and exercise.
    var lastIn: [String: [Lift]]?
    /// The exercises you've added yourself. The watch knows the rest.
    var own: [Exercise] = []
    /// The working sets from the last time you did each exercise, in the order you did them.
    var last: [Exercise.ID: [Lift]] = [:]
    /// The best you've done of each exercise.
    var tops: [Exercise.ID: Gym.Top] = [:]
    /// What your bar weighs, in kilograms.
    var bar = 20.0
    var days: [Day] = []
    var body = ChalkCore.Body()
    /// Kilometers, and kilograms. Nil lets the watch follow its region.
    var metric, kilos: Bool?
    var setup: Setup?
    var ways: [Way] = []
    var timed: [Timed] = []
    var marks: [Mark] = []
    var week: Week?

    init(routines: [Routine] = Routine.starters, own: [Exercise] = [], sessions: [GymSession] = [], days: [Day] = [], body: ChalkCore.Body = .init(), metric: Bool? = nil, kilos: Bool? = nil) {
        self.routines = routines; self.own = own; self.days = days; self.body = body; self.metric = metric; self.kilos = kilos
        tops = Gym.tops(sessions)
        for session in sessions.sorted(by: { $0.start > $1.start }) {
            for block in session.blocks where last[block.exercise.id] == nil && !block.working.isEmpty { last[block.exercise.id] = block.working }
        }
    }

    /// What to lift with: your gym, or an ordinary one with your bar.
    var gym: GymPlace {
        if let place { return place }
        var g = GymPlace(isMetric: Show.kilos)
        if bar != 20 { g.bars[Gear.barbell.rawValue] = Show.kilos ? bar : (bar * Show.pounds / 5).rounded() * 5 }
        return g
    }

    /// Squats on a heavy day say little about a light one, so a routine goes by its own last time.
    mutating func learn(_ sessions: [GymSession]) {
        var out: [String: [Lift]] = [:]
        for r in routines + (coming ?? []).map(\.routine) {
            for i in r.items { if let sets = Gym.lastBlock(i.exercise, in: sessions, named: r.name)?.block.working, sets != last[i.exercise] { out[Self.key(r.id, i.exercise)] = sets } }
        }
        lastIn = out.isEmpty ? nil : out
    }
    func before(_ e: Exercise.ID, in routine: Routine.ID) -> [Lift]? { lastIn?[Self.key(routine, e)] }
    private static func key(_ r: Routine.ID, _ e: Exercise.ID) -> String { "\(r.uuidString.prefix(8)) \(e)" }

    /// Adds a session the phone hasn't seen yet, so the next one goes by it all the same.
    mutating func take(_ s: GymSession) {
        for b in s.blocks where !b.working.isEmpty {
            last[b.exercise.id] = b.working
            if let r = s.routine { lastIn?[Self.key(r, b.exercise.id)] = nil }
            var top = tops[b.exercise.id] ?? Gym.Top()
            for l in b.working { top.take(l) }
            tops[b.exercise.id] = top
        }
        days.removeAll { $0.planned.isLift && Calendar.current.isDate($0.date, inSameDayAs: s.start) && ($0.routine == nil || $0.routine == s.routine) }
        if let r = s.routine, let i = coming?.firstIndex(where: { $0.id == r }) { coming?.remove(at: i) }
    }

    /// A routine or a day of your program.
    func routine(_ id: Routine.ID?) -> Routine? { id.flatMap { id in (coming ?? []).first { $0.id == id }?.routine ?? routines.first { $0.id == id } } }

    var exercises: [Exercise] { own + Exercise.known.filter { known in !own.contains { $0.id == known.id } } }
    func exercise(_ id: Exercise.ID) -> Exercise? { exercises.first { $0.id == id } }
    func today(_ now: Date = .now) -> [Day] { days.filter { Calendar.current.isDate($0.date, inSameDayAs: now) && $0.planned.kind != .rest } }
}
