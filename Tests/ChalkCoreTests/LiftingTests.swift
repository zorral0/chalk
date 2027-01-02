import Foundation
import Testing
@testable import ChalkCore

private let bench = Exercise.byID["bench-press"]!, squat = Exercise.byID["squat"]!, dumbbells = Exercise.byID["dumbbell-bench"]!, pullUp = Exercise.byID["pull-up"]!, plank = Exercise.byID["plank"]!, help = Exercise.byID["assisted-pull-up"]!
private func set(_ kg: Double, _ reps: Int, left: Int? = nil, _ kind: Lift.Kind = .working) -> Lift { Lift(kind: kind, kilograms: kg, reps: reps, left: left, done: .now) }
private let kilos = GymPlace(isMetric: true), pounds = GymPlace(isMetric: false)

@Suite struct ExerciseTests {
    @Test func everyOneCanBeExplained() {
        #expect(Exercise.known.count > 180)
        for e in Exercise.known {
            #expect(e.steps.count == 3 && e.mind != nil, "\(e.id)")
            #expect(!e.main.isEmpty, "\(e.id)")
            #expect(Set(e.main).isDisjoint(with: e.helpers), "\(e.id)")
        }
        // Every movement is used by something.
        #expect(Set(Move.allCases) == Set(Exercise.moves.values))
    }

    @Test func swapsTrainTheSameThing() {
        let all = bench.similar()
        #expect(all.prefix(6).allSatisfy { $0.main.contains(.chest) })
        #expect(!all.contains(bench) && !all.contains(squat))
        #expect(bench.similar(having: [.dumbbell, .none]).allSatisfy { [.dumbbell, .none].contains($0.equipment) })
        for e in Exercise.known where e.main != [.forearms] { #expect(!e.similar().isEmpty, "\(e.id)") }
    }

    @Test func oldExercisesStillOpen() throws {
        let old = #"{"id":"bench-press","name":"Bench Press","kind":"weight","main":["chest"],"helpers":["triceps"]}"#
        let e = try JSONDecoder().decode(Exercise.self, from: Data(old.utf8))
        #expect(e.gear == nil && e.equipment == .barbell && e.usesBar)
        let lift = try JSONDecoder().decode(Lift.self, from: Data(#"{"id":"\#(UUID())","kind":"failed","kilograms":100,"reps":4,"done":0}"#.utf8))
        #expect(lift.counts && lift.isSet && lift.meters == nil)
        let block = try JSONDecoder().decode(Block.self, from: Data(#"{"id":"\#(UUID())","exercise":\#(old),"lifts":[],"note":""}"#.utf8))
        #expect(block.group == nil)
        let item = try JSONDecoder().decode(Routine.self, from: Data(#"{"id":"\#(UUID())","name":"A","items":[{"id":"\#(UUID())","exercise":"squat","sets":3,"low":5,"high":8,"rest":120}]}"#.utf8))
        #expect(item.folder == nil && item.items[0].group == nil)
        let top = try JSONDecoder().decode(Gym.Top.self, from: Data(#"{"times":2,"heaviest":80,"reps":5,"seconds":0}"#.utf8))
        #expect(top.meters == 0 && top.least == nil)
    }
}

@Suite struct PlaceTests {
    @Test func stepsAreWhatTheGymHas() {
        #expect(kilos.up(100, bench) == 102.5)
        #expect(kilos.down(100, bench) == 97.5)
        #expect(kilos.down(20, bench) == nil)
        #expect(kilos.up(22, dumbbells) == 24)
        let up = pounds.up(135 / GymPlace.pounds, bench)!
        #expect(abs(up * GymPlace.pounds - 140) < 0.01)
        // Between two real weights, the next one.
        #expect(kilos.up(101, bench) == 102.5)
        #expect(kilos.down(101, bench) == 100)
    }

    @Test func dumbbellsRunOut() {
        var p = kilos
        p.heaviestDumbbell = 40
        #expect(p.up(38, dumbbells) == 40)
        #expect(p.up(40, dumbbells) == nil)
        #expect(p.near(47, dumbbells) == 40)
        #expect(p.up(40, bench) == 42.5)
    }

    @Test func barsWeighWhatTheyWeigh() {
        var p = kilos
        p.bars["barbell"] = 15
        #expect(p.load(55, bench).each == [20])
        #expect(p.near(3, bench) == 15)
        #expect(pounds.bar(.ezBar) == 20)
    }
}

@Suite struct TargetTests {
    let ask = Ask(low: 8, high: 10)
    private func said(_ l: [Lift]) -> [String] { l.map { "\(Int($0.kilograms))x\($0.reps)" } }

    @Test func eachSetGetsItsOwn() {
        #expect(said(Gym.targets(bench, ask, sets: 3, last: [set(80, 10), set(80, 9), set(80, 8)], at: kilos)) == ["80x10", "80x10", "80x9"])
        // Nothing to go by.
        #expect(said(Gym.targets(bench, ask, sets: 2, last: nil, at: kilos)) == ["0x8", "0x8"])
    }

    @Test func weightGoesUpWhenAllReachTheTop() {
        let next = Gym.targets(bench, ask, sets: 3, last: [set(80, 10), set(80, 10), set(80, 10)], at: kilos)
        #expect(next.allSatisfy { $0.kilograms == 82.5 && (8...10).contains($0.reps) })
    }

    @Test func bigJumpsWaitForMoreReps() {
        // From 10 to 12 kg is a fifth more. Eight reps there need about sixteen here.
        let press = Exercise.byID["lateral-raise"]!, light = Ask(low: 8, high: 12)
        let wait = Gym.targets(press, light, sets: 2, last: [set(6, 12), set(6, 12)], at: kilos)
        #expect(wait.allSatisfy { $0.kilograms == 6 && $0.reps == 13 })
        let go = Gym.targets(press, light, sets: 2, last: [set(6, 21), set(6, 21)], at: kilos)
        #expect(go.allSatisfy { $0.kilograms == 8 && $0.reps >= 8 })
    }

    @Test func tooHeavyComesDown() {
        #expect(Gym.targets(bench, ask, sets: 2, last: [set(100, 4), set(100, 3)], at: kilos).allSatisfy { $0.kilograms == 97.5 && $0.reps == 8 })
    }

    @Test func lightWeeksAreLight() {
        var easy = ask
        easy.isLight = true
        let l = Gym.targets(bench, easy, sets: 4, last: [set(100, 10), set(100, 10)], at: kilos)
        #expect(l.count == 2 && l.allSatisfy { $0.kilograms == 90 && $0.reps == 8 })
    }

    @Test func otherKinds() {
        #expect(Gym.targets(pullUp, ask, sets: 3, last: [set(0, 9), set(0, 7), set(0, 6)], at: kilos).map(\.reps) == [10, 8, 7])
        // Less help is better.
        #expect(Gym.targets(help, ask, sets: 2, last: [set(30, 10), set(30, 10)], at: kilos).allSatisfy { $0.kilograms == 25 && $0.reps == 8 })
        let held = [Lift(reps: 1, seconds: 45, done: .now), Lift(reps: 1, seconds: 45, done: .now)]
        #expect(Gym.targets(plank, ask, sets: 2, last: held, at: kilos).allSatisfy { $0.seconds == 50 })
        #expect(Gym.targets(Exercise.byID["sled-push"]!, ask, sets: 2, last: nil, at: kilos).allSatisfy { $0.meters == 20 })
    }

    @Test func setsAreMatchedByKind() {
        let today = [set(40, 8, .warmUp), set(80, 8), set(80, 8), set(60, 8, .drop)], last = [set(80, 7), set(50, 5, .warmUp), set(80, 6), set(65, 9, .drop)]
        let old = Gym.before(today, last: last)
        #expect(today.map { old[$0.id]?.reps } == [5, 7, 6, 9])
    }

    @Test func aBadSetEasesTheNext() {
        #expect(Gym.advice(after: set(80, 9), bench, ask, next: Lift(kilograms: 80, reps: 9), at: kilos) == nil)
        let easier = Gym.advice(after: set(80, 6, left: 0), bench, ask, next: Lift(kilograms: 80, reps: 9), at: kilos)
        #expect(easier?.isLighter == true && easier!.kilograms < 80 && easier!.reps >= 8)
        let harder = Gym.advice(after: set(80, 16), bench, ask, next: Lift(kilograms: 80, reps: 10), at: kilos)
        #expect(harder?.isLighter == false && harder!.kilograms == 82.5)
    }

    @Test func warmUpsClimb() {
        #expect(said(Gym.warmUps(to: 100, bench, at: kilos)) == ["40x8", "60x5", "80x3"])
        // Below the empty bar there's nothing.
        #expect(said(Gym.warmUps(to: 30, bench, at: kilos)) == ["20x8", "25x3"])
        #expect(Gym.warmUps(to: 0, bench, at: kilos).isEmpty && Gym.warmUps(to: 10, pullUp, at: kilos).isEmpty)
        #expect(Gym.drop(after: set(100, 8), bench, at: kilos).kilograms == 80)
    }

    @Test func stallsTakeAWhile() {
        let now = Date.now
        func days(_ x: [Double]) -> [(date: Date, best: Double)] { x.enumerated().map { (now.addingTimeInterval(Double($0.offset - x.count) * 7 * 86400), $0.element) } }
        #expect(Gym.stall(days([90, 95, 100, 99, 98, 99, 98]), now: now)?.sessions == 4)
        #expect(Gym.stall(days([90, 95, 97, 99, 100, 99, 98]), now: now) == nil)
        #expect(Gym.stall(days([90, 95, 100, 101, 102, 103, 104]), now: now) == nil)
    }

    @Test func dropsAreNotSets() {
        let b = Block(exercise: bench, lifts: [set(80, 8), set(64, 8, .drop), set(80, 6, .failed)])
        let first = 80.0 * 8.0
        let drop = 64.0 * 8.0
        let failed = 80.0 * 6.0
        #expect(b.sets == 2 && b.volume == first + drop + failed)
    }
}

@Suite struct ProgramTests {
    private func find(_ id: String) -> Exercise? { Exercise.byID[id] }

    @Test func everyWishMakesSomethingSensible() {
        for days in 2...6 { for aim in Wish.Aim.allCases { for level in Wish.Level.allCases { for minutes in [30, 45, 60, 90] {
            let p = Builder.make(Wish(days: days, aim: aim, level: level, minutes: minutes))
            #expect(p.days.count == (aim == .running ? min(4, days) : days))
            #expect(Set(p.days.map(\.name)).count == p.days.count)
            for d in p.days {
                #expect(d.items.count >= 3)
                #expect(d.minutes <= max(minutes + 5, 45), "\(days) \(aim) \(level) \(minutes): \(d.minutes)")
                #expect(Set(d.items.map(\.exercise)).count == d.items.count)
                #expect(d.items.allSatisfy { find($0.exercise) != nil && $0.low <= $0.high })
                // Those done in turn come in twos, side by side.
                for g in Set(d.items.compactMap(\.group)) { #expect(d.items.count { $0.group == g } == 2) }
            }
        } } } }
    }

    @Test func enoughForEachMuscle() {
        let sets = Builder.make(Wish(days: 4, aim: .muscle, level: .some, minutes: 75)).sets(find)
        for m in [Muscle.chest, .lats, .upperBack, .shoulders, .quads, .hamstrings, .glutes] { #expect((sets[m] ?? 0) >= 8, "\(m) \(sets[m] ?? 0)") }
        let more = Builder.make(Wish(days: 4, aim: .muscle, level: .some, minutes: 75, focus: [.chest])).sets(find)
        #expect(more[.chest]! > sets[.chest]!)
    }

    @Test func usesWhatThereIs() {
        let home = Builder.make(Wish(days: 3), having: [.dumbbell, .none])
        #expect(home.days.flatMap(\.items).allSatisfy { [.dumbbell, .none].contains(find($0.exercise)!.equipment) })
        #expect(home.days.allSatisfy { $0.items.count >= 4 })
        let sore = Builder.make(Wish(days: 4, spare: [.shoulders]))
        #expect(sore.days.flatMap(\.items).allSatisfy { !find($0.exercise)!.main.contains(.shoulders) })
        #expect(Builder.make(Wish(days: 3), having: [.none]).days.allSatisfy { $0.items.count >= 3 })
    }

    @Test func weeksGetHarderAndThenEasy() {
        let p = Program(name: "x", days: [Routine(name: "A", items: [.init("squat", sets: 3, reps: 5...8, rest: 120)])], weeks: 6, endsLight: true)
        #expect((0..<6).map { p.left($0) } == [3, 3, 2, 2, 1, 4])
        #expect((0..<6).map { p.shaped(p.days[0], week: $0).items[0].sets } == [3, 3, 3, 4, 4, 3])
        #expect(p.isLight(5) && !p.isLight(4))
        #expect(Program(name: "y", days: p.days).left(3) == nil)
    }

    @Test func itKnowsWhatsNext() {
        let a = Routine(name: "A", items: []), b = Routine(name: "B", items: []), start = Date(timeIntervalSince1970: 1_000_000)
        var p = Program(name: "x", days: [a, b], weeks: 2, start: start)
        func done(_ r: [Routine]) -> [GymSession] { r.enumerated().map { n, r in var s = GymSession(name: r.name, start: start + Double(n + 1) * 86400); s.routine = r.id; return s } }
        #expect(p.spot([]).next?.name == "A")
        #expect(p.spot(done([a])).next?.name == "B")
        // Out of order is fine.
        #expect(p.spot(done([b])).next?.name == "A")
        let two = p.spot(done([a, b]))
        #expect(two.week == 1 && two.next?.name == "A" && !two.isOver)
        #expect(p.spot(done([a, b, a, b])).isOver)
        // Anything else you do doesn't count.
        #expect(p.spot(done([Routine(name: "C", items: [])])).done.isEmpty)
        p.skipped = 1
        #expect(p.spot([]).next?.name == "B")
        #expect(p.spot(done([b])).week == 1)
    }
}

@Suite struct ReportTests {
    @Test func aMonthBesideTheLast() throws {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        func at(_ m: Int, _ d: Int) -> Date { c.date(from: DateComponents(year: 2026, month: m, day: d, hour: 18))! }
        func s(_ m: Int, _ d: Int, _ kg: Double) -> GymSession { GymSession(name: "x", start: at(m, d), end: at(m, d) + 3600, blocks: [Block(exercise: bench, lifts: [set(kg, 5), set(kg, 5)])]) }
        let all = [s(10, 5, 80), s(11, 3, 85), s(11, 10, 82.5), s(11, 30, 90), s(12, 1, 100)]
        let r = try #require(GymReport(all, containing: at(11, 15), .month, c))
        #expect(r.now.sessions == 3 && r.before.sessions == 1 && r.now.sets == 6 && r.now.reps == 30 && r.days.count == 3)
        #expect(r.records.count == 1 && r.records[0].date == at(11, 30))
        #expect(r.top.first?.exercise.id == "bench-press" && r.top[0].gain! > 0)
        #expect(r.muscles[.chest] == 6 && r.musclesBefore[.chest] == 2)
        #expect(Gym.weekly(all, weeks: 4, now: at(12, 2), c).count == 4)
        // The week of the 16th had nothing.
        #expect(Gym.streak(all, now: at(12, 2), c) == 1)
        #expect(Gym.streak(all, now: at(11, 12), c) == 2)
    }
}

@Suite struct SheetTests {
    let hevy = """
    "title","start_time","end_time","description","exercise_title","superset_id","exercise_notes","set_index","set_type","weight_kg","reps","distance_km","duration_seconds","rpe"
    "Push Day","28 Mar 2024, 17:29","28 Mar 2024, 18:41","Good one","Bench Press (Barbell)",,"Feet, planted",0,"warmup",40,10,,,
    "Push Day","28 Mar 2024, 17:29","28 Mar 2024, 18:41","Good one","Bench Press (Barbell)",,"Feet, planted",1,"normal",80,8,,,8
    "Push Day","28 Mar 2024, 17:29","28 Mar 2024, 18:41","Good one","Bench Press (Barbell)",,"Feet, planted",2,"failure",80,6,,,
    "Push Day","28 Mar 2024, 17:29","28 Mar 2024, 18:41","Good one","Lateral Raise (Dumbbell)",0,"",0,"normal",10,15,,,
    "Push Day","28 Mar 2024, 17:29","28 Mar 2024, 18:41","Good one","Plank",0,"",0,"normal",,,,60,
    "Legs","30 Mar 2024, 9:05","30 Mar 2024, 10:00","","Zottman Curl (Dumbbell)",,"",0,"dropset",12,10,,,
    """
    let strong = """
    Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE
    2023-01-05 18:00:00,"Evening",1h 5m,"Squat (Barbell)",1,225,5,0,0,"","",
    2023-01-05 18:00:00,"Evening",1h 5m,"Squat (Barbell)",Rest Timer,,,,120,"","",
    2023-01-05 18:00:00,"Evening",1h 5m,"Squat (Barbell)",W,135,5,0,0,"","",
    """
    private func sessions(_ s: String, metric: Bool = false) throws -> [GymSession] { try Import.items(in: Data(s.utf8), metric: metric).compactMap { if case .gym(let g) = $0 { g.session } else { nil } } }

    @Test func hevys() throws {
        let all = try sessions(hevy), push = all[0]
        #expect(all.count == 2 && push.name == "Push Day" && push.length == 72 * 60 && push.note == "Good one")
        #expect(push.blocks.map(\.exercise.id) == ["bench-press", "lateral-raise", "plank"])
        #expect(push.blocks[0].lifts.map(\.kind) == [.warmUp, .working, .failed] && push.blocks[0].lifts[1].left == 2 && push.blocks[0].note == "Feet, planted")
        #expect(push.blocks[1].group == push.blocks[2].group && push.blocks[1].group != nil && push.blocks[2].lifts[0].seconds == 60)
        // One it doesn't know keeps its name.
        #expect(all[1].blocks[0].exercise.name == "Zottman Curl (Dumbbell)" && all[1].blocks[0].exercise.kind == .eachHand && all[1].blocks[0].exercise.main == [.biceps])
        // Twice lands in the same place.
        #expect(try sessions(hevy).map(\.id) == all.map(\.id))
    }

    @Test func strongs() throws {
        let one = try sessions(strong)[0]
        #expect(one.length == 65 * 60 && one.blocks.count == 1 && one.blocks[0].lifts.count == 2)
        #expect(abs(one.blocks[0].lifts[0].kilograms - 102.06) < 0.01 && one.blocks[0].lifts[1].kind == .warmUp)
        #expect(try sessions(strong, metric: true)[0].blocks[0].lifts[0].kilograms == 225)
    }

    private func told(_ s: GymSession) -> [String] { s.blocks.flatMap { b in b.lifts.map { "\(b.exercise.id) \($0.kind) \($0.kilograms) \($0.reps) \($0.seconds ?? 0) \($0.left ?? -1)" } } }

    @Test func outAndBack() throws {
        let first = try sessions(hevy), again = try sessions(LiftSheet.write(first))
        #expect(again.count == first.count)
        for (a, b) in zip(first, again) {
            #expect(a.name == b.name && a.start == b.start && a.end == b.end && a.note == b.note)
            #expect(told(a) == told(b))
        }
        #expect(LiftSheet.write([GymSession(name: "=1+1", start: .now, blocks: [Block(exercise: bench, lifts: [set(1, 1)])])]).contains("'=1+1"))
        #expect(throws: (any Error).self) { try Import.items(in: Data("a,b,c\n1,2,3\n".utf8)) }
        #expect(LiftSheet.length("1:05:00") == 3900 && LiftSheet.length("45m") == 2700 && LiftSheet.length("90") == 90)
    }
}

@Suite struct FloorTests {
    private func block(_ e: Exercise, _ n: Int, done: Int = 0, group: Int? = nil) -> Block { Block(exercise: e, lifts: (0..<n).map { Lift(kilograms: 50, reps: 8, done: $0 < done ? .now : nil) }, group: group) }

    @Test func goesRoundAPairBeforeResting() {
        var s = GymSession(name: "A", start: .now, blocks: [block(bench, 2, done: 1, group: 1), block(pullUp, 2, group: 1), block(squat, 1)])
        #expect(s.turn(after: 0) == .init(block: 1, lift: 0, rests: false))
        s.blocks[1].lifts[0].done = .now
        #expect(s.turn(after: 1) == .init(block: 0, lift: 1, rests: true))
        s.blocks[0].lifts[1].done = .now
        #expect(s.turn(after: 0) == .init(block: 1, lift: 1, rests: false))
        s.blocks[1].lifts[1].done = .now
        #expect(s.turn(after: 1) == .init(block: 2, lift: 0, rests: true))
        s.blocks[2].lifts[0].done = .now
        #expect(s.turn(after: 2) == nil)
        // The partner is finished: only its own sets are left, with a rest before each.
        let t = GymSession(name: "B", start: .now, blocks: [block(bench, 3, done: 2, group: 1), block(pullUp, 2, done: 2, group: 1)])
        #expect(t.turn(after: 0) == .init(block: 0, lift: 2, rests: true))
    }

    @Test func dropsFollowAtOnce() {
        var b = block(bench, 2, done: 2)
        b.lifts.append(Lift(kind: .drop, kilograms: 40, reps: 8))
        #expect(GymSession(name: "A", start: .now, blocks: [b]).turn(after: 0) == .init(block: 0, lift: 2, rests: false))
        // A warm-up left out isn't brought up again while there's something after it.
        var w = block(bench, 3); w.lifts[0].kind = .warmUp; w.lifts[1].done = .now
        let s = GymSession(name: "A", start: .now, blocks: [w])
        #expect(s.open(in: 0) == 2)
        #expect(s.firstOpen() == .init(block: 0, lift: 2))
    }

    @Test func pairsAndUnpairs() {
        var s = GymSession(name: "A", start: .now, blocks: [block(bench, 1), block(squat, 1), block(pullUp, 1), block(plank, 1)])
        let ids = s.blocks.map(\.id)
        s.pair(ids[0], with: ids[2])
        #expect(s.blocks.map(\.id) == [ids[0], ids[2], ids[1], ids[3]] && s.blocks[0].group == s.blocks[1].group && s.blocks[2].group == nil)
        s.pair(ids[3], with: ids[0])
        #expect(s.blocks.count { $0.group != nil } == 3 && s.partners(of: 0) == [0, 1, 2] && s.groups.count == 1)
        s.unpair(ids[0])
        #expect(s.blocks.map(\.id) == [ids[2], ids[3], ids[0], ids[1]] && s.partners(of: 0) == [0, 1])
        s.unpair(ids[2])
        #expect(s.blocks.allSatisfy { $0.group == nil })
    }

    @Test func offersToKeepWhatChanged() {
        var r = Routine(name: "A", items: [.init("bench-press", sets: 3), .init("squat", sets: 2)])
        r.items[0].drops = 1
        let laid = Gym.laid(r, at: kilos, find: { Exercise.byID[$0] }, last: { _ in nil })
        #expect(laid.map { $0.block.lifts.count } == [4, 2] && laid[0].block.lifts.last?.kind == .drop)
        var s = GymSession(name: "A", start: .now, blocks: laid.map(\.block)), asks = Dictionary(uniqueKeysWithValues: laid.map { ($0.block.id, $0.ask) })
        #expect(r.asDone(s, asks) == nil)
        s.blocks[1].lifts.append(set(60, 5))
        // A warm-up isn't a change to the routine.
        s.blocks[1].lifts.insert(set(40, 5, .warmUp), at: 0)
        #expect(r.asDone(s, asks)?.items.map(\.sets) == [3, 3])
        #expect(r.asDone(s, asks, counts: false) == nil)
        s.blocks.append(block(plank, 2))
        s.blocks.removeFirst()
        asks[s.blocks[0].id]?.rest = 200
        let new = r.asDone(s, asks)
        #expect(new?.items.map(\.exercise) == ["squat", "plank"] && new?.items[0].rest == 200 && new?.items[0].id == r.items[1].id)
        #expect(new.map { r.changes(to: $0) { $0 } } == ["plank is new", "bench-press is gone", "3 sets of squat, not 2", "Rest for squat"])
        #expect(Gym.laid(r, isLight: true, at: kilos, find: { Exercise.byID[$0] }, last: { _ in [set(100, 8), set(100, 8), set(100, 8)] })[0].block.lifts.map(\.kilograms) == [90, 90])
    }
}

@Suite struct ReadyTests {
    @Test func readyMadeOnesHoldUp() {
        let all = Builder.ready()
        #expect(all.count == 8 && Set(all.map(\.program.name)).count == 8)
        for r in all {
            #expect(r.program.days.allSatisfy { $0.items.count >= 3 }, "\(r.program.name)")
            for d in r.program.days { #expect(d.minutes <= (r.program.wish?.minutes ?? 60) + 4 && Set(d.items.map(\.exercise)).count == d.items.count, "\(r.program.name) \(d.name) \(d.minutes)") }
        }
        let bare = all.last!.program.days.flatMap(\.items).compactMap { Exercise.byID[$0.exercise]?.equipment }
        #expect(bare.allSatisfy { [.none, .pullUpBar, .bars].contains($0) })
    }

    @Test func smoothsOutADinner() {
        let day = 86400.0, start = Date(timeIntervalSince1970: 0)
        let s = Measure.smooth((0..<30).map { Measure(.weight, $0 == 20 ? 83 : 80, on: start.addingTimeInterval(Double($0) * day)) })
        #expect(s.count == 30 && abs(s[20].value - 80.3) < 0.01 && s[29].value < 80.15)
        // After a month without a reading the new one counts for nearly everything.
        let gap = Measure.smooth([Measure(.weight, 80, on: start), Measure(.weight, 76, on: start.addingTimeInterval(40 * day))])
        #expect(gap[1].value < 76.1)
    }
}
