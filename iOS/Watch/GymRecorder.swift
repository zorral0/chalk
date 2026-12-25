import ChalkCore
import Foundation

/// Runs a gym session on the watch: keeps every set as it's done, and watches the clock between them.
@MainActor @Observable final class GymRecorder {
    static let shared = GymRecorder()

    enum Phase { case idle, lifting, asking, over }

    private(set) var phase = Phase.idle
    private(set) var flow: GymFlow?
    private var beat: Beat?
    /// How it was before the last set was marked done, for a few seconds.
    private(set) var before: GymFlow?
    /// When you began holding, for a plank and the like.
    private(set) var holding: Date?
    private(set) var summary: GymSession?
    private(set) var summaryBests: [GymFlow.Best] = []
    /// Kilograms the same exercises came to last time.
    private(set) var summaryBefore: Double?
    /// Heart rate zones and calories so far.
    private(set) var board = Board()
    /// Just done, and never done before. On screen for a few seconds.
    private(set) var flash: GymFlow.Best?
    private(set) var problem: String?

    @ObservationIgnored private var recording: Recording?
    @ObservationIgnored private var alarm: Task<Void, Never>?
    @ObservationIgnored private var hold: Task<Void, Never>?
    @ObservationIgnored private var forget: Task<Void, Never>?
    @ObservationIgnored private var giveUp: Task<Void, Never>?
    @ObservationIgnored private var flashing: Task<Void, Never>?

    func start(_ routine: Routine?) {
        guard phase == .idle else { return }
        let news = PhoneLink.shared.fresh, new = GymFlow(routine, isLight: news.coming?.first { $0.id == routine?.id }?.isLight ?? false, news: news)
        do { recording = try Recording(.init(gym: new), id: new.session.id) } catch {
            problem = "The session couldn’t start. Check that the watch has free space, then try again."
            return
        }
        (flow, phase, problem, board) = (new, .lifting, nil, Board(body: PhoneLink.shared.news.body))
        Buzz.go.play()
        listen()
        Task {
            await Vitals.shared.ask()
            guard phase == .lifting else { return }
            Vitals.shared.warm(.traditionalStrengthTraining, indoors: true)
            Vitals.shared.begin(at: new.session.start)
        }
    }

    /// Picks a session back up after the app was closed in the middle of it.
    func recover(_ old: Recording, withHealth: Bool) {
        guard phase == .idle, let kept = old.about.gym else { return }
        (recording, flow, phase, board) = (old, kept, .lifting, old.about.board ?? Board(body: PhoneLink.shared.news.body))
        listen()
        if !withHealth {
            Vitals.shared.warm(.traditionalStrengthTraining, indoors: true)
            Vitals.shared.begin(at: .now)
        }
        watchRest()
    }

    /// Your heart rate, unless the last reading is an old one.
    func rate(at now: Date) -> Double? { beat.flatMap { now.timeIntervalSince1970 - $0.time < 30 ? $0.rate : nil } }

    // MARK: Sets

    /// Does something to the session and writes it down.
    func change(_ how: (inout GymFlow) -> Void) {
        guard phase == .lifting, var f = flow else { return }
        how(&f)
        guard f != flow else { return }
        let isNewRest = f.rest != flow?.rest
        flow = f
        recording?.keep { $0.gym = f; $0.board = board }
        if isNewRest { watchRest() }
    }

    func done() {
        guard let old = flow, let lift = old.lift else { return }
        if let holding { change { $0.turn(seconds: max(1, Date.now.timeIntervalSince(holding).rounded())) } }
        stopHolding()
        let isNew = lift.done == nil
        change { $0.done() }
        guard isNew else { Buzz.stop.play(); return }
        if let best = flow?.bests.first(where: { $0.lift.id == lift.id }) { celebrate(best) } else { Buzz.stop.play() }
        before = old
        forget?.cancel()
        forget = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { before = nil } }
    }

    func undo() {
        guard let old = before else { return }
        change { $0 = old }
        before = nil
        hideFlash()
    }

    private func celebrate(_ best: GymFlow.Best) {
        flash = best
        Buzz.done.play()
        flashing?.cancel()
        flashing = Task { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { flash = nil } }
    }
    func hideFlash() { flashing?.cancel(); flash = nil }

    /// Starts the clock on a plank. It taps when you've held it as long as you meant to, and runs on until you stop.
    func startHolding() {
        guard let goal = flow?.lift?.seconds, holding == nil else { return }
        holding = .now
        Buzz.go.play()
        hold = Task { try? await Task.sleep(for: .seconds(goal)); if !Task.isCancelled { Buzz.done.play() } }
    }

    /// How many more would have gone, for the set that was just done.
    func left(_ n: Int) { change { $0.left(n) }; Buzz.tick.play() }

    func restLonger() { change { $0.restLonger(15) } }
    func endRest() { change { $0.endRest() } }

    /// Leaves the clock behind when the set on screen changes.
    func stopHolding() { hold?.cancel(); holding = nil }

    private func watchRest() {
        alarm?.cancel()
        guard let rest = flow?.rest else { return }
        alarm = Task {
            try? await Task.sleep(for: .seconds(max(0, rest.end.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            // Long over means the watch was asleep, and a tap now would only confuse.
            if rest.end.timeIntervalSinceNow > -20 { Buzz.rested.play() }
            change { $0.endRest() }
        }
    }

    // MARK: Ending

    func end() {
        guard phase == .lifting, let recording else { return }
        guard let flow, flow.hasDone else { delete(); return }
        let end = Date.now
        stop()
        recording.keep { $0.ended = end; $0.board = board }
        phase = .asking
        Vitals.shared.stop(at: end)
        giveUp = Task { try? await Task.sleep(for: .seconds(240)); if !Task.isCancelled { save(effort: nil) } }
    }

    func save(effort: Double?) {
        guard phase == .asking, let recording, let ended = recording.about.ended else { return }
        giveUp?.cancel()
        recording.finish(effort: effort)
        (summary, summaryBests, summaryBefore, phase) = (recording.about.session, flow?.bests ?? [], flow?.volumeBefore, .over)
        Buzz.done.play()
        PhoneLink.shared.send()
        self.recording = nil
        if let summary { Task { await Vitals.shared.save(summary.id, start: summary.start, end: ended, effort: effort) } }
    }

    func delete() {
        guard phase == .lifting else { return }
        stop()
        Vitals.shared.discard()
        recording?.delete()
        (recording, flow, phase) = (nil, nil, .idle)
    }

    func close() { if phase == .over { (summary, flow, phase) = (nil, nil, .idle) } }

    // MARK: Inside

    private func stop() {
        for task in [alarm, hold, forget, flashing] { task?.cancel() }
        (before, holding, beat, flash) = (nil, nil, nil, nil)
    }

    private func listen() {
        Vitals.shared.ears = .init(beat: { [weak self] in self?.beat = $0; self?.note { [rate = $0.rate] in $0.rate = rate } }, form: { [weak self] form in if let e = form.energy { self?.note { $0.energy = e } } })
    }

    /// Adds what a sensor just said to the numbers.
    private func note(_ what: (inout Moment) -> Void) {
        guard phase == .lifting, let start = flow?.session.start else { return }
        var m = board.now
        m.clock = max(m.clock, Date.now.timeIntervalSince(start))
        what(&m)
        board.add(m)
    }
}
