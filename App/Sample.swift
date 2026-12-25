import ChalkCore
import Foundation

/// A made-up log to look around in: ten months of somebody running along the water in Vancouver and lifting twice a week.
/// The streets are real, the runner isn't. It comes out the same every time, counted back from today.
enum Sample {
    private struct Way: Decodable { var name: String; var path: [[Double]] }

    static func fill(_ library: Library) async {
        guard let url = Bundle.main.url(forResource: "SampleRoutes", withExtension: "json"), let data = try? Data(contentsOf: url), let ways = try? JSONDecoder().decode([Way].self, from: data) else { return }
        let paths = Dictionary(uniqueKeysWithValues: ways.map { ($0.name, $0.path.map { Place($0[0], $0[1]) }) })
        let daily = Shoe(name: "Blue trainers", before: 120_000, lasts: 700_000), fast = Shoe(name: "Race shoes", lasts: 400_000)
        await Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: Void.self) { group in
                for r in runs(daily.id, fast.id) { group.addTask { make(r, paths, library) } }
                group.addTask { for s in sessions() { try? library.save(s) } }
            }
        }.value
        var you = You()
        you.body = Body(resting: 51, highest: 191, curve: .men, kilograms: 72)
        (you.measured, you.birthYear) = (true, 1996)
        (you.habits, you.planned) = (Habits(runs: 4, lifts: 2, longDay: 1), true)
        you.planStart = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now)
        (you.shoes, you.goals) = ([daily, fast], [Goal(kind: .distance, period: .week, target: 32000), Goal(kind: .lifts, period: .month, target: 8)])
        // Weighed most mornings, measured now and then.
        var dice = Dice(4242)
        for back in stride(from: 150, to: 0, by: -1) where dice.unit() < 0.6 {
            guard let day = Calendar.current.date(byAdding: .day, value: -back, to: .now) else { continue }
            you.measures.append(Measure(.weight, ((71.6 + 1.9 * Double(150 - back) / 150 + dice.bell() * 0.45) * 10).rounded() / 10, on: day))
            if back % 30 < 2 { you.measures += [Measure(.arms, 33.5 + Double(150 - back) / 150 * 1.4, on: day), Measure(.waist, 81 - Double(150 - back) / 150 * 0.8, on: day)] }
        }
        // A stretch along the water and the hill in the park, to race against.
        you.stretches = await Task.detached(priority: .userInitiated) {
            let all = library.runs().filter { !$0.isIndoor }.sorted { $0.start > $1.start }
            func cut(_ name: String, _ run: Run?, _ part: (Track) -> ClosedRange<Double>?) -> Stretch? {
                guard let track = run.map({ library.track($0) }), let r = part(track) else { return nil }
                return Stretch(name: name, track: track, from: r.lowerBound, to: r.upperBound)
            }
            return [cut("Beach Path", all.first { $0.start.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "en_US"))) == "Monday" }) { $0.distance > 2500 ? 1000...2200 : nil }, cut("Up to the Point", all.first { $0.name == "Tempo" }) { $0.steepest }].compactMap { $0 }
        }.value
        try? library.keep(you, "you")
    }

    // MARK: Running

    private enum Kind { case easy, long, tempo, intervals, race }
    private struct Plan: Sendable { var seed: UInt64; var start: Date; var kind: Kind; var ways: [String]; var easy: Double; var name: String; var note = ""; var effort: Double?; var shoe: UUID; var hasHeart = true }

    private static let days = 300

    private static func runs(_ daily: UUID, _ fast: UUID) -> [Plan] {
        let today = Calendar.current.startOfDay(for: .now)
        var out: [Plan] = []
        for back in 1..<days {
            guard let day = Calendar.current.date(byAdding: .day, value: -back, to: today) else { continue }
            var dice = Dice(UInt64(back) &* 7919 &+ 17)
            let gone = Double(days - back) / Double(days), week = back / 7
            // Ill for a week in spring, away for one in summer.
            if week == 31 || week == 18 || dice.unit() < 0.05 { continue }
            // Easy pace comes down from 6:10 to 5:28, most of it early.
            let easy = 0.370 - 0.042 * (1 - pow(1 - gone, 1.6)) + dice.bell() * 0.004
            func at(_ hour: Int, _ minute: Int) -> Date { Calendar.current.date(bySettingHour: hour, minute: minute, second: Int(dice.unit() * 50), of: day) ?? day }
            func add(_ kind: Kind, _ ways: [String], _ start: Date, _ name: String? = nil, note: String = "", effort: Double, shoe: UUID? = nil) {
                out.append(Plan(seed: UInt64(back) &* 104729, start: start, kind: kind, ways: ways, easy: easy, name: name ?? Run.usualName(at: start), note: note, effort: dice.unit() < 0.75 ? effort : nil, shoe: shoe ?? daily, hasHeart: dice.unit() > 0.06))
            }
            let rest = week % 4 == 3
            switch Calendar.current.component(.weekday, from: day) {
            case 1:
                if week == 9 { add(.race, ["Seawall"], at(9, 0), "Seawall 10K", note: "Went out steady and had something left for the last two.", effort: 10, shoe: fast) } else if week > 34 || rest { add(.long, ["Kitsilano"], at(8, 40), effort: 5) } else if week > 20 { add(.long, ["Seawall"], at(8, 30), effort: 6) } else { add(.long, week % 2 == 0 ? ["English Bay", "Seawall"] : ["Seawall", "False Creek"], at(8, 20), "Long Run", effort: 7) }
            case 2 where week < 38: add(.easy, ["English Bay"], at(18, 10 + Int(dice.unit() * 40)), effort: 3)
            case 4: if week % 2 == 0 { add(.tempo, ["Prospect Point"], at(7, 5 + Int(dice.unit() * 20)), "Tempo", effort: 7) } else { add(.intervals, ["False Creek"], at(7, 10 + Int(dice.unit() * 20)), "6 × 800 m", effort: 8) }
            case 6 where !rest || week < 6: add(.easy, [dice.unit() < 0.6 ? "English Bay" : "False Creek"], at(17, 30 + Int(dice.unit() * 25)), effort: 4)
            default: break
            }
        }
        return out
    }

    private static func make(_ p: Plan, _ paths: [String: [Place]], _ library: Library) {
        var dice = Dice(p.seed)
        let path = p.ways.flatMap { paths[$0] ?? [] }
        guard path.count > 2 else { return }
        var marks = [0.0]
        for (a, b) in zip(path, path.dropFirst()) { marks.append(marks[marks.count - 1] + a.meters(to: b)) }
        let far = marks[marks.count - 1], start = p.start.timeIntervalSince1970
        var fixes: [Fix] = [], beats: [Beat] = [], t = 0.0, d = 0.0, i = 0, rate = 78.0, sway = 0.0, drift = (0.0, 0.0), day = dice.bell() * 3
        if p.kind == .race { day = 2 }
        let step = 3.0
        while d < far {
            while i < path.count - 2, marks[i + 1] <= d { i += 1 }
            let part = marks[i + 1] > marks[i] ? (d - marks[i]) / (marks[i + 1] - marks[i]) : 0
            let lat = path[i].latitude + (path[i + 1].latitude - path[i].latitude) * part, lon = path[i].longitude + (path[i + 1].longitude - path[i].longitude) * part
            let up = height(lat, lon), ahead = min(path.count - 1, i + 1), slope = marks[ahead] - d > 4 ? (height(path[ahead].latitude, path[ahead].longitude) - up) / max(30, marks[ahead] - d) : 0
            var pace = p.easy
            switch p.kind {
            case .easy: pace *= 1
            case .long: pace *= 1.015 + 0.03 * max(0, d / far - 0.75)
            case .tempo: pace *= (d / far > 0.22 && d / far < 0.8) ? 0.835 : 1.02
            case .intervals:
                let lap = (d - 1500).truncatingRemainder(dividingBy: 1150)
                pace *= d > 1500 && d < 1500 + 1150 * 4 + 800 && lap >= 0 ? (lap < 800 ? 0.765 : 1.35) : 1.03
            case .race: pace *= d / far > 0.82 ? 0.775 : 0.8
            }
            sway = sway * 0.96 + dice.bell() * 0.0035
            pace *= Hill.worth(max(-0.08, min(0.08, slope))) + sway
            // A red light now and then, and never in a race.
            if p.kind != .race, dice.unit() < 0.0016 {
                let wait = 12 + dice.unit() * 34
                for s in stride(from: 3.0, to: wait, by: 3) { fixes.append(Fix(time: start + t + s, latitude: lat, longitude: lon, altitude: up, accuracy: 5)) }
                t += wait
            }
            drift = (drift.0 * 0.93 + dice.bell() * 0.35, drift.1 * 0.93 + dice.bell() * 0.35)
            fixes.append(Fix(time: start + t, latitude: lat + drift.0 / 111_000, longitude: lon + drift.1 / 72_600, altitude: up + dice.bell() * 0.12, accuracy: 4 + dice.unit() * 3))
            // Heart rate follows the work about 40 seconds behind, and creeps up on a long run.
            let work = p.easy / pace * Hill.worth(slope), want = 51 + 140 * min(0.97, 0.66 + (work - 1) * 0.92) + day + d / 1000 * 0.55
            rate += (want - rate) * (step / 40) + dice.bell() * 0.5
            if p.hasHeart, Int(t / step) % 2 == 0 { beats.append(Beat(time: start + t, rate: min(191, rate).rounded())) }
            t += step
            d += step / pace
        }
        var run = Run(name: p.name, start: p.start, source: .sample, note: p.note, effort: p.effort, isRace: p.kind == .race, shoe: p.shoe)
        if p.hasHeart {
            // Quicker running means quicker and longer steps.
            let speed = far / t, cadence = 148 + speed * 8 + dice.bell() * 1.5
            run.form = Run.Form(cadence: cadence, power: 72 * speed * 1.04, stride: speed * 60 / cadence, contact: 330 - speed * 28, bounce: 9.4 - speed * 0.25, energy: 72 * far / 1000 * 0.98)
        }
        try? library.save(run, fixes: fixes, beats: beats)
        _ = library.digest(run)
    }

    /// Meters above the sea, near enough for a made-up run: the park's hill, the point by the bridge and a rise by the beach.
    private static func height(_ lat: Double, _ lon: Double) -> Double {
        func bump(_ a: Double, _ b: Double, _ high: Double, _ wide: Double) -> Double { let x = (lon - b) * 72_600, y = (lat - a) * 111_000; return high * exp(-(x * x + y * y) / (2 * wide * wide)) }
        return 4 + bump(49.3125, -123.1425, 48, 330) + bump(49.3030, -123.1440, 34, 420) + bump(49.2738, -123.1500, 13, 300) + bump(49.2745, -123.1130, 7, 350)
    }

    // MARK: Lifting

    private static func sessions() -> [GymSession] {
        let today = Calendar.current.startOfDay(for: .now), all = Dictionary(uniqueKeysWithValues: Exercise.known.map { ($0.id, $0) })
        let first: [String: Double] = ["squat": 60, "romanian-deadlift": 50, "split-squat": 10, "calf-raise": 40, "bench-press": 47.5, "barbell-row": 45, "overhead-press": 30, "lat-pulldown": 45, "lateral-raise": 6, "dumbbell-curl": 9, "face-pull": 20]
        // In pounds, everything is a round number of pounds.
        func round(_ kilograms: Double) -> Double { Show.kilos ? kilograms : (kilograms * Show.pounds / 5).rounded() * 5 / Show.pounds }
        var out: [GymSession] = [], last: [String: [Lift]] = [:]
        for back in stride(from: days - 1, to: 0, by: -1) {
            guard let day = Calendar.current.date(byAdding: .day, value: -back, to: today) else { continue }
            var dice = Dice(UInt64(back) &* 6151 &+ 5)
            let week = back / 7, weekday = Calendar.current.component(.weekday, from: day)
            guard weekday == 2 || weekday == 5, week != 31, week != 18, dice.unit() > 0.08, let routine = Routine.starters.first(where: { $0.name.hasPrefix(weekday == 5 ? "Legs" : "Upper") }), let start = Calendar.current.date(bySettingHour: weekday == 5 ? 18 : 12, minute: 5 + Int(dice.unit() * 30), second: 0, of: day) else { continue }
            var t = start.addingTimeInterval(240), blocks: [Block] = []
            for item in routine.items {
                guard let e = all[item.exercise] else { continue }
                var lifts: [Lift] = []
                let next = last[e.id].flatMap { Gym.next(after: $0, reps: item.reps, step: Show.step(e)) } ?? (round(first[e.id] ?? 20), item.low)
                if ["squat", "bench-press"].contains(e.id) {
                    for (share, reps) in [(0.5, 8), (0.75, 5)] { lifts.append(Lift(kind: .warmUp, kilograms: (next.0 * share / Show.step).rounded() * Show.step, reps: reps, done: t)); t += 90 }
                }
                for n in 0..<item.sets {
                    // The last sets lose a rep some days, which is what keeps the weight from rising every time.
                    let reps = max(3, next.1 - (dice.unit() < 0.07 + 0.05 * Double(n) ? 1 : 0))
                    lifts.append(Lift(kilograms: e.kind == .time || e.kind == .bodyweight ? 0 : next.0, reps: e.kind == .time ? 1 : reps, seconds: e.kind == .time ? 45 : nil, left: n == item.sets - 1 ? 1 : 2, done: t))
                    t += item.rest + 38 + dice.unit() * 20
                }
                last[e.id] = lifts.filter(\.counts)
                blocks.append(Block(exercise: e, lifts: lifts))
            }
            var session = GymSession(name: routine.name, start: start, end: t.addingTimeInterval(180), blocks: blocks, effort: dice.unit() < 0.85 ? (weekday == 5 ? 7 : 6) + (dice.unit() < 0.3 ? 1 : 0) : nil)
            let long = session.length, rate = (weekday == 5 ? 118 : 108) + dice.bell() * 4
            session.pulse = Pulse(average: rate.rounded(), highest: (rate + 38 + dice.unit() * 8).rounded(), zones: [0.52, 0.31, 0.13, 0.04, 0].map { $0 * long }, energy: (long / 60 * 5.4).rounded())
            out.append(session)
        }
        return out
    }

    /// The same numbers every time.
    private struct Dice {
        var state: UInt64
        init(_ s: UInt64) { state = s &+ 0x9E37_79B9_7F4A_7C15 }
        mutating func unit() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        mutating func bell() -> Double { sqrt(-2 * log(max(1e-9, unit()))) * cos(2 * .pi * unit()) }
    }
}
