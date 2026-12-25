import ChalkCore
import Foundation

/// Goes through a gym session the way somebody would on the watch, and weighs what the phone sends. Neither needs a watch.
@MainActor func check() {
    var wrong = 0
    func expect(_ ok: Bool, _ what: String) { print(ok ? "  ok   " : "  WRONG", what); if !ok { wrong += 1 } }
    let bench = Exercise.known.first { $0.id == "bench-press" }!, row = Exercise.known.first { $0.id == "barbell-row" }!
    func past(_ days: Double, _ kg: Double) -> GymSession { let t = Date.now.addingTimeInterval(-days * 86400); return GymSession(name: "Push", start: t, end: t, blocks: [Block(exercise: bench, lifts: [8, 8, 8].map { Lift(kilograms: kg, reps: $0, done: t) }), Block(exercise: row, lifts: [10, 10].map { Lift(kilograms: 60, reps: $0, done: t) })]) }
    var news = WatchNews(sessions: [past(12, 75), past(9, 77.5), past(5, 80)])
    let push = Routine(name: "Push", items: [.init("bench-press", sets: 3, reps: 6...8, rest: 150), .init("barbell-row", sets: 2, reps: 8...12, rest: 90)])
    var flow = GymFlow(push, news: news), now = Date.now
    func tick() { now.addTimeInterval(120); flow.endRest() }
    expect(flow.setName == "Set 1 of 3" && flow.lift?.kilograms == 82.5 && flow.lift?.reps == 6, "one step up from last time, from the bottom of the range: \(flow.lift!.words(.weight))")
    expect(flow.plannedSets == 5, "five sets planned")
    flow.done(now); expect(flow.bests.first?.feat == .heaviest(82.5), "a heavier set than ever is noticed"); expect(flow.rest?.end == now.addingTimeInterval(150), "rest runs for the routine's time"); tick()
    flow.turn(reps: 6); flow.done(now); expect(flow.bests.count == 1, "doing the same again isn't another one"); tick()
    let before = flow; flow.turn(kilograms: 85); flow.done(now); expect(flow.bests.first?.feat == .heaviest(85), "heavier still counts"); flow = before; expect(flow.bests.first?.feat == .heaviest(82.5), "undo takes it back")
    flow.done(now); tick()
    expect(flow.block?.exercise.id == "barbell-row", "goes on to the next exercise")
    // A set typed in wrong, then put right.
    flow.turn(kilograms: 600); flow.done(now); expect(flow.bests.count == 2, "600 kg looks like a record")
    flow.go(to: .init(block: 1, lift: 0)); flow.turn(kilograms: 60); flow.done(now); expect(flow.bests.count == 1, "and isn't one after it's put right")
    tick(); flow.skipExercise(); expect(flow.plannedSets == flow.doneSets && flow.at == nil, "skipping leaves nothing to do")
    expect(abs((flow.volumeBefore ?? 0) - (80 * 24 + 60 * 20)) < 0.1, "what the same exercises came to last time: \(flow.volumeBefore ?? 0) kg")
    let saved = try! JSONDecoder().decode(GymFlow.self, from: JSONEncoder().encode(flow)); expect(saved == flow, "comes back from disk the same")
    var old = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(flow)) as! [String: Any]; old["tops"] = nil
    expect((try? JSONDecoder().decode(GymFlow.self, from: JSONSerialization.data(withJSONObject: old))) != nil, "a session kept by the version before still opens")

    // A session from the version before any of the new parts.
    let plain = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(flow)) as! [String: Any]
    var first = plain; for k in ["place", "warmUps", "pins", "hint", "just"] { first[k] = nil }
    first["asks"] = (plain["asks"] as! [Any]).map { a -> Any in guard var d = a as? [String: Any] else { return a }; for k in ["left", "isLight", "note"] { d[k] = nil }; return d }
    if var s = first["session"] as? [String: Any] { s["routine"] = nil; first["session"] = s }
    expect((try? JSONDecoder().decode(GymFlow.self, from: JSONSerialization.data(withJSONObject: first))) != nil, "and one from the version before the new gym part")

    // Everything a program can ask for: reps in reserve, a drop, exercises in turn, warm-ups.
    var squat = Routine.Item("squat", sets: 3, reps: 5...8, rest: 180); squat.left = 2; squat.drops = 1; squat.note = "Belt on."
    var curl = Routine.Item("dumbbell-curl", sets: 2, reps: 8...12, rest: 90), press = Routine.Item("lateral-raise", sets: 2, reps: 8...12, rest: 90); (curl.group, press.group) = (1, 1)
    let day = Routine(name: "Day A", items: [squat, curl, press])
    for i in day.items { expect(news.exercise(i.exercise) != nil, "knows \(i.exercise)") }
    func did(_ kg: Double, _ reps: [Int]) -> GymSession { let t = Date.now.addingTimeInterval(-4 * 86400); return GymSession(name: "Day A", start: t, end: t, blocks: [Block(exercise: Exercise.known.first { $0.id == "squat" }!, lifts: reps.map { Lift(kilograms: kg, reps: $0, done: t) })]) }
    var told = WatchNews(sessions: [did(100, [7, 7, 6])])
    told.coming = [.init(routine: day, isLight: false, words: "Week 1 of 6")]
    var f = GymFlow(day, news: told)
    expect(f.session.blocks[0].lifts.map(\.reps).prefix(3) == [8, 8, 7] && f.lift?.kilograms == 100, "a rep more in every set until all of them reach the top: \(f.session.blocks[0].lifts.map { $0.words(.weight) })")
    expect(f.goal == "5–8 reps, 2 in reserve" && f.notes == ["Belt on."], "says what it's after: \(f.goal ?? "nothing")")
    expect(f.plannedSets == 7, "a drop isn't a set of its own: \(f.plannedSets)")
    f.addWarmUps(); expect(f.setName == "Warm-up" && f.lift?.kilograms == 40, "warm-ups come first: \(f.session.blocks[0].lifts.filter { $0.kind == .warmUp }.map { $0.words(.weight) })")
    for _ in 0..<3 { now.addTimeInterval(60); f.done(now) }
    expect(f.setName == "Set 1 of 3" && !f.asksLeft && f.rest?.end == now.addingTimeInterval(60), "a short rest after a warm-up, and no questions")
    f.done(now); expect(f.asksLeft, "asks how many more would have gone")
    var weak = f; weak.turn(reps: 3); weak.done(now); weak.left(0)
    expect(weak.hint?.isLighter == true && !weak.asksLeft, "too heavy, so it offers less: \(weak.hint.map { "\($0.kilograms) × \($0.reps)" } ?? "nothing")")
    weak.useHint(); expect(weak.lift!.kilograms < 100 && weak.hint == nil, "and changes the sets that are left")
    f.left(2); expect(f.hint == nil && f.session.blocks[0].lifts[3].left == 2, "right on plan needs no advice")
    f.done(now); f.done(now)
    expect(f.lift?.kind == .drop && f.rest == nil && f.lift?.kilograms == 80, "a drop follows without a rest, a fifth lighter: \(f.lift?.words(.weight) ?? "")")
    f.done(now); expect(f.block?.exercise.id == "dumbbell-curl" && f.rest != nil, "then a rest, and the first of the two in turn")
    f.done(now); expect(f.block?.exercise.id == "lateral-raise" && f.rest == nil, "straight on to the other one")
    f.done(now); expect(f.block?.exercise.id == "dumbbell-curl" && f.rest != nil, "and back to the first after a rest")
    f.unpair(); expect(f.partners.isEmpty && f.block?.exercise.id == "dumbbell-curl", "stops taking turns")
    var later = f; later.doLater(); expect(later.block?.exercise.id == "lateral-raise" && later.session.blocks.last?.exercise.id == "dumbbell-curl", "done later goes to the end")
    later.pairWithNext(); expect(later.partners.first?.id == "dumbbell-curl", "takes turns with the next one")
    var other = f; other.swap(to: Exercise.known.first { $0.id == "hammer-curl" }!); expect(other.block?.exercise.id == "hammer-curl" && other.session.blocks[1].exercise.id == "dumbbell-curl", "swaps what's left for another one")
    let n = f.session.blocks[1].lifts.count; f.removeSet(); expect(f.session.blocks[1].lifts.count == n - 1 && f.block?.exercise.id == "lateral-raise", "a set can be left out")
    let kept = f.finished(at: now); told.take(kept)
    expect(kept.routine == day.id && told.coming?.isEmpty == true && told.last["squat"]?.count == 4, "the next session goes by this one, even before the phone has seen it")
    var heavy = WatchNews(); heavy.routines = [Routine(name: "Heavy", items: [squat]), Routine(name: "Light", items: [squat])]
    func on(_ name: String, _ kg: Double, _ days: Double) -> GymSession { var s = did(kg, [6, 6, 6]); s.name = name; s.start = .now.addingTimeInterval(-days * 86400); return s }
    let two = [on("Heavy", 120, 6), on("Light", 80, 3)]; heavy.last = WatchNews(sessions: two).last; heavy.learn(two)
    expect(GymFlow(heavy.routines[0], news: heavy).lift?.kilograms == 120 && GymFlow(heavy.routines[1], news: heavy).lift?.kilograms == 80, "a heavy day goes by the last heavy day")

    // As full as it gets: ten long routes, fifteen stretches, every exercise done.
    func path(_ n: Int, _ seed: Double) -> [Place] { (0..<n).map { let a = Double($0) / Double(n) * 6.283; return Place(45.4 + seed / 100 + 0.05 * sin(a + seed) + 0.001 * sin(a * 23), -75.7 + 0.07 * cos(a) + 0.0011 * cos(a * 19 + seed)) } }
    func chase(_ seed: Double) -> Chase { Chase(name: "Your best here", track: Track((0..<9000).map { Fix(time: 1e9 + Double($0), latitude: 45.4 + seed / 100 + Double($0) * 2.8 / 111_195, longitude: -75.7 + 0.0002 * sin(Double($0) / 90), altitude: 60) }))! }
    news.ways = (0..<10).map { n in let c = chase(Double(n)); return Way(id: UUID(), name: "Sunday Long Run \(n)", distance: c.distance, times: 12, path: path(140, Double(n)), best: c, last: c) }
    let track = Track((0..<1800).map { Fix(time: 1e9 + Double($0), latitude: 45.4 + Double($0) * 2.8 / 111_195, longitude: -75.7, altitude: 60) })
    news.timed = (0..<15).map { n in let s = Stretch(name: "Stretch \(n)", track: track, from: 200, to: 4200)!; return Timed(stretch: s, best: s.passes(track).first, times: 9) }
    news.days = (0..<7).map { .init(date: .now, name: "Tempo", planned: Planned(weekday: $0 + 1, kind: .tempo, distance: 8000)) }
    news.marks = (0..<12).map { .init(name: "Half marathon", distance: Double($0) * 1000 + 1000, best: 1500, likely: 1480) }
    var top = Gym.Top(); top.take(Lift(kilograms: 82.5, reps: 8, done: .now))
    for e in Exercise.known { news.tops[e.id] = top; news.last[e.id] = (0..<5).map { _ in Lift(kilograms: 82.5, reps: 8, done: .now) } }
    let all = Exercise.known.prefix(60).map { Routine.Item($0.id, sets: 4, reps: 8...12, rest: 120) }
    news.routines = (0..<12).map { n in Routine(name: "Routine \(n)", items: Array(all[(n * 5)..<(n * 5 + 5)])) }
    news.coming = (0..<4).map { n in .init(routine: Routine(name: "Day \(n)", items: Array(all[(n * 8)..<(n * 8 + 8)])), isLight: false, words: "Week 2 of 6, 3 reps in reserve") }
    news.place = GymPlace(isMetric: true); news.pins = Dictionary(uniqueKeysWithValues: Exercise.known.prefix(30).map { ($0.id, "Seat on 4, handles in the middle") }); news.warmUps = Gym.WarmUp.usual
    news.lastIn = Dictionary(uniqueKeysWithValues: (0..<90).map { ("\(UUID().uuidString.prefix(8)) \($0)", (0..<5).map { _ in Lift(kilograms: 82.5, reps: 8, done: .now) }) })
    let packed = try! Wire.pack(news), size = packed.count
    expect(size < 200_000, "the fullest message is \(size / 1000) KB of the 262 KB allowed")
    expect((try? Wire.unpack(WatchNews.self, packed))?.ways.count == 10, "and opens again")
    print(wrong == 0 ? "all fine" : "\(wrong) wrong")
}
