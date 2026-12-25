import Foundation

/// A month or a year in the gym, beside the one before.
public struct GymReport: Hashable, Sendable {
    public struct Sum: Hashable, Sendable {
        public var sessions = 0, sets = 0, reps = 0
        public var time = 0.0, volume = 0.0
        init(_ all: [GymSession]) {
            for s in all { sessions += 1; sets += s.sets; time += s.length; volume += s.volume; reps += s.blocks.reduce(0) { $0 + $1.working.reduce(0) { $0 + ($1.seconds == nil && $1.meters == nil ? $1.reps : 0) } } }
        }
    }
    public struct Lifted: Hashable, Identifiable, Sendable {
        public var exercise: Exercise
        public var sets: Int
        /// The one-rep estimate at its best, and how that compares with the best before.
        public var best, gain: Double?
        public var id: String { exercise.id }
    }
    public struct Record: Hashable, Identifiable, Sendable { public var session: UUID; public var date: Date; public var exercise: Exercise; public var feat: Gym.Feat; public var id: String { "\(session)\(exercise.id)" } }

    public var span: DateInterval
    public var now, before: Sum
    public var days: Set<Date>
    public var muscles, musclesBefore: [Muscle: Double]
    public var top: [Lifted]
    public var records: [Record]

    /// - Parameter unit: `.month` or `.year`.
    public init?(_ all: [GymSession], containing date: Date, _ unit: Calendar.Component, _ calendar: Calendar = .current) {
        guard let span = calendar.dateInterval(of: unit, for: date), let old = calendar.dateInterval(of: unit, for: span.start.addingTimeInterval(-3600)) else { return nil }
        // The end of one month is the start of the next.
        func within(_ i: DateInterval) -> [GymSession] { all.filter { $0.start >= i.start && $0.start < i.end } }
        let mine = within(span), last = within(old)
        self.span = span
        (now, before) = (Sum(mine), Sum(last))
        days = Set(mine.map { calendar.startOfDay(for: $0.start) })
        (muscles, musclesBefore) = (Gym.sets(mine), Gym.sets(last))

        // The best of each exercise as it stood before this began, carried forward for records.
        var tops = Gym.tops(all.filter { $0.start < span.start }), found: [Record] = []
        let stood = tops
        for s in mine.sorted(by: { $0.start < $1.start }) {
            for b in s.blocks {
                let top = tops[b.exercise.id] ?? .init()
                if let best = b.working.compactMap({ l in Gym.feat(l, b.exercise.kind, over: top).map { ($0, l) } }).max(by: { $0.1.kilograms < $1.1.kilograms }) { found.append(.init(session: s.id, date: s.start, exercise: b.exercise, feat: best.0)) }
            }
            for (id, t) in Gym.tops([s]) { tops[id] = (tops[id] ?? .init()).joined(t) }
        }
        // One for each exercise, the latest, which is the best.
        var seen: Set<String> = []
        records = found.reversed().filter { seen.insert($0.exercise.id).inserted }

        let blocks = Dictionary(grouping: mine.flatMap(\.blocks), by: \.exercise.id)
        top = blocks.values.compactMap { bs in
            guard let e = bs.first?.exercise else { return nil }
            let best = bs.compactMap(\.best).max()
            return Lifted(exercise: e, sets: bs.reduce(0) { $0 + $1.sets }, best: best, gain: best.flatMap { b in stood[e.id]?.best.map { b - $0 } })
        }
        .filter { $0.sets > 0 }.sorted { ($0.sets, $1.exercise.name) > ($1.sets, $0.exercise.name) }
    }
}

extension Gym.Top {
    func joined(_ o: Gym.Top) -> Gym.Top {
        var t = self
        t.times += o.times
        t.heaviest = max(heaviest, o.heaviest); t.reps = max(reps, o.reps); t.seconds = max(seconds, o.seconds); t.meters = max(meters, o.meters)
        t.best = [best, o.best].compactMap(\.self).max(); t.least = [least, o.least].compactMap(\.self).min()
        return t
    }
}

extension Gym {
    /// Sets for each muscle, week by week, the oldest first. Weeks begin as the calendar says.
    public static func weekly(_ sessions: [GymSession], weeks: Int, now: Date = .now, _ calendar: Calendar = .current) -> [(start: Date, sets: [Muscle: Double])] {
        guard let this = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        return (0..<weeks).reversed().compactMap { n in
            guard let a = calendar.date(byAdding: .weekOfYear, value: -n, to: this), let b = calendar.date(byAdding: .weekOfYear, value: 1, to: a) else { return nil }
            return (a, sets(sessions.filter { $0.start >= a && $0.start < b }))
        }
    }

    /// Weeks in a row with a session, up to this one. A week that isn't over yet doesn't break it.
    public static func streak(_ sessions: [GymSession], now: Date = .now, _ calendar: Calendar = .current) -> Int {
        let weeks = Set(sessions.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0.start)?.start })
        guard var at = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return 0 }
        var n = 0
        if weeks.contains(at) { n = 1 }
        while let before = calendar.date(byAdding: .weekOfYear, value: -1, to: at), weeks.contains(before) { n += 1; at = before }
        return n
    }
}
