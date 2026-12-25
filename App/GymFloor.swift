import AudioToolbox
import ChalkCore
import SwiftUI
import UIKit

/// The gym session that's going on. It's written to disk after every change.
@MainActor @Observable final class GymFloor {
    struct Rest: Codable, Equatable { var start, end: Date; var block: UUID }
    /// A plank or a hang being timed.
    struct Hold: Codable, Equatable { var block, lift: UUID; var start: Date; var goal: TimeInterval }
    /// Something worth a line across the screen for a few seconds.
    struct News: Equatable, Identifiable { let id = UUID(); var title, words: String }
    /// How the session came about, so what changed can be put back into the routine.
    struct Origin: Codable, Equatable { var routine: UUID; var isLight = false; var week: Int?; var place: UUID? }

    private struct Kept: Codable { var session: GymSession; var asks: [UUID: Ask]; var rest: Rest?; var routine: UUID?; var origin: Origin?; var hold: Hold?; var at: UUID? }

    @ObservationIgnored weak var model: AppModel?
    private(set) var session: GymSession?
    private(set) var asks: [UUID: Ask] = [:]
    /// Stays after it's over, counting on, until the next set.
    private(set) var rest: Rest?
    private(set) var hold: Hold?
    private(set) var origin: Origin?
    /// Where the last set was ticked.
    private(set) var at: UUID?
    /// What to change in the next set, after how the last one went.
    private(set) var advice: [UUID: Gym.Advice] = [:]
    /// Sets that beat everything before them.
    private(set) var feats: [Lift.ID: Gym.Feat] = [:]
    private(set) var news: News?
    /// The exercise to bring on screen, set when it's another one's turn.
    var goto: UUID?
    @ObservationIgnored private var bell: Task<Void, Never>?
    @ObservationIgnored private var hush: Task<Void, Never>?
    /// The best of each exercise before today.
    @ObservationIgnored private var tops: [Exercise.ID: Gym.Top] = [:]

    var routine: UUID? { origin?.routine }
    var done: Int { session?.blocks.reduce(0) { $0 + $1.lifts.count { $0.done != nil && $0.kind != .warmUp && $0.kind != .drop } } ?? 0 }
    var planned: Int { session?.blocks.reduce(0) { $0 + $1.lifts.count { $0.kind != .warmUp && $0.kind != .drop } } ?? 0 }
    var place: GymPlace { model?.place ?? GymPlace(isMetric: Show.kilos) }

    // MARK: Starting and ending

    func begin(_ from: Routine?, isLight: Bool = false, week: Int? = nil) {
        guard session == nil, let model else { return }
        var new = GymSession(name: from?.name ?? "Gym", start: .now)
        new.routine = from?.id
        clear()
        origin = from.map { Origin(routine: $0.id, isLight: isLight, week: week, place: model.you.gym) }
        for (b, ask) in from.map({ r in Gym.laid(r, isLight: isLight, at: place, find: model.exercise) { Gym.lastBlock($0, in: model.sessions, named: r.name)?.block.lifts } }) ?? [] {
            asks[b.id] = ask
            new.blocks.append(b)
        }
        tops = Gym.tops(model.sessions)
        session = new
        keep()
    }

    func carryOn() {
        guard session == nil, let model, let kept = model.library.load(Kept.self, "gym-now") else { return }
        (session, asks, rest, hold, at) = (kept.session, kept.asks, kept.rest, kept.hold, kept.at)
        // Files from before programs only know the routine.
        origin = kept.origin ?? kept.routine.map { Origin(routine: $0) }
        // Long over, it says nothing anymore.
        if let rest, rest.end < .now.addingTimeInterval(-600) { self.rest = nil }
        if let hold, hold.start < .now.addingTimeInterval(-1800) { self.hold = nil }
        tops = Gym.tops(model.sessions)
        ring()
        LiveNow.shared.show(gym: self)
    }

    /// The routine it came from, as you did it today. Nil when nothing about it changed.
    var changed: (old: Routine, new: Routine)? {
        guard let session, let origin, !origin.isLight, let old = model?.routine(origin.routine) else { return nil }
        // Extra sets from the week of a program aren't a change of yours.
        let shaped = origin.week.flatMap { w in model?.program?.shaped(old, week: w) } ?? old
        guard var new = shaped.asDone(session, asks) else { return nil }
        for i in new.items.indices {
            guard let was = old.items.first(where: { $0.id == new.items[i].id }), let asked = shaped.items.first(where: { $0.id == was.id }) else { continue }
            new.items[i].left = was.left
            if new.items[i].sets == asked.sets { new.items[i].sets = was.sets }
        }
        return new == old ? nil : (old, new)
    }

    /// Leaves out what wasn't done, saves the rest and opens it.
    func finish(effort: Double?, keeping new: Routine? = nil) {
        guard var s = session, let model else { return }
        let last = s.blocks.flatMap(\.lifts).compactMap(\.done).max() ?? .now
        // Forgotten and ended hours later, it stops a few minutes after the last set instead.
        s.end = Date.now.timeIntervalSince(last) > 3600 ? last.addingTimeInterval(120) : .now
        s.effort = effort
        s.blocks = s.blocks.compactMap { b in var b = b; b.lifts.removeAll { $0.done == nil }; return b.lifts.isEmpty ? nil : b }
        guard !s.blocks.isEmpty else { discard(); return }
        s.tidyGroups()
        model.save(s)
        guard model.session(s.id) != nil else { return }
        if let new { model.save(new) }
        letGo()
        model.card = .session(s.id)
        if !model.isSample { Task { await Health.shared.save(s) } }
    }

    func discard() { letGo(); if model?.card == .lifting { model?.card = nil } }

    private func clear() { (asks, rest, hold, origin, at, advice, feats, news, goto) = ([:], nil, nil, nil, nil, [:], [:], nil, nil) }

    private func letGo() {
        bell?.cancel()
        Notes.dropRest()
        session = nil
        clear()
        model?.library.drop("gym-now")
        LiveNow.shared.end(run: false)
    }

    // MARK: Sets

    func block(_ id: UUID?) -> Block? { session?.blocks.first { $0.id == id } }
    private func place(of block: UUID?) -> Int? { session?.blocks.firstIndex { $0.id == block } }

    func change(_ block: UUID, _ how: (inout Block) -> Void) {
        guard let i = place(of: block) else { return }
        how(&session!.blocks[i])
        keep()
    }

    func change(_ block: UUID, _ lift: UUID, _ how: (inout Lift) -> Void) {
        change(block) { b in if let i = b.lifts.firstIndex(where: { $0.id == lift }) { how(&b.lifts[i]) } }
    }

    /// The same set last time.
    func before(_ b: Block) -> (sets: [Lift.ID: Lift], date: Date?) {
        guard let model, let last = Gym.lastBlock(b.exercise.id, in: model.sessions, named: session?.name) else { return ([:], nil) }
        return (Gym.before(b.lifts, last: last.block.lifts), last.date)
    }

    /// Ticks a set off, or takes the tick away again. Ticking starts the rest, or sends you to the exercise it's paired with.
    func tick(_ block: UUID, _ lift: UUID) {
        guard let i = place(of: block), let b = session?.blocks[i], let l = b.lifts.first(where: { $0.id == lift }) else { return }
        advice[block] = nil
        if hold?.lift == lift { hold = nil }
        guard l.done == nil else {
            change(block, lift) { $0.done = nil }
            feats[lift] = nil
            if rest?.block == block { endRest() }
            return
        }
        change(block, lift) { $0.done = .now }
        at = block
        var did = l
        did.done = .now
        // The next set starts from what you just did, when there was nothing to go by.
        if tops[b.exercise.id] == nil, l.kind != .warmUp {
            change(block) { b in for i in b.lifts.indices where b.lifts[i].done == nil && b.lifts[i].kind == .working && (b.lifts[i].kilograms == 0 || l.kilograms == 0) { b.lifts[i].kilograms = l.kilograms; if l.reps > 0 { b.lifts[i].reps = l.reps }; b.lifts[i].seconds = l.seconds; b.lifts[i].meters = l.meters } }
        }
        cheer(did, b)
        let ask = asks[block] ?? Ask()
        if let n = session?.open(in: i), let next = session?.blocks[i].lifts[n], next.kind == .working { advice[block] = Gym.advice(after: did, b.exercise, ask, next: next, at: place) }
        if let turn = session?.turn(after: i) {
            if turn.rests { startRest(Gym.rest(after: l, ask), block) } else { endRest() }
            if turn.block != i, let to = session?.blocks[turn.block].id { goto = to }
        } else {
            endRest()
            if feats[lift] == nil { tell("That’s all of it", "Finish when you’re ready.") }
        }
        LiveNow.shared.show(gym: self)
    }

    /// Says so when a set beats everything before it, today's earlier ones included.
    private func cheer(_ l: Lift, _ b: Block) {
        guard var top = tops[b.exercise.id] else { return }
        for x in session?.blocks.filter({ $0.exercise.id == b.exercise.id }).flatMap(\.lifts) ?? [] where x.id != l.id { top.take(x) }
        guard let feat = Gym.feat(l, b.exercise.kind, over: top) else { return }
        // One trophy for each exercise: the newest is the best.
        for x in b.lifts { feats[x.id] = nil }
        feats[l.id] = feat
        tell("\(feat.title): \(b.exercise.name)", feat.words(l, b.exercise.kind))
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func tell(_ title: String, _ words: String) {
        let new = News(title: title, words: words)
        withAnimation(.snappy) { news = new }
        AccessibilityNotification.Announcement("\(title). \(words)").post()
        hush?.cancel()
        hush = Task { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled, news == new { withAnimation(.snappy) { news = nil } } }
    }
    func hideNews() { withAnimation(.snappy) { news = nil } }

    func take(_ a: Gym.Advice, _ block: UUID) {
        change(block) { b in for i in b.lifts.indices where b.lifts[i].done == nil && b.lifts[i].kind == .working { b.lifts[i].kilograms = a.kilograms; b.lifts[i].reps = a.reps } }
        advice[block] = nil
    }

    /// The set you're about to do.
    var next: (block: Block, lift: Lift)? {
        guard let s = session, let t = place(of: at).map({ s.turn(after: $0) }) ?? s.firstOpen() else { return nil }
        return (s.blocks[t.block], s.blocks[t.block].lifts[t.lift])
    }
    var nextWords: String? { next.map { "\($0.block.exercise.name), \($0.lift.words($0.block.exercise.kind))" } }
    /// Never done before, and nothing filled in yet.
    func lacksWeight(_ b: Block) -> Bool { tops[b.exercise.id] == nil && !b.lifts.contains { $0.kilograms > 0 || $0.done != nil } }
    /// Whether a set can be ticked without looking: its weight and reps are filled in.
    func knows(_ b: Block, _ l: Lift) -> Bool {
        switch b.exercise.kind {
        case .weight, .eachHand: l.reps > 0 && l.kilograms > 0
        case .assisted: l.reps > 0 && !lacksWeight(b)
        case .bodyweight: l.reps > 0
        case .time: (l.seconds ?? 0) > 0
        case .distance: (l.meters ?? 0) > 0
        }
    }
    /// Ticks the next set from the Lock Screen. A plank being held stops there.
    func tickNext() {
        if hold != nil { letDown(); return }
        guard let n = next, knows(n.block, n.lift) else { return }
        tick(n.block.id, n.lift.id)
    }

    func addSet(_ block: UUID) {
        change(block) { b in
            let last = b.lifts.last { $0.kind != .drop && $0.kind != .warmUp }
            b.lifts.append(Lift(kilograms: last?.kilograms ?? 0, reps: last?.reps ?? asks[block]?.low ?? 8, seconds: last?.seconds, meters: last?.meters))
        }
        if b(block)?.exercise.kind == .time { change(block) { b in if let n = b.lifts.indices.last, b.lifts[n].seconds == nil { b.lifts[n].seconds = 30; b.lifts[n].reps = 1 } } }
    }
    private func b(_ id: UUID) -> Block? { block(id) }

    /// A lighter set right after this one, before anything else.
    func addDrop(_ block: UUID, after lift: UUID) {
        change(block) { b in
            guard var i = b.lifts.firstIndex(where: { $0.id == lift }) else { return }
            while b.lifts.indices.contains(i + 1), b.lifts[i + 1].kind == .drop { i += 1 }
            b.lifts.insert(Gym.drop(after: b.lifts[i], b.exercise, at: place), at: i + 1)
        }
    }
    func removeSet(_ block: UUID, _ lift: UUID) { change(block) { $0.lifts.removeAll { $0.id == lift } }; feats[lift] = nil }

    /// Puts all the warm-ups before the working sets, or takes the ones not done yet away.
    func toggleWarmUps(_ block: UUID) {
        guard let b = b(block), let model else { return }
        if b.lifts.contains(where: { $0.kind == .warmUp && $0.done == nil }) { change(block) { $0.lifts.removeAll { $0.kind == .warmUp && $0.done == nil } }; return }
        guard let first = b.lifts.first(where: { $0.kind == .working && $0.done == nil }) ?? b.lifts.first(where: { $0.kind == .working }) else { return }
        let new = Gym.warmUps(to: first.kilograms, b.exercise, model.you.warmUps, at: place), done = b.lifts.lastIndex { $0.kind == .warmUp }.map { $0 + 1 } ?? 0
        change(block) { $0.lifts.insert(contentsOf: new, at: done) }
    }

    // MARK: Holding

    func hold(_ block: UUID, _ lift: UUID) {
        guard let l = b(block)?.lifts.first(where: { $0.id == lift }) else { return }
        endRest()
        hold = Hold(block: block, lift: lift, start: .now, goal: l.seconds ?? 30)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        keep()
        ring()
    }
    /// Ends it and writes down how long it really was.
    func letDown() {
        guard let h = hold else { return }
        let long = Date.now.timeIntervalSince(h.start).rounded()
        hold = nil
        change(h.block, h.lift) { $0.seconds = long; $0.reps = max(1, $0.reps) }
        if b(h.block)?.lifts.first(where: { $0.id == h.lift })?.done == nil { tick(h.block, h.lift) }
    }
    func dropHold() { hold = nil; bell?.cancel(); keep() }

    // MARK: Exercises

    func add(_ exercises: [Exercise], after block: UUID? = nil) {
        guard session != nil else { return }
        let new = exercises.map { made($0, 3, Ask(low: 8, high: 12, rest: model?.you.rests[$0.id] ?? 120)) }
        let i = place(of: block).map { $0 + 1 } ?? session!.blocks.count
        session?.blocks.insert(contentsOf: new, at: i)
        goto = new.first?.id
        keep()
    }

    /// Does the sets that are left with another exercise. What's done stays where it is.
    func swap(_ block: UUID, to exercise: Exercise) {
        guard let i = place(of: block), let old = session?.blocks[i] else { return }
        let left = old.lifts.filter { $0.done == nil && ($0.kind == .working || $0.kind == .failed) }.count
        var new = made(exercise, max(1, left), asks[block] ?? Ask())
        new.group = old.group
        session!.blocks[i].lifts.removeAll { $0.done == nil }
        if session!.blocks[i].lifts.isEmpty { session!.blocks[i] = new } else { session!.blocks[i].group = nil; session!.blocks.insert(new, at: i + 1) }
        (advice[block], goto) = (nil, new.id)
        keep()
    }

    func remove(_ block: UUID) {
        if rest?.block == block { endRest() }
        if hold?.block == block { hold = nil }
        session?.blocks.removeAll { $0.id == block }
        session?.tidyGroups()
        keep()
    }
    func arrange(_ blocks: [Block]) { session?.blocks = blocks; keep() }
    func pair(_ a: UUID, with b: UUID) { session?.pair(a, with: b); keep() }
    func unpair(_ a: UUID) { session?.unpair(a); keep() }
    func rename(_ name: String) { session?.name = name; keep() }

    func setRest(_ seconds: TimeInterval, _ block: UUID) {
        asks[block, default: Ask()].rest = seconds
        if let e = b(block)?.exercise.id, origin.flatMap({ o in model?.routine(o.routine)?.items.contains { $0.exercise == e } }) != true { model?.you.rests[e] = seconds }
        if var r = rest, r.block == block, r.end > .now { r.end = max(.now.addingTimeInterval(1), r.start.addingTimeInterval(seconds)); rest = r; ring() }
        keep()
    }

    /// Another gym has other weights, so what's left is moved to the nearest one it has.
    func go(to gym: UUID) {
        model?.you.gym = gym
        guard session != nil else { return }
        for i in session!.blocks.indices where [.weight, .eachHand].contains(session!.blocks[i].exercise.kind) {
            for j in session!.blocks[i].lifts.indices where session!.blocks[i].lifts[j].done == nil { session!.blocks[i].lifts[j].kilograms = place.near(session!.blocks[i].lifts[j].kilograms, session!.blocks[i].exercise) }
        }
        keep()
    }

    private func made(_ e: Exercise, _ sets: Int, _ ask: Ask) -> Block {
        let last = model.flatMap { Gym.lastBlock(e.id, in: $0.sessions, named: session?.name) }?.block.lifts
        let b = Block(exercise: e, lifts: Gym.targets(e, ask, sets: sets, last: last, at: place))
        asks[b.id] = ask
        return b
    }

    // MARK: Resting

    func startRest(_ seconds: TimeInterval, _ block: UUID) {
        rest = Rest(start: .now, end: .now.addingTimeInterval(seconds), block: block)
        // Only now is it clear what the messages are for.
        Notes.ask()
        keep()
        ring()
    }
    func restLonger(_ seconds: TimeInterval) {
        guard let r = rest else { return }
        // Asked for more after it was over, it starts from now.
        rest?.end = max(.now.addingTimeInterval(1), max(r.end, seconds > 0 ? .now : .distantPast).addingTimeInterval(seconds))
        keep()
        ring()
    }
    func endRest() { rest = nil; bell?.cancel(); Notes.dropRest(); keep() }

    private func ring() {
        bell?.cancel()
        Notes.dropRest()
        let sound = model?.you.restSound ?? true
        if let h = hold {
            bell = Task {
                try? await Task.sleep(for: .seconds(max(0, h.start.addingTimeInterval(h.goal).timeIntervalSinceNow)))
                if !Task.isCancelled, hold == h { chime(sound) }
            }
            return
        }
        guard let r = rest, r.end > .now else { return }
        Notes.rest(over: r.end, next: nextWords, sound: sound)
        bell = Task {
            try? await Task.sleep(for: .seconds(max(0, r.end.timeIntervalSinceNow)))
            guard !Task.isCancelled, rest == r else { return }
            chime(sound)
            LiveNow.shared.show(gym: self)
        }
    }

    /// Open and on screen, it buzzes by itself, and the message isn't needed.
    private func chime(_ sound: Bool) {
        guard UIApplication.shared.applicationState == .active else { return }
        Notes.dropRest()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if sound { AudioServicesPlaySystemSound(1057) }
    }

    private func keep() {
        guard let session, let model else { return }
        try? model.library.keep(Kept(session: session, asks: asks, rest: rest, origin: origin, hold: hold, at: at), "gym-now")
        LiveNow.shared.show(gym: self)
    }

    /// Gets a made-up session to an interesting point, for looking at screens.
    func rehearse() {
        #if DEBUG
        guard let n = Rehearsal.value("--sets").flatMap(Int.init), session != nil else { return }
        if CommandLine.arguments.contains("--pair"), let b = session?.blocks, b.count > 2 { pair(b[1].id, with: b[2].id) }
        if CommandLine.arguments.contains("--warm"), let b = session?.blocks.first { toggleWarmUps(b.id) }
        for k in 0..<n { if let x = next { if k == 1, CommandLine.arguments.contains("--record") { change(x.block.id, x.lift.id) { $0.kilograms += 15 } }; change(x.block.id, x.lift.id) { $0.left = 2 }; tick(x.block.id, x.lift.id) } }
        #endif
    }
}
