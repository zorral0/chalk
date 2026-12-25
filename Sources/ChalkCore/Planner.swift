import Foundation

/// How your week goes, for planning the next one.
public struct Habits: Codable, Hashable, Sendable {
    public var runs, lifts: Int
    /// The day for the long run, 1 for Sunday to 7 for Saturday.
    public var longDay: Int
    public var race: Date?
    public var raceDistance: Double?
    public init(runs: Int = 3, lifts: Int = 2, longDay: Int = 1, race: Date? = nil, raceDistance: Double? = nil) {
        self.runs = runs; self.lifts = lifts; self.longDay = longDay; self.race = race; self.raceDistance = raceDistance
    }
}

/// What a day is for.
public struct Planned: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case easy, long, tempo, intervals, race, legs, upper, fullBody, rest }
    public var id: UUID
    /// 1 for Sunday to 7 for Saturday.
    public var weekday: Int
    public var kind: Kind
    /// Meters, for a run.
    public var distance: Double
    public var workout: Workout?

    /// The same day and kind always get the same id, so a plan that's worked out again is still the same plan.
    public init(weekday: Int, kind: Kind, distance: Double = 0, workout: Workout? = nil) { id = Import.id(for: "plan \(weekday) \(kind.rawValue)"); self.weekday = weekday; self.kind = kind; self.distance = distance; self.workout = workout }

    public var isRun: Bool { [.easy, .long, .tempo, .intervals, .race].contains(kind) }
    public var isLift: Bool { [.legs, .upper, .fullBody].contains(kind) }
    /// Hard enough that tired legs would spoil it.
    public var isHard: Bool { [.long, .tempo, .intervals, .race].contains(kind) }
}

/// Lays out a week of running and lifting together.
///
/// The rules, in order: hard runs never land on neighboring days; heavy legs never come the day before a hard run; a hard run and heavy legs
/// share a day if there's no other way, so easy days stay easy; and distance grows by a tenth at most, with an easier week every fourth.
public enum Planner {
    /// - Parameters:
    ///   - recent: meters you've been running each week.
    ///   - number: which week of the plan this is, from 0.
    public static func week(_ habits: Habits, recent: Double, score: Double, number: Int = 0, weeksToRace: Int? = nil) -> [Planned] {
        let runs = min(6, max(1, habits.runs)), lifts = min(4, max(0, habits.lifts))
        let total = distance(recent, runs: runs, number: number, weeksToRace: weeksToRace)
        func day(_ after: Int) -> Int { (habits.longDay - 1 + after + 70) % 7 + 1 }

        // Days after the long run. The hard one goes as far from it as it can.
        let hardDays: [Int] = runs >= 5 ? [2, 4] : runs >= 2 ? [3] : []
        let easyDays = [5, 1, 2, 4, 6, 3].filter { !hardDays.contains($0) }
        var out: [Planned] = []
        let long = runs == 1 ? total : total * (runs == 2 ? 0.58 : runs == 3 ? 0.45 : runs == 4 ? 0.36 : 0.3)
        out.append(Planned(weekday: day(0), kind: .long, distance: round(long)))
        let rest = total - long, each = rest / Double(max(1, runs - 1))
        for (i, d) in hardDays.enumerated() {
            // Every other week the one hard day changes, so neither kind is left out.
            let kind: Planned.Kind = hardDays.count > 1 ? (i == 0 ? .intervals : .tempo) : number % 2 == 0 ? .tempo : .intervals
            let w = kind == .tempo ? tempo(each, score) : intervals(each, score)
            out.append(Planned(weekday: day(d), kind: kind, distance: round(w.distance(easy: middle(Effortful.easy.pace(score)))), workout: w))
        }
        for d in easyDays.prefix(max(0, runs - 1 - hardDays.count)) { out.append(Planned(weekday: day(d), kind: .easy, distance: round(each))) }

        let hard = Set([0] + hardDays)
        // The day after a long run is for the upper body. Legs go where the next day is easy, on a hard day if need be.
        let legsDay = [1, 4, 5, 3, 2].first { d in !hard.contains((d + 1) % 7) && !hard.contains(d) && d != 1 } ?? hardDays.last ?? 4
        var kinds: [(Planned.Kind, [Int])] = switch lifts {
        case 0: []
        case 1: [(.fullBody, [legsDay])]
        case 2: [(.legs, [legsDay]), (.upper, [1, 2, 5, 6])]
        case 3: [(.legs, [legsDay]), (.upper, [1, 2, 6]), (.upper, [5, 6, 2])]
        default: [(.legs, [legsDay]), (.upper, [1, 2, 6]), (.upper, [5, 6, 2]), (.legs, [hardDays.first ?? 2, 2, 3])]
        }
        // In the last two weeks before a race the legs are left alone.
        if let weeksToRace, weeksToRace < 2 { kinds.removeAll { $0.0 == .legs || $0.0 == .fullBody } }
        for (kind, days) in kinds {
            let taken = Set(out.filter(\.isLift).map(\.weekday))
            guard let d = days.first(where: { !taken.contains(day($0)) }) else { continue }
            out.append(Planned(weekday: day(d), kind: kind))
        }
        if weeksToRace == 0, let race = habits.race, let far = habits.raceDistance {
            let on = Calendar.current.component(.weekday, from: race)
            out.removeAll { $0.weekday == on || ($0.isHard && $0.kind != .race) }
            out.append(Planned(weekday: on, kind: .race, distance: far))
        }
        return out.sorted { ($0.weekday, $0.isLift ? 1 : 0) < ($1.weekday, $1.isLift ? 1 : 0) }
    }

    static func distance(_ recent: Double, runs: Int, number: Int, weeksToRace: Int?) -> Double {
        // Somebody starting out gets about 3 km a run.
        let base = max(recent, Double(runs) * 3000)
        if let weeksToRace, weeksToRace < 3 { return base * [0.4, 0.6, 0.8][max(0, weeksToRace)] }
        let grown = min(base * 1.6, base * pow(1.07, Double(number - number / 4)))
        return number % 4 == 3 ? grown * 0.75 : grown
    }

    static func round(_ meters: Double) -> Double { max(2000, (meters / 500).rounded() * 500) }
    static func middle(_ r: ClosedRange<Double>) -> Double { (r.lowerBound + r.upperBound) / 2 }

    static func tempo(_ meters: Double, _ score: Double) -> Workout {
        let easy = Effortful.easy.pace(score), hard = Effortful.threshold.pace(score)
        let minutes = min(40, max(12, (meters * 0.5 * middle(hard) / 60 / 4).rounded() * 4))
        return Workout(id: Import.id(for: "tempo \(minutes)"), name: "Tempo", sets: [.init(1, [Step(.warmUp, .time(600), pace: easy)]), .init(1, [Step(.work, .time(minutes * 60), pace: hard)]), .init(1, [Step(.coolDown, .time(480), pace: easy)])])
    }

    static func intervals(_ meters: Double, _ score: Double) -> Workout {
        let easy = Effortful.easy.pace(score), hard = Effortful.interval.pace(score)
        let each = meters > 9000 ? 1000.0 : meters > 5500 ? 800 : 400
        let times = Int(min(10, max(4, (meters * 0.45 / each).rounded())))
        // Resting about as long as four fifths of the hard part.
        let rest = max(60, (each * middle(hard) * 0.8 / 15).rounded() * 15)
        return Workout(id: Import.id(for: "intervals \(times) \(each)"), name: "\(times) × \(Int(each)) m", sets: [.init(1, [Step(.warmUp, .time(600), pace: easy)]), .init(times, [Step(.work, .distance(each), pace: hard), Step(.rest, .time(rest))]), .init(1, [Step(.coolDown, .time(480), pace: easy)])])
    }
}

/// Something to aim for.
public struct Goal: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case distance, time, runs, lifts }
    public enum Period: String, Codable, CaseIterable, Sendable { case week, month, year }
    public var id: UUID
    public var kind: Kind
    public var period: Period
    /// Meters, seconds or a count.
    public var target: Double
    public init(id: UUID = UUID(), kind: Kind, period: Period, target: Double) { self.id = id; self.kind = kind; self.period = period; self.target = target }
}

public struct Shoe: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Meters on them before the app.
    public var before: Double
    public var lasts: Double
    public var retired: Bool
    public init(id: UUID = UUID(), name: String, before: Double = 0, lasts: Double = 700_000, retired: Bool = false) { self.id = id; self.name = name; self.before = before; self.lasts = lasts; self.retired = retired }
}

/// A gym session you do again and again.
public struct Routine: Codable, Hashable, Identifiable, Sendable {
    public struct Item: Codable, Hashable, Identifiable, Sendable {
        public var id: UUID
        public var exercise: Exercise.ID
        public var sets: Int
        public var low, high: Int
        /// Seconds between sets.
        public var rest: TimeInterval
        /// Items with the same number are done in turn.
        public var group: Int?
        /// How many reps to keep back. Nil leaves it to you.
        public var left: Int?
        /// Shown whenever it's done as part of this routine.
        public var note: String?
        /// Lighter sets right after the last one.
        public var drops: Int?
        public init(id: UUID = UUID(), _ exercise: Exercise.ID, sets: Int = 3, reps: ClosedRange<Int> = 8...12, rest: TimeInterval = 120) { self.id = id; self.exercise = exercise; self.sets = sets; low = reps.lowerBound; high = reps.upperBound; self.rest = rest }
        public var reps: ClosedRange<Int> { low...max(low, high) }
    }
    public var id: UUID
    public var name: String
    public var items: [Item]
    public var folder: String?
    public init(id: UUID = UUID(), name: String, items: [Item], folder: String? = nil) { self.id = id; self.name = name; self.items = items; self.folder = folder }
}
