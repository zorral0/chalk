import ChalkCore
import Foundation

/// A gym session as it goes: what's done, what's next, and what's filled in for you. It's kept on disk after every set.
struct GymFlow: Codable, Equatable {
    /// What an exercise asks for. Sessions kept by older versions only have the first five.
    struct Ask: Codable, Equatable {
        var sets = 3
        var low = 8, high = 12
        var rest: TimeInterval = 120
        var skipped = false
        /// Reps to keep in reserve.
        var left: Int?
        var isLight: Bool?
        var note: String?

        var plain: ChalkCore.Ask { .init(low: low, high: high, rest: rest, left: left, isLight: isLight ?? false) }
        init(sets: Int = 3) { self.sets = sets }
        init(_ a: ChalkCore.Ask, sets: Int, note: String?) { (self.sets, low, high, rest, left, isLight, self.note) = (sets, a.low, a.high, a.rest, a.left, a.isLight, note) }
    }
    /// What to change in the sets that are left, after how the last one went.
    struct Hint: Codable, Equatable { var kilograms: Double; var reps: Int; var isLighter: Bool }
    /// One set in one exercise.
    struct Spot: Codable, Hashable { var block, lift: Int }
    struct Rest: Codable, Equatable { var start, end: Date }

    private(set) var session: GymSession
    /// The set on screen. Nil once everything is done.
    private(set) var at: Spot?
    private(set) var rest: Rest?
    /// True while an earlier set is being put right.
    private(set) var isFixing = false

    /// The best there was of each exercise before today.
    private var tops: [Exercise.ID: Gym.Top]?

    private(set) var hint: Hint?
    /// The set you just did, which can still be told how many more would have gone.
    private var just: Lift.ID?
    /// What there is to lift with. Nil in sessions kept by older versions.
    private var place: GymPlace?
    private var warmUps: [Gym.WarmUp]?
    private var pins: [Exercise.ID: String]?

    private var asks: [UUID: Ask] = [:]
    private var last: [Exercise.ID: [Lift]]
    /// The set as it was before you turned anything.
    private var offered: Lift?
    private var back: Spot?

    init(_ routine: Routine?, isLight: Bool = false, news: WatchNews, now: Date = .now) {
        session = GymSession(name: routine?.name ?? "Gym", start: now)
        session.routine = routine?.id
        (last, tops, place, warmUps, pins) = (news.last, news.tops, news.gym, news.warmUps, news.pins)
        if let routine {
            for i in routine.items { if let old = news.before(i.exercise, in: routine.id) { last[i.exercise] = old } }
            let notes = Dictionary(routine.items.map { ($0.exercise, $0.note) }) { a, _ in a }
            for (block, ask) in Gym.laid(routine, isLight: isLight, at: news.gym, find: news.exercise, last: { [last] in last[$0] }) {
                session.blocks.append(block)
                asks[block.id] = Ask(ask, sets: block.lifts.count { $0.kind != .drop }, note: notes[block.exercise.id] ?? nil)
            }
        }
        arrive(turn(after: nil))
    }

    var gym: GymPlace { place ?? GymPlace(isMetric: Show.kilos) }

    // MARK: What's on screen

    var block: Block? { at.map { session.blocks[$0.block] } }
    var lift: Lift? { at.map { session.blocks[$0.block].lifts[$0.lift] } }

    /// "Set 2 of 4", "Warm-up" or "Drop set".
    var setName: String {
        guard let at, let lift, let block else { return "" }
        switch lift.kind {
        case .warmUp: return "Warm-up"
        case .drop: return "Drop set"
        case .working, .failed: return "Set \(block.lifts[...at.lift].count(where: Self.isMain)) of \(block.lifts.count(where: Self.isMain))"
        }
    }

    /// What you did last time in this set.
    var lastTime: Lift? { block.flatMap { b in lift.flatMap { Gym.before(b.lifts, last: last[b.exercise.id] ?? [])[$0.id] } } }
    /// Every set of an exercise from the last time.
    func lastSets(_ e: Exercise.ID) -> [Lift] { last[e] ?? [] }

    /// "8–12 reps, 2 in reserve".
    var goal: String? {
        guard let block, let ask = asks[block.id], ![.time, .distance].contains(block.exercise.kind) else { return nil }
        return "\(Show.reps(ask.low, ask.high)) reps" + (ask.isLight == true ? ", easy" : ask.left.map { $0 == 0 ? ", to failure" : ", \($0) in reserve" } ?? "")
    }
    /// What you wrote down about the exercise, and what the routine says about it.
    var notes: [String] { block.map { b in [pins?[b.exercise.id], asks[b.id]?.note].compactMap { $0 }.filter { !$0.isEmpty } } ?? [] }
    /// The other exercises done in turn with the one on screen.
    var partners: [Exercise] { at.map { a in session.partners(of: a.block).filter { $0 != a.block }.map { session.blocks[$0].exercise } } ?? [] }

    private static func isMain(_ l: Lift) -> Bool { l.kind != .warmUp && l.kind != .drop }

    /// The weights there are for this exercise: the lightest, and how far apart they lie, in kilograms.
    var weights: (base: Double, step: Double) {
        guard let e = block?.exercise else { return (0, Show.step) }
        let unit = gym.isMetric ? 1 : 1 / GymPlace.pounds, step = max(0.25, gym.every(e)) * unit
        return (e.usesBar ? (gym.bar(e.equipment) * unit).truncatingRemainder(dividingBy: step) : 0, step)
    }

    /// Which plates go on each side of the bar for a set.
    func plates(_ l: Lift) -> String? {
        guard let e = block?.exercise, e.usesBar, l.kilograms > 0 else { return nil }
        let unit = gym.isMetric ? 1 : 1 / GymPlace.pounds
        if l.kilograms < gym.bar(e.equipment) * unit - 0.01 { return "Lighter than the bar" }
        let p = gym.load(l.kilograms, e)
        return p.each.isEmpty ? "Just the bar" : "Each side \(p.each.map { $0.formatted() }.joined(separator: " + "))\(gym.isMetric == Show.kilos ? "" : gym.isMetric ? " kg" : " lb")"
    }

    /// Whether the last set can still be told how many more would have gone.
    var asksLeft: Bool { just.flatMap(find).map { $0.left == nil && $0.done != nil } ?? false }

    func isSkipped(_ block: Int) -> Bool { asks[session.blocks[block].id]?.skipped ?? false }
    var plannedSets: Int { session.blocks.indices.reduce(0) { sum, b in sum + session.blocks[b].lifts.count { Self.isMain($0) && ($0.done != nil || !isSkipped(b)) } } }
    /// Kilograms so far.
    var volume: Double { session.blocks.reduce(0) { $0 + $1.volume } }
    /// Kilograms the same exercises came to last time. Nil if you hadn't done all of them before.
    var volumeBefore: Double? {
        let done = session.blocks.filter { !$0.working.isEmpty }
        guard !done.isEmpty, Set(done.map(\.exercise.id)).count == done.count, done.allSatisfy({ last[$0.exercise.id] != nil }) else { return nil }
        return done.reduce(0) { $0 + Block(exercise: $1.exercise, lifts: last[$1.exercise.id] ?? []).volume }
    }
    /// Working sets. A warm-up or a drop isn't one.
    var doneSets: Int { session.blocks.reduce(0) { $0 + $1.lifts.count { $0.done != nil && Self.isMain($0) } } }
    /// Whether there's anything to save.
    var hasDone: Bool { session.blocks.contains { $0.lifts.contains { $0.done != nil } } }

    struct Best: Equatable, Identifiable { var exercise: Exercise; var lift: Lift; var feat: Gym.Feat; var id: Exercise.ID { exercise.id } }

    /// What you did today that you'd never done before, the best for each exercise. Worked out afresh, so a set put right later is judged as it stands.
    var bests: [Best] {
        var tops = tops ?? [:], out: [Best] = []
        for block in session.blocks {
            guard var top = tops[block.exercise.id] else { continue }
            for lift in block.lifts.filter({ $0.done != nil }).sorted(by: { ($0.done ?? .now) < ($1.done ?? .now) }) {
                if let feat = Gym.feat(lift, block.exercise.kind, over: top) { out.removeAll { $0.exercise.id == block.exercise.id }; out.append(.init(exercise: block.exercise, lift: lift, feat: feat)) }
                top.take(lift)
            }
            tops[block.exercise.id] = top
        }
        return out
    }

    // MARK: Changing the set on screen

    mutating func turn(reps: Int) { change { $0.reps = max(0, reps) } }
    mutating func turn(kilograms: Double) { change { $0.kilograms = max(0, kilograms) } }
    mutating func turn(seconds: TimeInterval) { change { $0.seconds = max(0, seconds) } }
    mutating func turn(meters: Double) { change { $0.meters = max(0, meters) } }

    private mutating func change(_ how: (inout Lift) -> Void) {
        guard let at else { return }
        how(&session.blocks[at.block].lifts[at.lift])
    }

    mutating func done(_ now: Date = .now) {
        guard let at, let lift else { return }
        if isFixing { endFixing(); return }
        change { $0.done = now }
        carry(on: lift, at)
        let ask = asks[session.blocks[at.block].id] ?? Ask(), turn = turn(after: at.block)
        just = lift.kind == .warmUp ? nil : lift.id
        arrive(turn)
        advise()
        // Straight on to a drop, or to the exercise it takes turns with.
        rest = turn?.rests == true ? Rest(start: now, end: now.addingTimeInterval(Gym.rest(after: lift, ask.plain))) : nil
    }

    /// A different weight or a first time carries on to the sets after it.
    private mutating func carry(on lift: Lift, _ at: Spot) {
        guard lift.kind != .warmUp, let offered else { return }
        let e = session.blocks[at.block].exercise, isNew = last[e.id]?.isEmpty ?? true, isOther = offered.kilograms != lift.kilograms
        guard isNew || isOther else { return }
        for i in session.blocks[at.block].lifts.indices where i > at.lift && session.blocks[at.block].lifts[i].done == nil && session.blocks[at.block].lifts[i].kind != .warmUp {
            if session.blocks[at.block].lifts[i].kind == .drop { session.blocks[at.block].lifts[i].kilograms = Gym.drop(after: session.blocks[at.block].lifts[i - 1], e, at: gym).kilograms; continue }
            session.blocks[at.block].lifts[i].kilograms = lift.kilograms
            if isNew { (session.blocks[at.block].lifts[i].reps, session.blocks[at.block].lifts[i].seconds, session.blocks[at.block].lifts[i].meters) = (lift.reps, lift.seconds, lift.meters) }
        }
    }

    /// How many more would have gone in the set you just did. The next targets go by it.
    mutating func left(_ n: Int) {
        guard let just else { return }
        for b in session.blocks.indices { if let i = session.blocks[b].lifts.firstIndex(where: { $0.id == just }) { session.blocks[b].lifts[i].left = n } }
        advise()
    }

    /// Takes the suggestion for the sets that are left.
    mutating func useHint() {
        guard let hint, let at else { return }
        for i in session.blocks[at.block].lifts.indices where i >= at.lift && session.blocks[at.block].lifts[i].done == nil && session.blocks[at.block].lifts[i].kind == .working {
            (session.blocks[at.block].lifts[i].kilograms, session.blocks[at.block].lifts[i].reps) = (hint.kilograms, hint.reps)
        }
        self.hint = nil
        offered = lift
    }

    private mutating func advise() {
        hint = nil
        guard let at, let lift, lift.kind == .working, let did = just.flatMap(find), session.blocks[at.block].lifts.contains(where: { $0.id == did.id }) else { return }
        hint = Gym.advice(after: did, session.blocks[at.block].exercise, (asks[session.blocks[at.block].id] ?? Ask()).plain, next: lift, at: gym).map { Hint(kilograms: $0.kilograms, reps: $0.reps, isLighter: $0.isLighter) }
    }

    private func find(_ id: Lift.ID) -> Lift? { session.blocks.lazy.flatMap(\.lifts).first { $0.id == id } }

    mutating func restLonger(_ seconds: TimeInterval) { rest?.end.addTimeInterval(seconds) }
    mutating func endRest() { rest = nil }

    // MARK: Changing the plan

    /// Makes this set a warm-up at about half the weight, and leaves the working sets to come after it. Asked again, it takes that back.
    mutating func toggleWarmUp() {
        guard let at, let lift, let offered else { return }
        if isFixing || lift.done != nil { change { $0.kind = lift.kind == .warmUp ? .working : .warmUp }; return }
        if lift.kind == .warmUp {
            session.blocks[at.block].lifts.remove(at: at.lift)
            if session.blocks[at.block].lifts.indices.contains(at.lift) { arrive(at) } else { arrive(turn(after: at.block)) }
        } else {
            // A weight you've already turned to is left alone.
            let half = lift.kilograms == offered.kilograms && lift.kilograms > 0 ? gym.near(lift.kilograms / 2, session.blocks[at.block].exercise) : lift.kilograms
            change { $0.kilograms = offered.kilograms }
            session.blocks[at.block].lifts.insert(Lift(kind: .warmUp, kilograms: half, reps: lift.reps, seconds: lift.seconds, meters: lift.meters), at: at.lift)
            arrive(at)
        }
    }

    /// The lighter sets that would come before this one, if none have been done or planned yet.
    private var ladder: [Lift] {
        guard let block, let lift, lift.kind == .working, !block.lifts.contains(where: { $0.done != nil || $0.kind == .warmUp }) else { return [] }
        return Gym.warmUps(to: lift.kilograms, block.exercise, warmUps ?? Gym.WarmUp.usual, at: gym)
    }
    var canWarmUp: Bool { !ladder.isEmpty }
    mutating func addWarmUps() {
        let new = ladder
        guard let at, !new.isEmpty else { return }
        session.blocks[at.block].lifts.insert(contentsOf: new, at: at.lift)
        arrive(at)
    }

    /// A lighter set straight after this one.
    var canDrop: Bool { block.map { ![.time, .distance].contains($0.exercise.kind) } ?? false && lift.map { $0.kind != .warmUp } ?? false }
    mutating func addDrop() {
        guard let at, let block, let lift, canDrop else { return }
        session.blocks[at.block].lifts.insert(Gym.drop(after: lift, block.exercise, at: gym), at: at.lift + 1)
    }

    var restTime: TimeInterval { block.flatMap { asks[$0.id]?.rest } ?? 120 }
    mutating func setRest(_ seconds: TimeInterval) {
        guard let id = block?.id else { return }
        asks[id, default: Ask()].rest = min(600, max(15, seconds))
    }

    /// Goes to and fro between this exercise and the one after it.
    var nextExercise: Exercise? { at.flatMap { a in session.blocks.indices.first { $0 > a.block && !session.partners(of: a.block).contains($0) && session.open(in: $0) != nil } }.map { session.blocks[$0].exercise } }
    mutating func pairWithNext() {
        guard let at, let id = lift?.id, let n = session.blocks.indices.first(where: { $0 > at.block && !session.partners(of: at.block).contains($0) && session.open(in: $0) != nil }) else { return }
        session.pair(session.blocks[at.block].id, with: session.blocks[n].id)
        stay(on: id)
    }
    mutating func unpair() {
        guard let at, let id = lift?.id else { return }
        session.unpair(session.blocks[at.block].id)
        stay(on: id)
    }

    /// Puts the exercise at the end, for when somebody's on the machine.
    var canWait: Bool { at.map { a in session.blocks.indices.contains { !session.partners(of: a.block).contains($0) && !isSkipped($0) && session.open(in: $0) != nil } } ?? false }
    mutating func doLater() {
        guard let at, canWait else { return }
        let ids = Set(session.partners(of: at.block).map { session.blocks[$0].id }), mine = session.blocks.filter { ids.contains($0.id) }
        session.blocks.removeAll { ids.contains($0.id) }
        session.blocks += mine
        arrive(turn(after: nil))
    }

    mutating func addSet(to block: Int) {
        let e = session.blocks[block].exercise, old = session.blocks[block].lifts.last(where: Self.isMain)
        let new = old.map { Lift(kilograms: $0.kilograms, reps: $0.reps, seconds: $0.seconds, meters: $0.meters) } ?? Gym.targets(e, Ask().plain, sets: 1, last: last[e.id], at: gym).first ?? Lift(reps: 8)
        session.blocks[block].lifts.append(new)
        asks[session.blocks[block].id]?.skipped = false
        arrive(session.open(in: block).map { .init(block: block, lift: $0) })
    }

    mutating func skipExercise() {
        guard let at else { return }
        asks[session.blocks[at.block].id]?.skipped = true
        arrive(turn(after: at.block))
    }

    /// Does the sets that are left with another exercise. Sets already done stay where they are.
    mutating func swap(to exercise: Exercise) {
        guard let at else { return }
        let old = session.blocks[at.block], left = old.lifts.count { $0.done == nil && Self.isMain($0) }
        var ask = asks[old.id] ?? Ask()
        (ask.sets, ask.note) = (max(1, left), nil)
        session.blocks[at.block].lifts.removeAll { $0.done == nil }
        let isStarted = !session.blocks[at.block].lifts.isEmpty
        if !isStarted { session.blocks.remove(at: at.block) }
        let place = at.block + (isStarted ? 1 : 0)
        append(exercise, ask, at: place, group: old.group)
    }

    /// Puts a new exercise after the one you're on, and goes to it.
    mutating func add(_ exercise: Exercise) {
        // Not into the middle of a round.
        let place = min(session.blocks.count, (at.map { session.partners(of: $0.block).max() ?? $0.block } ?? session.blocks.count) + 1)
        append(exercise, Ask(sets: max(1, last[exercise.id]?.count(where: Self.isMain) ?? 3)), at: place)
    }

    /// Goes to any set. One that's already done can be put right, and then you're back where you were.
    mutating func go(to spot: Spot) {
        guard session.blocks.indices.contains(spot.block), session.blocks[spot.block].lifts.indices.contains(spot.lift) else { return }
        let isDone = session.blocks[spot.block].lifts[spot.lift].done != nil, from = isFixing ? back : at
        if !isDone { asks[session.blocks[spot.block].id]?.skipped = false }
        arrive(spot)
        if isDone { (isFixing, back) = (true, from) }
    }

    /// Takes a set out: one that's in the log already, or one you won't do.
    mutating func removeSet() {
        guard let at else { return }
        session.blocks[at.block].lifts.remove(at: at.lift)
        guard isFixing else { arrive(turn(after: at.block)); return }
        if let b = back, b.block == at.block, b.lift > at.lift { back?.lift -= 1 }
        endFixing()
    }

    /// The session for the log: only what was done.
    func finished(at end: Date = .now, effort: Double? = nil) -> GymSession {
        var out = session
        out.end = max(end, out.start)
        out.effort = effort
        out.blocks = out.blocks.compactMap { b in
            var b = b
            b.lifts.removeAll { $0.done == nil }
            return b.lifts.isEmpty ? nil : b
        }
        out.tidyGroups()
        return out
    }

    // MARK: Inside

    private mutating func endFixing() {
        if let back { arrive(back) } else { arrive(turn(after: at?.block)) }
    }

    private mutating func arrive(_ spot: Spot?) {
        (at, isFixing, back) = (spot, false, nil)
        offered = lift
    }
    private mutating func arrive(_ turn: GymSession.Turn?) { arrive(turn.map { Spot(block: $0.block, lift: $0.lift) }) }

    /// Finds the set on screen again after exercises changed places.
    private mutating func stay(on id: Lift.ID) {
        for b in session.blocks.indices { if let i = session.blocks[b].lifts.firstIndex(where: { $0.id == id }) { at = Spot(block: b, lift: i); return } }
    }

    /// What comes after a set in this exercise, leaving out the ones you skip.
    private func turn(after block: Int?) -> GymSession.Turn? {
        var s = session
        for b in s.blocks.indices where isSkipped(b) { for i in s.blocks[b].lifts.indices where s.blocks[b].lifts[i].done == nil { s.blocks[b].lifts[i].done = .distantPast } }
        return block.map { s.turn(after: $0) } ?? s.firstOpen()
    }

    private mutating func append(_ exercise: Exercise, _ ask: Ask, at place: Int, group: Int? = nil) {
        let block = Block(exercise: exercise, lifts: Gym.targets(exercise, ask.plain, sets: ask.sets, last: last[exercise.id], at: gym), group: group)
        session.blocks.insert(block, at: place)
        asks[block.id] = ask
        arrive(Spot(block: place, lift: 0))
    }
}
