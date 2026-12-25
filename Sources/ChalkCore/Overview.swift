import Foundation

/// Everything that needs more than one session to know. It's worked out from scratch each time something changes, so nothing old can linger.
public struct Overview: Sendable {
    public struct Scored: Hashable, Sendable {
        public var load: Double
        public var basis: Load.Basis
    }

    public struct Week: Hashable, Identifiable, Sendable {
        public var start: Date
        public var distance = 0.0
        public var climb = 0.0
        public var time: TimeInterval = 0
        public var runs = 0, lifts = 0, sets = 0
        public var runLoad = 0.0, liftLoad = 0.0
        /// Load for each of the seven days.
        public var days = Array(repeating: 0.0, count: 7)
        public var id: Date { start }
        public var load: Double { runLoad + liftLoad }
        public init(start: Date) { self.start = start }
    }

    public struct Record: Hashable, Identifiable, Sendable {
        public var run: UUID
        public var date: Date
        public var time: TimeInterval
        public var id: UUID { run }
    }

    /// The best of one lift on one day.
    public struct LiftDay: Hashable, Identifiable, Sendable {
        public var session: UUID
        public var date: Date
        public var best: Double?
        public var heaviest: Double
        public var volume: Double
        public var sets: Int
        public var mostReps: Int
        public var id: UUID { session }
    }

    /// Load of every session, by its id.
    public private(set) var scores: [UUID: Scored] = [:]
    public private(set) var firstDay: Date?
    public private(set) var standings: [Standing] = []
    /// How much of today's fitness came from lifting, day by day.
    public private(set) var liftFitness: [Double] = []
    /// Every week since the first session, oldest first, quiet ones too.
    public private(set) var weeks: [Week] = []
    /// Fastest first.
    public private(set) var records: [Mark: [Record]] = [:]
    public private(set) var proofs: [(proof: Race.Proof, run: UUID)] = []
    /// How fast you are now, from the best thing you ran lately.
    public private(set) var score: Double?
    public private(set) var routes: [Route] = []
    /// Oldest first.
    public private(set) var lifts: [Exercise.ID: [LiftDay]] = [:]

    public init() {}

    /// - Parameter joined: runs you said are on the same route even if the map disagrees, by route.
    public init(runs: [Run], digests: [UUID: Digest], sessions: [GymSession], body: Body, calendar: Calendar = .current, now: Date = .now) {
        let runs = runs.filter { digests[$0.id] != nil }.sorted { $0.start < $1.start }, sessions = sessions.filter { $0.end != nil }.sorted { $0.start < $1.start }

        // How fast you are, first, since runs without heart rate lean on it.
        for run in runs where run.countsForRecords {
            guard let d = digests[run.id] else { continue }
            for b in d.bests {
                records[b.mark, default: []].append(Record(run: run.id, date: run.start, time: b.time))
                proofs.append((Race.Proof(distance: b.mark.rawValue, time: b.time, daysAgo: max(0, now.timeIntervalSince(run.start) / 86400)), run.id))
            }
        }
        for mark in records.keys { records[mark]?.sort { $0.time < $1.time } }
        proofs = proofs.filter { $0.proof.distance >= 1500 && $0.proof.daysAgo <= 120 && (20...85).contains($0.proof.score) }
        score = Race.guess(5000, from: proofs.map(\.proof)).map { Race.score($0.likely, over: 5000) }
        let threshold: Double = {
            if let score { return Race.threshold(score) }
            // With nothing fast to go by, most running is taken to be easy.
            let speeds = runs.compactMap { digests[$0.id] }.filter { $0.moving > 300 }.map { $0.flat / $0.moving }.sorted()
            return speeds.isEmpty ? 3 : speeds[speeds.count / 2] / 0.8
        }()

        // Some people rate low and some rate high. Runs that have both a rating and heart rate show which, and even it out.
        let both = runs.compactMap { run -> Double? in
            guard let d = digests[run.id], let effort = run.effort, let heart = Load.fromRates(d.rates, lasting: d.moving, body: body) else { return nil }
            let feel = Load.fromFeel(effort, lasting: d.moving)
            return feel > 0 ? heart / feel : nil
        }
        let even = both.count >= 5 ? min(1.6, max(0.6, Story.middle(both))) : 1
        for run in runs {
            guard let d = digests[run.id] else { continue }
            let s = Load.of(run, d, body: body, threshold: threshold)
            scores[run.id] = Scored(load: s.load * (s.basis == .feel ? even : 1), basis: s.basis)
        }
        for s in sessions { scores[s.id] = Scored(load: s.load * (s.effort == nil ? 1 : even), basis: s.effort == nil ? .pace : .feel) }

        // Days and weeks.
        let starts = [runs.first?.start, sessions.first?.start].compactMap { $0 }
        if let first = starts.min().map({ calendar.startOfDay(for: $0) }) {
            firstDay = first
            let today = calendar.startOfDay(for: max(now, runs.last?.start ?? now, sessions.last?.start ?? now))
            func day(_ date: Date) -> Int { calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: date)).day ?? 0 }
            var all = Array(repeating: 0.0, count: day(today) + 1), lifting = all
            var byWeek: [Date: Week] = [:]
            func week(_ date: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date) }
            var w = week(first)
            while w <= today { byWeek[w] = Week(start: w); w = calendar.date(byAdding: .weekOfYear, value: 1, to: w) ?? today.addingTimeInterval(86400) }
            func place(_ date: Date) -> (Date, Int) { let s = week(date); return (s, min(6, max(0, calendar.dateComponents([.day], from: s, to: calendar.startOfDay(for: date)).day ?? 0))) }
            for run in runs {
                guard let d = digests[run.id], let load = scores[run.id]?.load else { continue }
                all[day(run.start)] += load
                let (s, i) = place(run.start)
                byWeek[s, default: Week(start: s)].distance += d.distance
                byWeek[s]?.climb += d.up; byWeek[s]?.time += d.moving; byWeek[s]?.runs += 1; byWeek[s]?.runLoad += load; byWeek[s]?.days[i] += load
            }
            for g in sessions {
                guard let load = scores[g.id]?.load else { continue }
                all[day(g.start)] += load; lifting[day(g.start)] += load
                let (s, i) = place(g.start)
                byWeek[s, default: Week(start: s)].time += g.length
                byWeek[s]?.lifts += 1; byWeek[s]?.sets += g.sets; byWeek[s]?.liftLoad += load; byWeek[s]?.days[i] += load
            }
            weeks = byWeek.values.sorted { $0.start < $1.start }
            standings = Trend.standings(all)
            liftFitness = Trend.standings(lifting).map(\.fitness)
        }

        routes = Routes.group(runs.compactMap { r in digests[r.id].map { (r.id, $0.path, $0.distance) } }).sorted { $0.runs.count > $1.runs.count }

        for g in sessions {
            for block in g.blocks where !block.working.isEmpty {
                let w = block.working
                lifts[block.exercise.id, default: []].append(LiftDay(session: g.id, date: g.start, best: block.best, heaviest: w.map(\.kilograms).max() ?? 0, volume: block.volume, sets: w.count, mostReps: w.map(\.reps).max() ?? 0))
            }
        }
    }

    public func date(of day: Int, _ calendar: Calendar = .current) -> Date { firstDay.flatMap { calendar.date(byAdding: .day, value: day, to: $0) } ?? .now }
    public func route(of run: UUID) -> Route? { routes.first { $0.runs.contains(run) } }

    /// Where this run's time stands among all of yours over that distance, 1 for the fastest.
    public func rank(_ run: UUID, _ mark: Mark) -> Int? { records[mark]?.firstIndex { $0.run == run }.map { $0 + 1 } }

    public func guess(_ distance: Double) -> (guess: Race.Guess, run: UUID)? {
        guard let g = Race.guess(distance, from: proofs.map(\.proof)), let run = proofs.first(where: { $0.proof == g.from })?.run else { return nil }
        return (g, run)
    }

    /// The last four full weeks: the range their loads fall in, and how much was usually done by this weekday. Weeks you marked as off don't count.
    /// - Parameter day: 0 for the first day of the week.
    public func usual(before week: Date, day: Int, skipping: Set<Date> = []) -> (range: ClosedRange<Double>, byNow: Double)? {
        let past = weeks.filter { $0.start < week && !skipping.contains($0.start) }.suffix(4)
        guard past.count >= 3 else { return nil }
        let mean = past.map(\.load).reduce(0, +) / Double(past.count), byNow = past.map { $0.days.prefix(day + 1).reduce(0, +) }.reduce(0, +) / Double(past.count)
        return mean > 0 ? (mean * 0.8...mean * 1.2, byNow) : nil
    }
}

/// How this week compares, in words that don't pretend to know more than they do.
public enum Standard: Sendable {
    case less, usual, more, muchMore
    public static func of(_ load: Double, _ range: ClosedRange<Double>) -> Standard {
        load < range.lowerBound ? .less : load <= range.upperBound ? .usual : load <= range.upperBound * 1.25 ? .more : .muchMore
    }
}
