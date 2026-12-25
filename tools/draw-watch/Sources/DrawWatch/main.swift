import AppKit
import ChalkCore
import SwiftUI

/// Draws one page as it looks on a watch, with the clock and title above it, or the whole of a long one.
struct Glass<Inside: View>: View {
    var name: String, title: String
    var size: CGSize
    var isLong: Bool
    @ViewBuilder var inside: Inside
    var body: some View {
        VStack(spacing: 4) {
            VStack(spacing: 0) {
                HStack { Text(title).foregroundStyle(Color.running); Spacer(); Text("10:09") }.font(.system(size: 15, weight: .semibold)).padding(.horizontal, 16).padding(.top, 6).frame(height: 36)
                if isLong { inside.padding(.bottom, 12) } else { inside.frame(maxWidth: .infinity, maxHeight: .infinity).clipped() }
            }
            .frame(width: size.width).frame(height: isLong ? nil : size.height).background(.black).clipShape(.rect(cornerRadius: isLong ? 12 : 38))
            Text(name).font(.system(size: 10)).foregroundStyle(.black)
        }
    }
}

struct Shot { var name: String; var title = ""; var isLong = false; var view: AnyView }

@MainActor func shots() -> [String: [Shot]] {
    let face = Fake.face(1684), marked = Fake.face(1684, laps: [610, 1190, 1462]), long = Fake.face(14_890, laps: [7000]), blind = Fake.face(40, beats: false)
    let ghost = Fake.face(1300, chase: Chase(name: "5 km in 25:00", distance: 5000, time: 1500)), behind = Fake.face(1300, chase: Chase(name: "10 km in 49:30", distance: 10_000, time: 2970))
    func strip(_ f: RunFace, _ v: some View, step: Step? = nil, workout: Bool = false, _ touch: Setup.Touch = .lap) -> AnyView {
        AnyView(VStack(spacing: 4) { v; LapStrip(face: f, touch: touch, next: step, isWorkout: workout, act: {}) }.padding(.horizontal, 8).padding(.bottom, 4))
    }
    func full(_ v: some View) -> AnyView { AnyView(v.padding(.horizontal, 8).padding(.bottom, 4)) }
    let workout = Recipe().workout
    var coach = Coach(workout); _ = coach.update(distance: 1900, time: 610); let work = coach
    var opened = Coach(Workout(name: "x", sets: [.init(1, [Step(.rest, .open), Step(.work, .distance(400))])])); _ = opened.update(distance: 0, time: 0)
    var pages: [String: [Shot]] = [:]
    pages["numbers"] = Screen.usual.filter { $0.kind == .numbers }.enumerated().map { i, s in Shot(name: "numbers \(i + 1)", view: strip(marked, NumbersPage(face: marked, fields: s.fields))) } + [
        Shot(name: "long", view: strip(long, NumbersPage(face: long, fields: [.distance, .pace, .time, .rate]))),
        Shot(name: "just begun", title: "Finding GPS", view: strip(blind, NumbersPage(face: blind, fields: [.distance, .pace, .time, .rate]))),
        Shot(name: "one", view: strip(face, NumbersPage(face: face, fields: [.pace]))),
        Shot(name: "two", view: strip(face, NumbersPage(face: face, fields: [.time, .rate]))),
        Shot(name: "three", view: strip(face, NumbersPage(face: face, fields: [.pace, .distance, .rate]))),
        Shot(name: "six", view: strip(long, NumbersPage(face: long, fields: [.distance, .averagePace, .time, .rate, .cadence, .averagePower]))),
        Shot(name: "ahead", view: strip(ghost, NumbersPage(face: ghost, fields: [.lead, .left, .finish, .home]))),
    ]
    pages["pages"] = [
        Shot(name: "zones", view: full(HeartPage(face: face))), Shot(name: "zones, none", view: full(HeartPage(face: blind))),
        Shot(name: "splits", view: full(BarsPage.splits(face))), Shot(name: "splits, first", view: full(BarsPage.splits(blind))),
        Shot(name: "laps", view: strip(marked, BarsPage.laps(marked))), Shot(name: "laps, first", view: strip(face, BarsPage.laps(face))),
        Shot(name: "hills", view: full(HillsPage(face: face))), Shot(name: "hills, none", view: full(HillsPage(face: blind))),
        Shot(name: "chase", view: strip(ghost, ChasePage(face: ghost))), Shot(name: "chase, behind", view: strip(behind, ChasePage(face: behind))),
        Shot(name: "stretch", view: strip(face, StretchPage(name: "Canal to the bridge", time: 143, lead: 6, best: 252, left: 380, length: 820))),
        Shot(name: "stretch, first", view: strip(face, StretchPage(name: "Hill", time: 43, lead: nil, best: nil, left: 180, length: 420))),
        Shot(name: "step", view: strip(face, StepPage(coach: work, face: { var f = face; f.time = 640; f.board = Fake.face(640).board; return f }()), step: work.next, workout: true)),
        Shot(name: "step, open", view: strip(face, StepPage(coach: opened, face: Fake.face(75)), step: opened.next, workout: true)),
        Shot(name: "controls", view: full(ControlsPage(face: face, hasSteps: false, pause: {}, lap: {}, end: {}, lock: {}))),
        Shot(name: "ready", title: "Run", view: full(ReadyPage(count: 0, note: "Finding GPS", isFound: false, aim: nil, start: {}))),
        Shot(name: "ready 3", title: "Run", view: full(ReadyPage(count: 3, note: "GPS is ready", isFound: true, aim: "Beat 24:57", start: {}))),
        Shot(name: "effort", view: full(EffortPage(tint: .running, step: 6) { _ in })), Shot(name: "correct", view: full(CorrectPage(meters: 5230, isIndoor: true) { _ in })),
        Shot(name: "dial", title: "Goal", view: full(DialPage(isTime: false))), Shot(name: "beat", title: "Beat", view: full(MarkPage(mark: .init(name: "5 km", distance: 5000, best: 1497, likely: 1480)))),
    ]
    var lap = marked.board.laps[1], before = marked.board.laps[0]; before.rate = 150; lap.rate = 164
    let stretch = Stretch(id: UUID(), name: "Canal to the bridge", distance: 820, climb: 6, path: Fake.loop)
    pages["flash"] = [
        ("lap", RunFlash.What.lap(lap, before: before)), ("split", .split(4, every: Show.unit, time: 312, before: 319)), ("step", .step(work.step!)), ("done", .workoutDone), ("goal", .goal(lead: 14)),
        ("too high", .alert(.rateHigh(174))), ("too slow", .alert(.tooSlow(0.34))), ("drink", .alert(.reminder("Drink"))), ("stretch", .stretch(stretch, best: 252)), ("stretch done", .stretchDone("Canal to the bridge", time: 246, best: 252)),
    ].map { Shot(name: $0.0, view: full(FlashPage(what: $0.1))) }
    let day = WatchNews.Day(date: .now, name: "Tempo", planned: Planned(weekday: 5, kind: .tempo, distance: 8000))
    let way = Way(id: UUID(), name: "Morning Run", distance: 5230, times: 4, path: Fake.loop, best: Chase(name: "Best", distance: 5230, time: 1580), last: Chase(name: "Last", distance: 5230, time: 1622))
    var clock = SplitClock(unit: Show.unit); for (i, _) in marked.splits.enumerated() { _ = clock.move(distance: Double(i + 1) * Show.unit + 1, moving: marked.splits[...i].reduce(0, +)) }
    var sum = RunSummary(name: "Evening Run", isIndoor: false, distance: marked.distance, board: marked.board, splits: clock, plan: RunPlan(chase: Chase(name: "5 km in 25:00", distance: 5000, time: 1500), lead: 14))
    sum.records = [.init(name: "5 km", time: 1486, before: 1497)]
    var setup = Setup(); setup.alerts.reminder = .time(900)
    let marks: [WatchNews.Mark] = [.init(name: "1 km", distance: 1000, best: 262, likely: 258), .init(name: "5 km", distance: 5000, best: 1497, likely: 1480), .init(name: "Half marathon", distance: 21097.5, best: nil, likely: 7012)]
    func inset(_ v: some View) -> AnyView { AnyView(v.padding(.horizontal, 6)) }
    pages["lists"] = [
        Shot(name: "start", title: "Chalk", isLong: true, view: inset(StartBody(today: [day], routines: Array(Routine.starters.prefix(3)), next: .init(routine: .init(name: "Lower Body A", items: []), isLight: false, words: "Week 2 of 6"), week: .init(start: .now, distance: 18_400, load: 212, runs: 3, lifts: 2, goal: 30_000, fitness: 41, form: -6), waiting: 1, signal: .good))),
        Shot(name: "goal", title: "Goal", isLong: true, view: inset(GoalBody())), Shot(name: "race", title: "Race Yourself", isLong: true, view: inset(RaceBody(marks: marks))),
        Shot(name: "routes", title: "Routes", isLong: true, view: inset(WaysBody(ways: [way, way]))), Shot(name: "route", title: "Route", isLong: true, view: inset(WayBody(way: way))),
        Shot(name: "intervals", title: "Intervals", isLong: true, view: inset(IntervalsBody(recipe: .constant(Recipe())))), Shot(name: "settings", title: "Settings", isLong: true, view: inset(SetupBody(setup: .constant(setup)))),
        Shot(name: "page", title: "Numbers", isLong: true, view: inset(PageBody(screen: .constant(Screen.usual[0])))), Shot(name: "alerts", title: "Alerts", isLong: true, view: inset(AlertsBody(alerts: .constant(setup.alerts), highest: 195))),
        Shot(name: "summary", isLong: true, view: AnyView(RunSummaryBody(summary: sum, place: "Saved on your iPhone", isSent: true).padding(.horizontal, 8))),
    ]
    func ex(_ id: String) -> Exercise { Exercise.known.first { $0.id == id }! }
    let bench = ex("bench-press"), long2 = Exercise.known.max { $0.name.count < $1.name.count }!, plank = Exercise.known.first { $0.kind == .time }!, curl = ex("dumbbell-curl")
    let set = Lift(kilograms: 82.5, reps: 8), old = Lift(kilograms: 80, reps: 8)
    let b = Fake.face(2400).board
    let best = GymFlow.Best(exercise: bench, lift: Lift(kilograms: 92.5, reps: 5), feat: .heaviest(92.5)), strong = GymFlow.Best(exercise: long2, lift: Lift(kilograms: 82.5, reps: 8), feat: .strongest(102.4))
    pages["gym"] = [
        Shot(name: "set", view: full(SetPage(exercise: bench, name: "Set 2 of 4", lift: set, last: old, goal: "6–8 reps, 2 in reserve", plates: "Each side 25 + 5 + 1.25"))), Shot(name: "long name", view: full(SetPage(exercise: long2, name: "Set 12 of 14", lift: Lift(kilograms: 182.5, reps: 12), last: Lift(kilograms: 180, reps: 12)))),
        Shot(name: "each hand", view: full(SetPage(exercise: curl, name: "Warm-up", lift: Lift(kind: .warmUp, kilograms: 8, reps: 12), last: nil))), Shot(name: "plank", view: full(SetPage(exercise: plank, name: "Set 1 of 3", lift: Lift(seconds: 45), last: Lift(seconds: 40)))),
        Shot(name: "holding", view: full(SetPage(exercise: plank, name: "Set 1 of 3", lift: Lift(seconds: 45), last: Lift(seconds: 40), holding: .now.addingTimeInterval(-23)))),
        Shot(name: "drop", view: full(SetPage(exercise: bench, name: "Drop set", lift: Lift(kind: .drop, kilograms: 65, reps: 8), goal: "6–8 reps, 2 in reserve", plates: "Each side 20 + 2.5"))),
        Shot(name: "assisted", view: full(SetPage(exercise: Exercise.known.first { $0.kind == .assisted }!, name: "Set 1 of 3", lift: Lift(kilograms: 20, reps: 8), last: Lift(kilograms: 25, reps: 8), goal: "6–10 reps"))),
        Shot(name: "distance", view: full(SetPage(exercise: Exercise.known.first { $0.kind == .distance }!, name: "Set 1 of 3", lift: Lift(kilograms: 60, meters: 20), last: Lift(kilograms: 50, meters: 20)))),
        Shot(name: "asks", view: full(RestPage(left: 171, whole: 180, exercise: bench.name, name: "Set 3 of 4", next: "82.5 kg × 8", plates: "Each side 25 + 5 + 1.25", rate: 124, asks: true))),
        Shot(name: "hint", view: full(RestPage(left: 165, whole: 180, exercise: long2.name, name: "Set 3 of 4", next: "82.5 kg × 8", rate: 124, hint: "Lighter: 77.5 kg × 8"))),
        Shot(name: "rest", view: full(RestPage(left: 96, whole: 180, exercise: bench.name, name: "Set 3 of 4", next: "82.5 kg × 8", plates: "Each side 25 + 5 + 1.25", rate: 124))), Shot(name: "rest, no bar", view: full(RestPage(left: 12, whole: 60, exercise: curl.name, name: "Set 3 of 4", next: "8 kg × 12", rate: nil))),
        Shot(name: "rest time", title: "Rest", view: full(RestTimePage(seconds: 150))),
        Shot(name: "numbers", view: full(GymNumbersPage(face: GymFace(time: 2412, sets: 7, planned: 16, volume: 4320, rate: 128, highest: 195, board: b)))), Shot(name: "numbers, first", view: full(GymNumbersPage(face: GymFace(time: 12, planned: 16)))),
        Shot(name: "numbers, long", view: full(GymNumbersPage(face: GymFace(time: 7412, sets: 27, planned: 36, volume: 14_320, rate: 128, highest: 195, board: b)))),
        Shot(name: "controls", view: full(GymControlsPage(all: {}, add: {}, end: {}, lock: {}))), Shot(name: "record", view: full(FeatPage(best: best))), Shot(name: "record, long", view: full(FeatPage(best: strong))),
        Shot(name: "begin", view: full(GymPausePage(sets: 0, time: 0))), Shot(name: "over", view: full(GymPausePage(sets: 16, time: 3300))),
    ]
    let now = Date.now
    func block(_ id: String, _ kg: Double, _ reps: [Int], done: Int = 9) -> Block { Block(exercise: ex(id), lifts: reps.enumerated().map { Lift(kilograms: kg, reps: $0.element, done: $0.offset < done ? now : nil) }) }
    var session = GymSession(name: "Upper Body", start: now.addingTimeInterval(-3312), end: now, blocks: [block("bench-press", 92.5, [8, 7, 6, 5]), block("barbell-row", 70, [10, 9, 8]), block("lat-pulldown", 55, [12, 11, 10]), block("dumbbell-curl", 14, [12, 12])], effort: 7)
    session.pulse = Pulse(b)
    var heavy = Routine.Item("squat", sets: 4, reps: 5...8, rest: 180); (heavy.left, heavy.drops, heavy.note) = (2, 1, "Belt from the second set.")
    var lower = GymFlow(Routine(name: "Lower", items: [heavy, .init("leg-curl", sets: 3, reps: 10...15, rest: 90), .init("bench-press", sets: 3, reps: 10...15, rest: 60)]), news: WatchNews())
    lower.turn(kilograms: 100)
    pages["gymlists"] = [
        Shot(name: "menu", title: "Squat", isLong: true, view: inset(GymMenuBody(flow: lower))), Shot(name: "how", isLong: true, view: inset(HowBody(exercise: bench, last: [set, old]))),
        Shot(name: "summary", isLong: true, view: AnyView(GymSummaryBody(session: session, bests: [best], before: 6400, place: "Saved on your iPhone", isSent: true).padding(.horizontal, 8))),
        Shot(name: "sets", title: "All Sets", isLong: true, view: inset(VStack(alignment: .leading, spacing: 16) { BlockRows(block: block("bench-press", 92.5, [8, 7, 6, 5], done: 2), isSkipped: false, current: 2, round: "A"); BlockRows(block: block("barbell-row", 70, [10, 9, 8], done: 0), isSkipped: true, current: nil) })),
    ]
    return pages
}

let args = CommandLine.arguments, out = args.count > 1 ? args[1] : "."
let sizes: [String: CGSize] = ["40": .init(width: 162, height: 197), "44": .init(width: 184, height: 224), "46": .init(width: 208, height: 248)]
let which = args.count > 2 ? args[2] : "44"
UserDefaults.standard.set(args.contains("imperial") ? "imperial" : "metric", forKey: "units")
UserDefaults.standard.set(args.contains("imperial") ? "lb" : "kg", forKey: "weights")
MainActor.assumeIsolated {
    if out == "check" { check(); return }
    for (name, all) in shots() where args.count <= 3 || args[3] == name || args[3] == "all" {
        let wide = all.contains(where: \.isLong) ? all.count : 5
        let sheet = VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(stride(from: 0, to: all.count, by: wide)), id: \.self) { i in
                HStack(alignment: .top, spacing: 10) { ForEach(i..<min(i + wide, all.count), id: \.self) { n in Glass(name: all[n].name, title: all[n].title, size: sizes[which]!, isLong: all[n].isLong) { all[n].view } } }
            }
        }
        .padding(10).background(Color(white: 0.8)).environment(\.colorScheme, .dark).foregroundStyle(.white)
        let r = ImageRenderer(content: sheet)
        r.scale = 2
        guard let image = r.cgImage, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { print("couldn’t draw \(name)"); continue }
        try! data.write(to: URL(filePath: out).appending(path: "watch-\(name)-\(which).png"))
        print("watch-\(name)-\(which).png")
    }
}
