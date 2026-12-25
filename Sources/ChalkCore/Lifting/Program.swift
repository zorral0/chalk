import Foundation

/// A few weeks of routines that belong together: harder every week, then an easy one.
public struct Program: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// One for each time you go in a week, in order.
    public var days: [Routine]
    /// All of them, the easy one included. 0 goes on for as long as you like.
    public var weeks: Int
    public var endsLight: Bool
    public var start: Date
    /// What it was made from, for making the next one.
    public var wish: Wish?
    /// Days you chose to leave out, by how many were behind you then.
    public var skipped: Int

    public init(id: UUID = UUID(), name: String, days: [Routine], weeks: Int = 0, endsLight: Bool = false, start: Date = .now, wish: Wish? = nil) {
        self.id = id; self.name = name; self.days = days; self.weeks = weeks; self.endsLight = endsLight; self.start = start; self.wish = wish; skipped = 0
    }

    public struct Spot: Hashable, Sendable {
        /// From 0.
        public var week: Int
        public var done: Set<UUID>
        public var next: Routine?
        public var isLight, isOver: Bool
    }

    /// Where you are. It goes by what you've done and not by the calendar, so a week away costs nothing.
    public func spot(_ sessions: [GymSession]) -> Spot {
        let ids = Set(days.map(\.id))
        var week = 0, done: Set<UUID> = [], left = skipped
        func turn() { if done.count >= ids.count, !ids.isEmpty { week += 1; done = [] } }
        for s in sessions.filter({ $0.start >= start }).sorted(by: { $0.start < $1.start }) {
            guard let r = s.routine, ids.contains(r) else { continue }
            // Days skipped before this one count as done.
            while left > 0, let next = days.first(where: { !done.contains($0.id) }), next.id != r { done.insert(next.id); left -= 1; turn() }
            done.insert(r)
            turn()
        }
        while left > 0, let next = days.first(where: { !done.contains($0.id) }) { done.insert(next.id); left -= 1; turn() }
        let over = weeks > 0 && week >= weeks
        return Spot(week: week, done: done, next: over ? nil : days.first { !done.contains($0.id) }, isLight: isLight(week), isOver: over)
    }

    public func isLight(_ week: Int) -> Bool { endsLight && weeks > 1 && week == weeks - 1 }

    /// How many reps to keep back: three at first, one in the last hard week. Nil when it has no end, and you decide.
    public func left(_ week: Int) -> Int? {
        guard weeks > 1 else { return nil }
        if isLight(week) { return 4 }
        let hard = weeks - (endsLight ? 1 : 0)
        guard hard > 1 else { return 2 }
        return max(1, 3 - Int((Double(min(week, hard - 1)) * 2 / Double(hard - 1) + 0.49).rounded(.down)))
    }

    /// The routine as it's done that week. From the middle on, the first two exercises get a set more.
    public func shaped(_ day: Routine, week: Int) -> Routine {
        var r = day
        let keep = left(week), hard = weeks - (endsLight ? 1 : 0)
        for i in r.items.indices {
            r.items[i].left = keep ?? r.items[i].left
            if weeks > 2, !isLight(week), week * 2 >= hard, i < 2, r.items[i].sets < 6 { r.items[i].sets += 1 }
        }
        return r
    }

    /// Sets for each muscle in an ordinary week.
    public func sets(_ find: (Exercise.ID) -> Exercise?) -> [Muscle: Double] { Gym.planned(days, find) }
}

extension Gym {
    /// What routines add up to, before any of it is done.
    public static func planned(_ routines: [Routine], _ find: (Exercise.ID) -> Exercise?) -> [Muscle: Double] {
        var out: [Muscle: Double] = [:]
        for item in routines.flatMap(\.items) {
            guard let e = find(item.exercise) else { continue }
            for m in Set(e.main) { out[m, default: 0] += Double(item.sets) }
            for m in Set(e.helpers).subtracting(e.main) { out[m, default: 0] += Double(item.sets) / 2 }
        }
        return out
    }
}

extension Routine {
    /// About how long it takes: 40 seconds a set, the rests, and two minutes to get to the next thing. Exercises done in turn share their rests.
    public var minutes: Int {
        var total = 0.0
        for i in items {
            let shares = i.group.map { g in items.count { $0.group == g } } ?? 1
            total += Double(i.sets) * (40 + i.rest / Double(shares)) + 100 / Double(shares)
        }
        return Int((total / 60).rounded())
    }
}

/// What you want out of a program.
public struct Wish: Codable, Hashable, Sendable {
    public enum Aim: String, Codable, CaseIterable, Sendable { case muscle, strength, running }
    public enum Level: String, Codable, CaseIterable, Sendable { case new, some, years }
    /// 2 to 6 times a week.
    public var days: Int
    public var aim: Aim
    public var level: Level
    public var minutes: Int
    /// These get more.
    public var focus: Set<Muscle>
    /// These get nothing heavy, because they hurt.
    public var spare: Set<Muscle>
    public init(days: Int = 3, aim: Aim = .muscle, level: Level = .some, minutes: Int = 60, focus: Set<Muscle> = [], spare: Set<Muscle> = []) { self.days = days; self.aim = aim; self.level = level; self.minutes = minutes; self.focus = focus; self.spare = spare }
}

/// Puts a program together from what you want, by rules and nothing else.
///
/// Every muscle twice a week or more (Schoenfeld, 2016), about ten hard sets or more a week for growing (Schoenfeld, 2017), big lifts first,
/// heavy sets of few reps for strength, and for runners heavy leg work that doesn't leave them sore (Blagrove, 2018).
public enum Builder {
    enum Slot: String, CaseIterable { case squat, legs, single, hinge, pull, glute, quad, ham, calf, hip, press, incline, fly, overhead, side, rear, down, row, biceps, triceps, core, brace }

    static func choices(_ s: Slot, _ level: Wish.Level) -> [String] {
        switch s {
        case .squat: level == .new ? ["goblet-squat", "leg-press", "hack-squat", "smith-squat", "squat", "bodyweight-squat"] : ["squat", "hack-squat", "front-squat", "leg-press", "smith-squat", "goblet-squat", "bodyweight-squat"]
        case .legs: ["leg-press", "hack-squat", "split-squat", "goblet-squat", "step-up", "bodyweight-lunge"]
        case .single: ["split-squat", "reverse-lunge", "step-up", "lunge", "bodyweight-lunge", "pistol-squat"]
        case .hinge: ["romanian-deadlift", "dumbbell-rdl", "good-morning", "single-leg-rdl", "pull-through", "kettlebell-swing", "back-extension", "single-leg-bridge"]
        case .pull: level == .new ? ["trap-bar-deadlift", "dumbbell-rdl", "romanian-deadlift", "deadlift", "glute-bridge"] : ["deadlift", "trap-bar-deadlift", "sumo-deadlift", "romanian-deadlift", "dumbbell-rdl", "single-leg-bridge"]
        case .glute: ["hip-thrust", "machine-hip-thrust", "cable-kickback", "single-leg-bridge", "glute-bridge"]
        case .quad: ["leg-extension", "step-up", "sissy-squat", "wall-sit"]
        case .ham: ["seated-leg-curl", "leg-curl", "nordic-curl", "ball-leg-curl", "single-leg-bridge"]
        case .calf: ["calf-raise", "seated-calf-raise", "dumbbell-calf-raise", "single-leg-calf-raise"]
        case .hip: ["hip-abduction", "copenhagen-plank", "band-walk", "side-plank"]
        case .press: level == .new ? ["dumbbell-bench", "chest-press", "bench-press", "smith-bench", "push-up"] : ["bench-press", "dumbbell-bench", "chest-press", "smith-bench", "push-up"]
        case .incline: ["incline-dumbbell", "incline-bench", "incline-machine-press", "smith-incline", "decline-push-up"]
        case .fly: ["cable-fly", "pec-deck", "dumbbell-fly", "diamond-push-up"]
        case .overhead: level == .new ? ["dumbbell-shoulder", "shoulder-press-machine", "overhead-press", "pike-push-up"] : ["overhead-press", "dumbbell-shoulder", "seated-barbell-press", "shoulder-press-machine", "pike-push-up"]
        case .side: ["lateral-raise", "cable-lateral-raise", "machine-lateral-raise"]
        case .rear: ["face-pull", "reverse-pec-deck", "rear-delt-fly", "band-pull-apart"]
        case .down: level == .years ? ["pull-up", "lat-pulldown", "chin-up", "close-pulldown", "inverted-row"] : ["lat-pulldown", "assisted-pull-up", "close-pulldown", "pull-up", "inverted-row"]
        case .row: level == .new ? ["cable-row", "chest-supported-row", "machine-row", "dumbbell-row", "inverted-row"] : ["barbell-row", "cable-row", "chest-supported-row", "dumbbell-row", "machine-row", "inverted-row"]
        case .biceps: ["dumbbell-curl", "ez-curl", "incline-curl", "cable-curl", "hammer-curl", "barbell-curl", "chin-up"]
        case .triceps: ["triceps-pushdown", "overhead-extension", "skull-crusher", "rope-pushdown", "triceps-kickback", "bench-dip", "diamond-push-up"]
        case .core: ["cable-crunch", "hanging-knee-raise", "ab-wheel", "lying-leg-raise", "crunch"]
        case .brace: ["pallof-press", "dead-bug", "plank", "side-plank"]
        }
    }
    /// What it's for, to add more of it.
    static func muscle(_ s: Slot) -> Muscle {
        switch s {
        case .squat, .legs, .single, .quad: .quads
        case .hinge, .ham: .hamstrings
        case .pull, .glute: .glutes
        case .calf: .calves
        case .hip: .hips
        case .press, .incline, .fly: .chest
        case .overhead, .side, .rear: .shoulders
        case .down: .lats
        case .row: .upperBack
        case .biceps: .biceps
        case .triceps: .triceps
        case .core, .brace: .abs
        }
    }
    static func size(_ s: Slot) -> Int { [.squat, .pull, .press, .overhead, .hinge].contains(s) ? 3 : [.legs, .single, .glute, .incline, .down, .row].contains(s) ? 2 : 1 }

    static func split(_ w: Wish) -> [(name: String, slots: [Slot])] {
        let upperA: [Slot] = [.press, .row, .overhead, .down, .side, .triceps, .biceps, .rear], upperB: [Slot] = [.down, .incline, .row, .overhead, .fly, .rear, .biceps, .triceps]
        let lowerA: [Slot] = [.squat, .hinge, .legs, .ham, .calf, .core], lowerB: [Slot] = [.pull, .single, .quad, .ham, .calf, .brace, .glute]
        if w.aim == .running {
            let a: [Slot] = [.squat, .single, .calf, .row, .press, .brace, .hip], b: [Slot] = [.pull, .single, .calf, .down, .overhead, .core, .ham], u: [Slot] = [.press, .down, .overhead, .row, .core, .rear]
            return switch w.days { case ...2: [("Strong A", a), ("Strong B", b)]; case 3: [("Strong A", a), ("Upper Body", u), ("Strong B", b)]; default: [("Strong A", a), ("Upper Body A", u), ("Strong B", b), ("Upper Body B", upperB)] }
        }
        let fullA: [Slot] = [.squat, .press, .row, .ham, .side, .biceps, .core, .calf], fullB: [Slot] = [.hinge, .overhead, .down, .single, .incline, .triceps, .brace, .calf], fullC: [Slot] = [.legs, .incline, .row, .glute, .down, .side, .triceps, .core]
        let push: [Slot] = [.press, .overhead, .incline, .side, .triceps, .fly], pull: [Slot] = [.down, .row, .rear, .biceps, .row, .biceps]
        return switch w.days {
        case ...2: [("Full Body A", fullA), ("Full Body B", fullB)]
        case 3: [("Full Body A", fullA), ("Full Body B", fullB), ("Full Body C", fullC)]
        case 4: [("Upper Body A", upperA), ("Lower Body A", lowerA), ("Upper Body B", upperB), ("Lower Body B", lowerB)]
        case 5: [("Upper Body", upperA), ("Lower Body", lowerA), ("Push", push), ("Pull", pull), ("Legs", lowerB)]
        default: [("Push A", push), ("Pull A", pull), ("Legs A", lowerA), ("Push B", [.overhead, .incline, .press, .side, .triceps, .fly]), ("Pull B", [.row, .down, .rear, .biceps, .down, .biceps]), ("Legs B", lowerB)]
        }
    }

    public static func make(_ w: Wish, having gear: Set<Gear> = Set(Gear.allCases), now: Date = .now) -> Program {
        var used: [String: Int] = [:]
        func pick(_ s: Slot, _ today: Set<String>) -> Exercise? {
            let fit = choices(s, w.level).compactMap { Exercise.byID[$0] }.filter { e in
                !today.contains(e.id) && (gear.contains(e.equipment) || e.equipment == .none) && w.spare.isDisjoint(with: e.main)
            }
            // Something else on another day, but the best one again rather than the last on the list.
            return fit.enumerated().min { a, b in Double(a.offset) + Double(used[a.element.id] ?? 0) * 1.5 < Double(b.offset) + Double(used[b.element.id] ?? 0) * 1.5 }?.element
        }
        let days = split(w).map { name, slots -> Routine in
            var today: Set<String> = [], items: [(Routine.Item, Slot)] = []
            // More for the muscles you asked for: an extra exercise after the big ones.
            var all = slots
            for s in [Slot.fly, .side, .biceps, .triceps, .glute, .quad, .ham, .calf, .row, .down, .core] where w.focus.contains(muscle(s)) && slots.contains(where: { muscle($0) == muscle(s) }) && !all.prefix(4).contains(s) { all.removeAll { $0 == s }; all.insert(s, at: min(3, all.count)) }
            for s in all {
                guard let e = pick(s, today) else { continue }
                today.insert(e.id); used[e.id, default: 0] += 1
                items.append((item(e, s, w), s))
            }
            // As much as fits, big ones first, though never fewer than three.
            while items.count > 3 {
                paired(&items, w)
                if Routine(name: name, items: items.map(\.0)).minutes <= w.minutes + 4 { break }
                items.removeLast()
            }
            paired(&items, w)
            // Still too long with three: fewer sets, then less rest.
            while Routine(name: name, items: items.map(\.0)).minutes > w.minutes + 4 {
                if let i = items.indices.filter({ items[$0].0.sets > 2 }).max(by: { (items[$0].0.sets, $1) < (items[$1].0.sets, $0) }) { items[i].0.sets -= 1 }
                else if let i = items.indices.filter({ items[$0].0.rest > 60 }).max(by: { items[$0].0.rest < items[$1].0.rest }) { items[i].0.rest -= 30 }
                else { break }
            }
            return Routine(name: name, items: items.map(\.0))
        }
        let weeks = w.level == .new ? 8 : w.level == .some ? 6 : 5
        return Program(name: title(w), days: days, weeks: weeks, endsLight: w.level != .new, start: now, wish: w)
    }

    /// With little time, small exercises that don't get in each other's way take turns.
    private static func paired(_ items: inout [(Routine.Item, Slot)], _ w: Wish) {
        for i in items.indices { items[i].0.group = nil }
        guard w.minutes <= 50 else { return }
        var i = 0, n = 1
        while i + 1 < items.count {
            if size(items[i].1) == 1 || (size(items[i].1) == 2 && w.minutes <= 40), size(items[i + 1].1) <= 2, muscle(items[i].1) != muscle(items[i + 1].1) {
                items[i].0.group = n; items[i + 1].0.group = n
                n += 1; i += 2
            } else { i += 1 }
        }
    }

    private static func item(_ e: Exercise, _ s: Slot, _ w: Wish) -> Routine.Item {
        let big = size(s), more = w.focus.contains(muscle(s)) ? 1 : 0
        if e.kind == .time { return .init(e.id, sets: 3, reps: 1...1, rest: 60) }
        let sets: Int, reps: ClosedRange<Int>, rest: Double
        switch w.aim {
        case .strength: (sets, reps, rest) = big == 3 ? (w.level == .new ? 3 : w.level == .some ? 4 : 5, 3...5, 210) : big == 2 ? (3, 6...8, 150) : (3, 10...12, 75)
        case .running: (sets, reps, rest) = big == 3 ? (w.level == .new ? 2 : 3, 4...6, 180) : s == .calf ? (3, 8...12, 90) : big == 2 ? (3, 6...10, 120) : (2, 10...15, 60)
        case .muscle: (sets, reps, rest) = big == 3 ? (w.level == .years ? 4 : 3, 6...10, 150) : big == 2 ? (3, 8...12, 120) : (w.level == .years ? 4 : 3, 12...15, 75)
        }
        return .init(e.id, sets: min(6, sets + more), reps: e.kind == .bodyweight && big < 3 ? 8...15 : reps, rest: rest)
    }

    private static func title(_ w: Wish) -> String {
        switch w.aim { case .muscle: "Build Muscle, \(w.days) Days"; case .strength: "Get Stronger, \(w.days) Days"; case .running: "Strong for Running" }
    }
}

extension Builder {
    /// Programs to pick from without answering anything. Made by the same rules as your own.
    public struct Ready: Hashable, Identifiable, Sendable { public var program: Program; public var words: String; public var id: UUID { program.id } }

    static let home: Set<Gear> = [.dumbbell, .bench, .none], bare: Set<Gear> = [.none, .pullUpBar, .bars]

    public static func ready(now: Date = .now) -> [Ready] {
        func one(_ name: String, _ words: String, _ w: Wish, _ gear: Set<Gear> = Set(Gear.allCases)) -> Ready {
            var p = make(w, having: gear, now: now)
            p.name = name
            return Ready(program: p, words: words)
        }
        return [
            one("Full Body", "The best place to begin. Everything three times a week, so you get plenty of practice at each lift.", Wish(days: 3, level: .new, minutes: 55)),
            one("Upper and Lower", "Four days, each half of you twice. Enough work to grow on, with days off in between.", Wish(days: 4, level: .some, minutes: 65)),
            one("Push, Pull, Legs", "Six shorter days for people who like being there. Each muscle twice a week.", Wish(days: 6, level: .some, minutes: 60)),
            one("Get Stronger", "Heavy sets of few reps on the big lifts, with long rests.", Wish(days: 3, aim: .strength, level: .some, minutes: 75)),
            one("Strong for Running", "Two days of heavy legs, calves and core that make running cost less, without the soreness.", Wish(days: 2, aim: .running, level: .some, minutes: 50)),
            one("Half an Hour", "Three quick ones. Smaller exercises take turns, so there’s hardly any standing around.", Wish(days: 3, level: .some, minutes: 30)),
            one("Dumbbells at Home", "A pair of dumbbells and a bench are all it takes.", Wish(days: 3, level: .some, minutes: 45), home),
            one("Nothing but You", "No weights at all, only a bar to hang from.", Wish(days: 3, level: .some, minutes: 40), bare),
        ]
    }
}
