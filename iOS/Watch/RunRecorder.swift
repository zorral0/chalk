import ChalkCore
import CoreLocation
import CoreMotion
import WatchKit

/// Records a run on the watch by itself. GPS, heart rate and steps each come and go on their own, and the clock runs on without them.
@MainActor @Observable final class RunRecorder: NSObject {
    static let shared = RunRecorder()

    enum Phase { case idle, ready, running, paused, correcting, asking, over }
    enum Signal { case finding, good, lost, off }

    private(set) var phase = Phase.idle
    private(set) var signal = Signal.finding
    private(set) var plan = RunPlan()
    private(set) var name = ""
    /// Seconds to go, and none while it's still finding GPS. Nil while a permission is being asked for.
    private(set) var count: Int?
    private(set) var distance = 0.0
    /// Every number there is.
    private(set) var board = Board()
    private(set) var splits = SplitClock(unit: Show.unit)
    private(set) var coach: Coach?
    /// The stretch you're on, if you're on one.
    private(set) var stretch: Follower?
    /// It paused by itself and carries on by itself too.
    private(set) var pausedItself = false
    /// Something shown over everything for a few seconds.
    private(set) var flash: RunFlash?
    private(set) var summary: RunSummary?
    private(set) var problem: String?
    /// Where you've been.
    private(set) var path: [Place] = []
    private(set) var here: Place?

    /// Made only once it's needed, after `learn`.
    @ObservationIgnored private lazy var manager: CLLocationManager = {
        let new = CLLocationManager()
        new.delegate = self
        new.desiredAccuracy = kCLLocationAccuracyBest
        new.activityType = .fitness
        return new
    }()
    /// What watchOS last said about location. Never read from the manager here, since that can freeze the screen.
    @ObservationIgnored private var allowed: CLAuthorizationStatus?
    @ObservationIgnored private var hasNoBarometer = false
    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private let pedometer = CMPedometer()
    @ObservationIgnored private var recording: Recording?
    @ObservationIgnored private var live = LiveTrack()
    @ObservationIgnored private var hills = LiveClimb()
    @ObservationIgnored private var stepPace = StepPace()
    @ObservationIgnored private var ending = LastSeconds()
    @ObservationIgnored private var still = Still()
    @ObservationIgnored private var watchdog = Watchdog()
    @ObservationIgnored private var followers: [Follower] = []
    @ObservationIgnored private var reached = false
    /// Moving time on the run, which leaves out red lights when there's GPS.
    @ObservationIgnored private var moving = 0.0
    @ObservationIgnored private var pace: Double?
    @ObservationIgnored private var height: Double?
    @ObservationIgnored private var rate: Double?
    @ObservationIgnored private var form = Run.Form()
    @ObservationIgnored private var cadence: Double?
    @ObservationIgnored private(set) var start = Date.now
    @ObservationIgnored private var pauses: [Span] = []
    @ObservationIgnored private var pausedAt: Date?
    @ObservationIgnored private var lastFix = Date.distantPast
    @ObservationIgnored private var lastBeat = Date.distantPast
    @ObservationIgnored private var lastForm = Date.distantPast
    @ObservationIgnored private var lastStep = Date.distantPast
    @ObservationIgnored private var lastSave = Date.distantPast
    /// The barometer's reading, and what to add to it to get a height above the sea.
    @ObservationIgnored private var pressed: Double?
    @ObservationIgnored private var sea: Double?
    /// Steps from the watch's own counter: before the last pause, and since.
    @ObservationIgnored private var walked: (before: Double, since: Double) = (0, 0)
    @ObservationIgnored private var healthSteps: Double?
    /// Meters from before a crash that Apple Health's new count doesn't know about.
    @ObservationIgnored private var healthBefore = 0.0
    /// Without GPS, distance comes from your steps.
    @ObservationIgnored private var usesSteps = false
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var giveUp: Task<Void, Never>?
    @ObservationIgnored private var warming: Task<Void, Never>?

    override private init() { super.init() }

    private var setup: Setup { PhoneLink.shared.setup }
    var isIndoor: Bool { plan.isIndoor }
    /// Time on the clock, pauses left out.
    func clock(at now: Date) -> TimeInterval { max(0, (pausedAt ?? now).timeIntervalSince(start) - pauses.reduce(0) { $0 + $1.length }) }
    var splitNow: (distance: Double, time: TimeInterval) { splits.now(distance: distance, moving: moving) }
    private var steps: Double { healthSteps.map { $0 + healthBefore } ?? walked.before + walked.since }

    // MARK: Starting

    /// Turns GPS on while you're choosing, so it's there by the time you press start. It goes off again after a few minutes.
    func warmUp() {
        guard phase == .idle, warming == nil else { return }
        warming = Task {
            await learn()
            guard !Task.isCancelled, phase == .idle, allowed == .authorizedWhenInUse || allowed == .authorizedAlways else { warming = nil; return }
            manager.startUpdatingLocation()
            try? await Task.sleep(for: .seconds(240))
            if !Task.isCancelled { coolDown() }
        }
    }

    func coolDown() {
        warming?.cancel()
        guard warming != nil else { return }
        warming = nil
        if phase == .idle { manager.stopUpdatingLocation(); signal = .finding }
    }

    /// Waits for GPS, counts down and goes.
    func getReady(_ plan: RunPlan) {
        guard phase == .idle else { return }
        warming?.cancel()
        warming = nil
        let found = lastFix, isWarm = found.timeIntervalSinceNow > -6
        clear()
        (phase, self.plan, name, coach, problem) = (.ready, plan, plan.name, plan.workout.map(Coach.init), nil)
        if isWarm { (signal, lastFix) = (.good, found) }
        let indoors = plan.isIndoor
        ticker = Task {
            if !indoors {
                await learn()
                guard !Task.isCancelled else { return }
                if allowed == .notDetermined { manager.requestWhenInUseAuthorization() }
                manager.startUpdatingLocation()
            }
            await Vitals.shared.ask()
            while !Task.isCancelled, !indoors, allowed == .notDetermined { try? await Task.sleep(for: .milliseconds(300)); await learn() }
            if await Aside.ask({ CMPedometer.authorizationStatus() == .notDetermined && CMPedometer.isStepCountingAvailable() }), !Task.isCancelled {
                // Asked now, or the question covers the first seconds of the run. It waits for an answer, but not forever.
                pedometer.queryPedometerData(from: .now.addingTimeInterval(-60), to: .now) { _, _ in }
                let patience = Date.now.addingTimeInterval(30)
                while !Task.isCancelled, Date.now < patience, await Aside.ask({ CMPedometer.authorizationStatus() == .notDetermined }) { try? await Task.sleep(for: .milliseconds(300)) }
            }
            guard !Task.isCancelled else { return }
            Vitals.shared.warm(.running, indoors: indoors)
            count = 0
            // Without GPS the start of the run would be missing, so it's worth a wait. Start Now skips it.
            let patience = Date.now.addingTimeInterval(30)
            while !Task.isCancelled, !indoors, signal == .finding, Date.now < patience { try? await Task.sleep(for: .milliseconds(200)) }
            for n in stride(from: setup.countdown, to: 0, by: -1) where !Task.isCancelled {
                count = n
                if n <= 3 { Buzz.tick.play() }
                try? await Task.sleep(for: .seconds(1))
            }
            if !Task.isCancelled { go() }
        }
    }

    func cancel() {
        guard phase == .ready else { return }
        Vitals.shared.discard()
        rest()
        phase = .idle
    }

    func go() {
        guard phase == .ready else { return }
        ticker?.cancel()
        (start, usesSteps) = (.now, isIndoor || signal == .off)
        let run = Run(name: name.isEmpty ? Run.usualName(at: start) : name, start: start, source: .watch, isIndoor: isIndoor)
        do { recording = try Recording(.init(run: run, coach: coach, plan: plan, usesSteps: usesSteps), id: run.id) } catch {
            cancel()
            problem = "The run couldn’t start. Check that the watch has free space, then try again."
            return
        }
        name = run.name
        phase = .running
        listen()
        // Does nothing if the countdown got this far by itself.
        Vitals.shared.warm(.running, indoors: isIndoor)
        Vitals.shared.begin(at: start)
        startSensors()
        Buzz.go.play()
        if let step = coach?.step { show(.step(step), 4); Speaker.shared.say(step.spoken) }
    }

    /// Picks a run back up after the app was closed in the middle of it.
    func recover(_ old: Recording, withHealth: Bool) {
        guard phase == .idle, let run = old.about.run else { return }
        coolDown()
        clear()
        (recording, start, pauses, name, coach) = (old, run.start, run.pauses, run.name, old.about.coach)
        plan = old.about.plan ?? RunPlan(isIndoor: run.isIndoor)
        if let kept = old.about.board { board = kept }
        // Already there before it closed, so there's no cheering twice.
        reached = isThere(board.now.clock) || board.now.distance >= plan.distance ?? .infinity
        pausedAt = old.about.pausedAt.map(Date.init(timeIntervalSince1970:))
        usesSteps = old.about.usesSteps
        walked.before = old.about.steps
        if usesSteps {
            (distance, moving) = (old.about.steps, clock(at: .now))
            // Counted quietly, or it would tap for every split already run.
            _ = splits.move(distance: distance, moving: moving)
        } else {
            let fixes = old.fixes, track = Track(fixes, pauses: pauses)
            live = LiveTrack(fixes, pauses: pauses)
            (distance, moving) = (live.distance, live.moving)
            splits = SplitClock(unit: splits.unit, track: track)
            for f in fixes { if let h = f.altitude { hills.add(h) }; walk(to: Place(f.latitude, f.longitude)) }
            // The barometer starts again from nothing, so the height carries on from the last one written down.
            sea = fixes.last?.altitude
        }
        phase = pausedAt == nil ? .running : .paused
        listen()
        if !withHealth {
            healthBefore = old.about.steps
            Vitals.shared.warm(.running, indoors: isIndoor)
            Vitals.shared.begin(at: .now)
            if pausedAt != nil { Vitals.shared.pause() }
        }
        Task { await learn() }
        startSensors()
    }

    // MARK: While it's going

    func togglePause() { if phase == .running { pause() } else if phase == .paused { resume() } }

    /// - Parameters: told when it came from outside the app, and the moment you stopped when it noticed by itself.
    private func pause(told: Bool = false, since: Date? = nil) {
        guard phase == .running else { return }
        (phase, pausedItself, pausedAt, pace, flash) = (.paused, since != nil, since ?? .now, nil, nil)
        walked = (walked.before + walked.since, 0)
        pedometer.stopUpdates()
        recording?.keep { $0.pausedAt = pausedAt?.timeIntervalSince1970; note(&$0) }
        if !told { Vitals.shared.pause() }
        Buzz.stop.play()
    }

    private func resume(told: Bool = false) {
        guard phase == .paused, let from = pausedAt else { return }
        pauses.append(Span(from.timeIntervalSince1970, Date.now.timeIntervalSince1970))
        (phase, pausedAt, pausedItself) = (.running, nil, false)
        still.reset()
        countSteps()
        recording?.keep { $0.pausedAt = nil; $0.run?.pauses = pauses }
        if !told { Vitals.shared.resume() }
        Buzz.go.play()
    }

    /// Ends this lap and starts the next one.
    func lap() {
        // A double tap can arrive twice, and nobody runs a lap in three seconds.
        guard phase == .running, board.lapNow.time >= 3 else { return }
        look(.now)
        let before = board.lapBefore, done = board.lap()
        mark()
        Buzz.lap.play()
        show(.lap(done, before: before), 8)
        if let pace = done.pace { Speaker.shared.say("Lap \(done.number). \(Speaker.time(done.time)), at \(Speaker.time(pace * Show.unit)) a \(Show.metric ? "kilometer" : "mile").") }
    }

    /// What tapping twice or pinching does. In a workout, a lap is the next step.
    func touch(_ touch: Setup.Touch) {
        switch touch {
        case .lap: if let coach, !coach.isOver { nextStep() } else { lap() }
        case .pause: togglePause()
        case .page, .nothing: break
        }
    }

    func hideFlash() { flash = nil }

    /// On to the next part of the workout, for a step with no length or one you've had enough of.
    func nextStep() {
        guard phase == .running, var c = coach, !c.isOver else { return }
        look(.now)
        c.skip(distance: distance, time: clock(at: .now))
        begin(c)
    }

    // MARK: Ending

    func end() {
        guard phase == .running || phase == .paused, let recording else { return }
        let end = pausedAt ?? .now
        // GPS that never came leaves the steps to go by.
        if !usesSteps, distance == 0 { (usesSteps, distance) = (true, steps) }
        if phase == .running { look(end) }
        rest()
        recording.keep { note(&$0); $0.ended = end; $0.pausedAt = nil; $0.coach = nil }
        phase = usesSteps ? .correcting : .asking
        Vitals.shared.stop(at: end)
        Buzz.stop.play()
        waitForAnswer()
    }

    /// What the treadmill said.
    func correct(_ meters: Double) {
        guard phase == .correcting else { return }
        distance = meters
        phase = .asking
        waitForAnswer()
    }

    func save(effort: Double?) {
        guard phase == .asking || phase == .correcting, let recording, let ended = recording.about.ended else { return }
        giveUp?.cancel()
        summary = RunSummary(name: name, isIndoor: isIndoor, distance: distance, board: board, splits: splits, plan: plan)
        recording.finish(effort: effort, distance: usesSteps ? distance : nil)
        phase = .over
        Buzz.done.play()
        PhoneLink.shared.send()
        guard let run = recording.about.run else { return }
        self.recording = nil
        Task {
            let fixes = await Task.detached { recording.fixes }.value
            if let first = summary {
                let marks = PhoneLink.shared.news.marks
                let whole = await Task.detached { var s = first; s.finish(run, fixes: fixes, beats: recording.beats, marks: marks); return s }.value
                if phase == .over { summary = whole }
            }
            await Vitals.shared.save(run.id, start: run.start, end: ended, route: fixes, effort: effort)
        }
    }

    /// For a run started by mistake.
    func delete() {
        guard [.running, .paused].contains(phase) else { return }
        rest()
        Vitals.shared.discard()
        recording?.delete()
        recording = nil
        phase = .idle
    }

    func close() { if phase == .over { clear(); phase = .idle } }

    // MARK: Inside

    private func clear() {
        (distance, moving, pace, height, rate, form, cadence) = (0, 0, nil, nil, nil, Run.Form(), nil)
        (coach, stretch, flash, summary, count, pausedAt) = (nil, nil, nil, nil, nil, nil)
        (pressed, sea, healthSteps, walked) = (nil, nil, nil, (0, 0))
        (live, hills, stepPace, ending, still, watchdog) = (LiveTrack(), LiveClimb(), StepPace(), LastSeconds(), Still(), Watchdog())
        (board, splits) = (Board(body: PhoneLink.shared.news.body), SplitClock(unit: setup.splitEvery ?? Show.unit))
        followers = PhoneLink.shared.news.timed.map { Follower($0.stretch, best: $0.best) }
        (path, here, plan, usesSteps, healthBefore, reached, pausedItself) = ([], nil, RunPlan(), false, 0, false, false)
        (pauses, signal, lastFix, lastBeat, lastSave, lastForm, lastStep) = ([], .finding, .distantPast, .distantPast, .distantPast, .distantPast, .distantPast)
    }

    /// Turns the sensors off.
    private func rest() {
        ticker?.cancel()
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        altimeter.stopRelativeAltitudeUpdates()
        pedometer.stopUpdates()
        (pace, rate, flash, stretch) = (nil, nil, nil, nil)
    }

    private func listen() {
        Vitals.shared.ears = .init(
            beat: { [weak self] in self?.add($0) },
            steps: { [weak self] in self?.healthSteps = $0 },
            form: { [weak self] in self?.add($0) },
            paused: { [weak self] in if $0 { self?.pause(told: true) } else { self?.resume(told: true) } },
            toggle: { [weak self] in self?.togglePause() })
    }

    private func startSensors() {
        if !isIndoor {
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
            Task { hasNoBarometer = await Aside.ask { !CMAltimeter.isRelativeAltitudeAvailable() || CMAltimeter.authorizationStatus() == .denied } }
            if CMAltimeter.isRelativeAltitudeAvailable() {
                altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                    guard let meters = data?.relativeAltitude.doubleValue else { return }
                    MainActor.assumeIsolated { self?.pressed = meters }
                }
            }
        }
        if phase == .running { countSteps() }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick(.now)
                // On the second, so the taps and the clock on screen agree.
                let part = self.map { Date.now.timeIntervalSince($0.start).truncatingRemainder(dividingBy: 1) } ?? 0
                try? await Task.sleep(for: .seconds(1.02 - max(0, part)))
            }
        }
    }

    private func countSteps() {
        guard CMPedometer.isDistanceAvailable() else { return }
        pedometer.startUpdates(from: .now) { [weak self] data, _ in
            let meters = data?.distance?.doubleValue, turn = data?.currentCadence?.doubleValue
            Task { @MainActor in
                guard let self else { return }
                if let meters { self.walked.since = meters }
                if let turn, turn > 0.5 { (self.cadence, self.lastStep) = (turn * 60, .now) }
            }
        }
    }

    /// Once a second: what depends on the clock and not on a sensor.
    private func tick(_ now: Date) {
        if let flash, now >= flash.until { self.flash = nil }
        guard phase == .running else { return }
        if signal == .good, !usesSteps, now.timeIntervalSince(lastFix) > 10 { (signal, pace) = (.lost, nil) }
        if usesSteps {
            // Apple Health's count is the better one when there is one. Neither goes backward.
            let meters = max(distance, steps), time = clock(at: now)
            stepPace.add(meters, at: time)
            pace = stepPace.pace(at: time)
            move(to: meters, moving: time)
        }
        look(now)
        let time = clock(at: now)
        if var c = coach, !c.isOver {
            if c.update(distance: distance, time: time) { begin(c) } else {
                let left: TimeInterval? = switch c.left(distance: distance, time: time)?.goal {
                case .time(let t): t
                case .distance(let d): pace.map { d * $0 }
                default: nil
                }
                if ending.look(left) { Buzz.tick.play() }
            }
        }
        if !reached, isThere(time) {
            reached = true
            plan.lead = plan.chase.map { $0.lead(distance: $0.distance, time: $0.isEven ? time : moving).seconds }
            recording?.keep { $0.plan = plan }
            Buzz.done.play()
            show(.goal(lead: plan.lead), 8)
            Speaker.shared.say("You’re there. Well run.")
        }
        if let bark = watchdog.look(setup.alerts, clock: time, distance: distance, rate: board.now.rate, pace: board.pace(last: 200)), !isShowingStep {
            Buzz.alert.play()
            show(.alert(bark), 5)
        }
        if now.timeIntervalSince(lastSave) > 15 {
            lastSave = now
            recording?.keep { note(&$0) }
        }
    }

    private var isShowingStep: Bool { if case .step = flash?.what { true } else { false } }

    /// Whether you've done what you set out to.
    private func isThere(_ time: TimeInterval) -> Bool {
        switch plan.goal {
        case .distance(let d): distance >= d
        case .time(let t): time >= t
        default: plan.chase.map { distance >= $0.distance } ?? false
        }
    }

    /// Writes down where every number stands. What a sensor said a while ago isn't true anymore, so it's left out.
    private func look(_ now: Date) {
        if now.timeIntervalSince(lastBeat) > 20 { rate = nil }
        if now.timeIntervalSince(lastForm) > 20 { form = Run.Form(energy: form.energy) }
        if now.timeIntervalSince(lastStep) > 12 { cadence = nil }
        var m = Moment()
        (m.clock, m.moving, m.distance, m.climb, m.altitude) = (clock(at: now), moving, distance, hills.meters, height)
        (m.pace, m.rate, m.cadence, m.power) = (pace, rate, cadence, form.power)
        (m.contact, m.bounce, m.energy) = (form.contact, form.bounce, form.energy)
        m.stride = form.stride ?? pace.flatMap { p in cadence.map { 60 / p / $0 } }
        board.add(m)
    }

    private func show(_ what: RunFlash.What, _ seconds: Double) { flash = .init(what: what, until: .now.addingTimeInterval(seconds)) }

    /// What it takes to carry on after a crash, or to close the run if it can't.
    private func note(_ about: inout Recording.About) {
        about.usesSteps = usesSteps || distance == 0
        about.steps = usesSteps ? distance : steps
        (about.coach, about.board) = (coach, board)
    }

    /// A new step. It's marked like a lap, so the phone can show each one afterwards.
    private func begin(_ new: Coach) {
        coach = new
        ending = LastSeconds()
        board.lap()
        mark()
        show(new.step.map(RunFlash.What.step) ?? .workoutDone, 5)
        Speaker.shared.say(new.step?.spoken ?? "Workout done. Well run.")
        switch new.step?.kind { case .work: Buzz.go.play(); case nil: Buzz.done.play(); default: Buzz.ease.play() }
    }

    private func mark() { recording?.keep { $0.run?.laps.append(Date.now.timeIntervalSince1970); $0.coach = coach; $0.board = board } }

    private func move(to meters: Double, moving seconds: TimeInterval) {
        (distance, moving) = (meters, seconds)
        guard splits.move(distance: meters, moving: seconds), let time = splits.done.last else { return }
        Buzz.split.play()
        let n = splits.done.count, far = splits.unit * Double(n)
        Speaker.shared.say("\(Show.number(far / Show.unit, far.truncatingRemainder(dividingBy: Show.unit) == 0 ? 0 : 1)) \(Show.metric ? "kilometers" : "miles"). Last one, \(Speaker.time(time)).\(rate.map { " Heart rate \(Int($0.rounded()))." } ?? "")")
        // A new step or a stretch matters more than a split that lands on the same moment.
        switch flash?.what { case .step, .stretchDone, .goal: return; default: break }
        show(.split(n, every: splits.unit, time: time, before: splits.done.dropLast().last), 7)
    }

    private func add(_ beat: Beat) {
        guard phase == .running else { return }
        (rate, lastBeat) = (beat.rate, .now)
        recording?.add(beat)
    }

    private func add(_ new: Run.Form) {
        if let e = new.energy { form.energy = e }
        guard phase == .running, new.power != nil || new.stride != nil || new.contact != nil || new.bounce != nil else { return }
        form = Run.Form(power: new.power ?? form.power, stride: new.stride ?? form.stride, contact: new.contact ?? form.contact, bounce: new.bounce ?? form.bounce, energy: form.energy)
        lastForm = .now
    }

    private func add(_ l: CLLocation) {
        guard l.horizontalAccuracy >= 0, l.timestamp.timeIntervalSinceNow > -10 else { return }
        // Worse than this doesn't count toward distance, so it doesn't count as having GPS either.
        if l.horizontalAccuracy <= 35 { (signal, lastFix) = (.good, .now) }
        guard phase == .running || pausedItself, !usesSteps, l.timestamp > start else { return }
        let place = Place(l.coordinate.latitude, l.coordinate.longitude), time = l.timestamp.timeIntervalSince1970
        if setup.pausesItself, l.horizontalAccuracy <= 35, let change = still.look(speed: l.speed, place: place, time: time) {
            switch change {
            case .stopped(let at): if phase == .running { pause(since: max(start, Date(timeIntervalSince1970: at))) }
            case .moving: if pausedItself { resume() }
            }
        }
        guard phase == .running else { return }
        let fix = Fix(time: time, latitude: place.latitude, longitude: place.longitude, altitude: height(l), accuracy: l.horizontalAccuracy)
        recording?.add(fix)
        live.add(fix, pauses: pauses)
        pace = live.pace
        if let h = fix.altitude { hills.add(h); height = h }
        if l.horizontalAccuracy <= 35 { walk(to: place); follow(place, time) }
        move(to: live.distance, moving: live.moving)
    }

    /// The line on the map. A few hundred points are plenty for a screen this size.
    private func walk(to place: Place) {
        here = place
        guard path.last.map({ $0.meters(to: place) >= (path.count > 200 ? 25 : 8) }) ?? true else { return }
        path.append(place)
        if path.count > 500 { path = path.enumerated().filter { $0.offset % 2 == 0 || $0.offset == path.count - 1 }.map(\.element) }
    }

    /// Looks whether you're on one of your stretches, and how you're doing on it.
    private func follow(_ place: Place, _ time: TimeInterval) {
        for i in followers.indices {
            let news = followers[i].move(to: place, distance: live.distance, time: time)
            switch news {
            case .began?:
                Buzz.go.play()
                show(.stretch(followers[i].stretch, best: followers[i].best?.time), 5)
                Speaker.shared.say("\(followers[i].stretch.name) starts.")
            case .finished(let pass)?:
                let best = followers[i].best?.time, isBest = best.map { pass.time < $0 } ?? true
                (isBest ? Buzz.done : Buzz.split).play()
                show(.stretchDone(followers[i].stretch.name, time: pass.time, best: best), 10)
                Speaker.shared.say("\(followers[i].stretch.name), \(Speaker.time(pass.time)).\(isBest && best != nil ? " Your best yet." : "")")
                if isBest { followers[i].best = pass }
            case .left?, nil: break
            }
        }
        // On two at once, the one that ends first is the one to watch.
        stretch = followers.filter { $0.step != nil }.min { ($0.left ?? 0) < ($1.left ?? 0) }
    }

    /// GPS says how high you are to within a house or so, and the barometer says how that changes to within a step.
    /// So GPS gives the starting height and the barometer does the rest.
    private func height(_ l: CLLocation) -> Double? {
        let gps = l.verticalAccuracy > 0 && l.verticalAccuracy < 25 ? l.altitude : nil
        if hasNoBarometer { return gps }
        guard let pressed else { return nil }
        if sea == nil, let gps { sea = gps - pressed }
        return sea.map { $0 + pressed }
    }

    private func learn() async {
        let new = await Aside.ask { CLLocationManager().authorizationStatus }
        allowed = new
        if new == .denied || new == .restricted { signal = .off } else if signal == .off { signal = .finding }
    }

    /// With no answer for a few minutes, it's saved without one.
    private func waitForAnswer() {
        giveUp?.cancel()
        giveUp = Task { try? await Task.sleep(for: .seconds(240)); if !Task.isCancelled { save(effort: nil) } }
    }
}

extension RunRecorder: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { MainActor.assumeIsolated { locations.forEach(add) } }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { Task { @MainActor in await self.learn() } }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

extension Step {
    var spoken: String {
        let far = switch goal {
        case .distance(let d): d < 1000 || !d.truncatingRemainder(dividingBy: 1000).isZero ? "\(Int(d)) meters" : Show.count(Int(d / 1000), "kilometer")
        case .time(let t): Speaker.time(t)
        case .open: "as long as you like"
        }
        return "\(kind.name). \(far)\(kind == .work ? pace.map { ", at \(Speaker.time(($0.lowerBound + $0.upperBound) / 2 * Show.unit)) a \(Show.metric ? "kilometer" : "mile")" } ?? "" : "")."
    }
}
