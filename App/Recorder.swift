import ChalkCore
import CoreLocation
import CoreMotion
import SwiftUI
import UIKit

/// Records a run on the phone. Every reading goes straight to disk, so a flat battery or a crash loses nothing.
@MainActor @Observable final class Recorder: NSObject {
    enum Phase { case idle, recording, paused }
    enum Signal { case finding, good, lost, off }

    /// Something worth a big line for a few seconds: a finished kilometer, or the next part of a workout.
    struct Flash: Equatable { var title: String; var detail: String; var until: Date }

    @ObservationIgnored weak var model: AppModel?
    private(set) var phase = Phase.idle
    private(set) var signal = Signal.finding
    private(set) var path: [Place] = []
    /// Where you are while getting ready, so the map can show it.
    private(set) var here: Place?
    private(set) var distance = 0.0
    private(set) var moving = 0.0
    private(set) var climb = 0.0
    private(set) var pace: Double?
    private(set) var rate: Double?
    private(set) var splits = SplitClock(unit: Show.unit)
    private(set) var coach: Coach?
    private(set) var laps = 0
    private(set) var start = Date.now
    private(set) var flash: Flash?
    private(set) var isSaving = false
    /// Chosen before the start.
    var workout: Workout?
    var indoor = false

    let strap = Strap()

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private let pedometer = CMPedometer()
    @ObservationIgnored private var background: CLBackgroundActivitySession?
    /// iOS only reopens an app it closed in the background if it was reading these. The readings themselves come from `manager`.
    @ObservationIgnored private var lifeline: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var tape: Tape?
    @ObservationIgnored private var live = LiveTrack()
    @ObservationIgnored private var hills = LiveClimb()
    @ObservationIgnored private var stepPace = StepPace()
    @ObservationIgnored private var ending = LastSeconds()
    @ObservationIgnored private var pauses: [Span] = []
    @ObservationIgnored private(set) var pausedAt: Date?
    @ObservationIgnored private var pressed: Double?
    @ObservationIgnored private var sea: Double?
    /// Meters from your steps, before the last pause and since.
    @ObservationIgnored private var walked: (before: Double, since: Double) = (0, 0)
    @ObservationIgnored private var lastFix = Date.distantPast
    @ObservationIgnored private var lastBeat = Date.distantPast
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var lastSign = Date.distantPast
    /// Start was pressed and iOS is asking about location, so go as soon as it's allowed.
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var warm = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        strap.heard = { [weak self] in self?.add(rate: $0) }
        lookAtPermission()
    }

    /// Time on the clock, pauses left out.
    func clock(at now: Date) -> TimeInterval { max(0, (pausedAt ?? now).timeIntervalSince(start) - pauses.reduce(0) { $0 + $1.length }) }
    var splitNow: (distance: Double, time: TimeInterval) { splits.now(distance: distance, moving: moving) }
    var isPrecise: Bool { manager.accuracyAuthorization == .fullAccuracy }
    private var allowed: Bool { [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) }

    // MARK: Before

    /// Wakes the GPS while you're looking at the start, so the run doesn't begin with a guess.
    func getReady() {
        guard phase == .idle else { return }
        warm = true
        strap.connect()
        guard !indoor else { askForMotion(); return }
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        lookAtPermission()
        if allowed { manager.startUpdatingLocation(); askForMotion(); Notes.ask() }
    }

    /// Asked before you set off, or iOS puts the question over the first seconds of the run.
    private func askForMotion() {
        guard CMPedometer.authorizationStatus() == .notDetermined, CMPedometer.isStepCountingAvailable() else { return }
        pedometer.queryPedometerData(from: .now.addingTimeInterval(-60), to: .now) { _, _ in }
    }

    func standDown() {
        guard phase == .idle, warm else { return }
        warm = false
        here = nil
        manager.stopUpdatingLocation()
        strap.disconnect()
        (signal, rate) = (.finding, nil)
        lookAtPermission()
    }

    // MARK: Going

    func begin() {
        guard phase == .idle, let model else { return }
        guard indoor || allowed else { wanted = true; manager.requestWhenInUseAuthorization(); return }
        clear()
        start = .now
        coach = workout.map(Coach.init)
        let run = Run(name: workout?.name ?? Run.usualName(at: start), start: start, source: model.isSample ? .sample : .phone, isIndoor: indoor)
        do { tape = try Tape(.init(run: run, coach: coach)) } catch {
            model.problem = "The run couldn’t start. Check that the phone has free space, then try again."
            return
        }
        workout = nil
        go()
        Voice.shared.isOn = model.you.speaks
        if let step = coach?.step { announce(step) }
    }

    private func go() {
        phase = .recording
        pausedAt = nil
        strap.connect()
        if !indoor {
            if background == nil { background = CLBackgroundActivitySession() }
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
            lifeline = Task { do { for try await _ in CLLocationUpdate.liveUpdates(.fitness) { if Task.isCancelled { break } } } catch {} }
            if CMAltimeter.isRelativeAltitudeAvailable() {
                altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                    guard let meters = data?.relativeAltitude.doubleValue else { return }
                    MainActor.assumeIsolated { self?.pressed = meters }
                }
            }
        }
        if indoor, CMPedometer.isDistanceAvailable() {
            pedometer.startUpdates(from: .now) { [weak self] data, _ in
                guard let meters = data?.distance?.doubleValue else { return }
                Task { @MainActor in self?.walked.since = meters }
            }
        }
        lastSign = .now
        Notes.expect(minutes: 10)
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick(.now)
                let part = self.map { Date.now.timeIntervalSince($0.start).truncatingRemainder(dividingBy: 1) } ?? 0
                try? await Task.sleep(for: .seconds(1.02 - max(0, part)))
            }
        }
        LiveNow.shared.show(run: self)
    }

    func pause() {
        guard phase == .recording else { return }
        (phase, pausedAt, pace, flash) = (.paused, .now, nil, nil)
        stopSensors()
        tape?.keep { $0.pausedAt = pausedAt; note(&$0) }
        LiveNow.shared.show(run: self)
    }

    func resume() {
        guard phase == .paused else { return }
        guard indoor || allowed else { wanted = true; manager.requestWhenInUseAuthorization(); return }
        if let from = pausedAt { pauses.append(Span(from.timeIntervalSince1970, Date.now.timeIntervalSince1970)) }
        tape?.keep { $0.pausedAt = nil; $0.run.pauses = pauses }
        // The pressure sensor starts again from nothing, so the height carries on from the last one.
        if let sea, let pressed { (self.sea, self.pressed) = (sea + pressed, nil) }
        go()
    }

    func lap() {
        guard phase == .recording else { return }
        mark()
        flash = Flash(title: "Lap \(laps)", detail: Show.distance(distance), until: .now.addingTimeInterval(3))
    }

    private func mark() {
        tape?.keep { $0.run.laps.append(Date.now.timeIntervalSince1970); $0.coach = coach }
        laps += 1
    }

    /// On to the next part of the workout, for a step with no length or one you've had enough of.
    func nextStep() {
        guard phase == .recording, var c = coach, !c.isOver else { return }
        c.skip(distance: distance, time: clock(at: .now))
        begin(c)
    }

    private func begin(_ new: Coach) {
        coach = new
        ending = LastSeconds()
        mark()
        if let step = new.step { announce(step) } else {
            flash = Flash(title: "Workout done", detail: "Keep going or finish", until: .now.addingTimeInterval(6))
            Voice.shared.say("Workout done. Well run.")
        }
    }

    private func announce(_ step: Step) {
        let pace = step.pace.map { "\(Show.paceOnly($0.lowerBound))–\(Show.pace($0.upperBound))" }
        flash = Flash(title: "\(step.name), \(step.goalWords)", detail: pace ?? "", until: .now.addingTimeInterval(6))
        UINotificationFeedbackGenerator().notificationOccurred(step.kind == .work ? .warning : .success)
        Voice.shared.say(step.spoken)
    }

    /// Meters off the treadmill's own screen.
    func correct(_ meters: Double) { if indoor, phase == .paused { distance = meters; tape?.keep { note(&$0) } } }

    // MARK: Ending

    /// Saves the run and opens it. The recording is only let go of once the run is safely in the log.
    func finish() async {
        guard phase != .idle, !isSaving, let tape, let model else { return }
        if phase == .recording { pause() }
        isSaving = true
        defer { isSaving = false }
        var run = tape.about.run
        run.pauses = pauses
        let end = pausedAt ?? .now
        // GPS that never came leaves the steps to go by.
        if indoor || distance == 0 { run.told = .init(distance: max(distance, walked.before), moving: clock(at: end), elapsed: end.timeIntervalSince(start)) }
        let place = tape.place
        let (fixes, heard) = await Task.detached { (Tape.fixes(place), Tape.beats(place)) }.value
        let beats = heard.count > 30 ? heard : await Health.shared.heartRate(from: start, to: end)
        do { try await model.take(run, fixes: fixes, beats: beats) } catch {
            model.problem = "The run couldn’t be saved, so it’s still here, paused. \(error.localizedDescription)"
            return
        }
        letGo()
        model.card = .run(run.id)
        if !model.isSample, let digest = model.digests[run.id] { Task { await Health.shared.save(run, digest, fixes: fixes, beats: beats) } }
    }

    /// Throws the recording away.
    func discard() {
        letGo()
        if model?.card == .running { model?.card = nil }
    }

    private func letGo() {
        stopSensors()
        background?.invalidate()
        background = nil
        strap.disconnect()
        tape?.delete()
        tape = nil
        clear()
        phase = .idle
        warm = false
        LiveNow.shared.end(run: true)
    }

    private func stopSensors() {
        ticker?.cancel()
        lifeline?.cancel()
        (ticker, lifeline) = (nil, nil)
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        background?.invalidate()
        background = nil
        altimeter.stopRelativeAltitudeUpdates()
        // Only when it was counting: stopping it is enough to make iOS ask about motion.
        if indoor { pedometer.stopUpdates() }
        walked = (walked.before + walked.since, 0)
        Notes.stopExpecting()
    }

    private func clear() {
        (path, distance, moving, climb, pace, rate) = ([], 0, 0, 0, nil, nil)
        (splits, coach, laps, flash, pausedAt, pauses) = (SplitClock(unit: Show.unit), nil, 0, nil, nil, [])
        (live, hills, stepPace, ending) = (LiveTrack(), LiveClimb(), StepPace(), LastSeconds())
        (pressed, sea, walked) = (nil, nil, (0, 0))
        (lastBeat, lastSave) = (.distantPast, .distantPast)
    }

    // MARK: After a crash

    /// Picks up a run that was cut off. One that was paused stays paused.
    func carryOn() {
        guard phase == .idle, let old = Tape.open() else { return }
        clear()
        let about = old.about, fixes = Tape.fixes(old.place)
        tape = old
        (start, pauses, coach, laps, indoor) = (about.run.start, about.run.pauses, about.coach, about.run.laps.count, about.run.isIndoor)
        walked.before = about.steps
        if indoor { (distance, moving) = (about.steps, 0) } else {
            live = LiveTrack(fixes, pauses: pauses)
            (distance, moving) = (live.distance, live.moving)
            splits = SplitClock(unit: Show.unit, track: Track(fixes, pauses: pauses))
            for f in fixes { if let h = f.altitude { hills.add(h) } }
            climb = hills.meters
            sea = fixes.last?.altitude
            for f in fixes { extend(Place(f.latitude, f.longitude)) }
        }
        phase = .paused
        pausedAt = about.pausedAt ?? about.changed
        // The splits already run are counted quietly, or it would call them all out again.
        if indoor { moving = clock(at: .now); _ = splits.move(distance: distance, moving: moving) }
        model?.card = .running
        // Only just cut off, and not on purpose.
        if about.pausedAt == nil, about.changed.timeIntervalSinceNow > -1800, indoor || allowed { resume() }
    }

    // MARK: Readings

    private func tick(_ now: Date) {
        if let flash, now >= flash.until { self.flash = nil }
        guard phase == .recording else { return }
        if signal == .good, !indoor, now.timeIntervalSince(lastFix) > 10 { (signal, pace) = (.lost, nil) }
        if rate != nil, now.timeIntervalSince(lastBeat) > 20 { rate = nil }
        if indoor {
            let meters = max(distance, walked.before + walked.since), time = clock(at: now)
            stepPace.add(meters, at: time)
            pace = stepPace.pace(at: time)
            move(to: meters, moving: time)
        }
        if var c = coach, !c.isOver {
            let time = clock(at: now)
            if c.update(distance: distance, time: time) { begin(c) } else {
                let left: TimeInterval? = switch c.left(distance: distance, time: time)?.goal {
                case .time(let t): t
                case .distance(let d): pace.map { d * $0 }
                default: nil
                }
                if ending.look(left) { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
            }
        }
        if now.timeIntervalSince(lastSave) > 15 { lastSave = now; tape?.keep { note(&$0) } }
        if now.timeIntervalSince(lastSign) > 120, signal == .good || indoor { lastSign = now; Notes.expect(minutes: 10) }
        LiveNow.shared.show(run: self)
    }

    private func note(_ about: inout Tape.About) { about.steps = indoor ? distance : walked.before + walked.since; about.coach = coach }

    private func move(to meters: Double, moving seconds: TimeInterval) {
        (distance, moving) = (meters, seconds)
        guard splits.move(distance: meters, moving: seconds), let time = splits.done.last else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let n = splits.done.count, unit = Show.metric ? "kilometer" : "mile"
        Voice.shared.say("\(n) \(n == 1 ? unit : unit + "s"). Last one, \(Voice.time(time)).\(rate.map { " Heart rate \(Int($0))." } ?? "")")
        // A new step matters more than a split that lands on the same moment.
        if flash == nil || flash!.title.hasPrefix("Lap") { flash = Flash(title: "\(Show.unitName) \(n)", detail: Show.clock(time), until: .now.addingTimeInterval(6)) }
    }

    private func add(rate new: Double) {
        guard new > 25, new < 245 else { return }
        (rate, lastBeat) = (new, .now)
        if phase == .recording { tape?.add(Beat(time: Date.now.timeIntervalSince1970, rate: new)) }
    }

    private func add(_ l: CLLocation) {
        guard l.horizontalAccuracy >= 0, l.timestamp.timeIntervalSinceNow > -10 else { return }
        // Worse than this doesn't count toward distance, so it doesn't count as having GPS either.
        if l.horizontalAccuracy <= 35 { (signal, lastFix) = (.good, .now) }
        if phase == .idle, warm, l.horizontalAccuracy <= 100, here == nil { here = Place(l.coordinate.latitude, l.coordinate.longitude) }
        guard phase == .recording, !indoor, l.timestamp > start else { return }
        let fix = Fix(time: l.timestamp.timeIntervalSince1970, latitude: l.coordinate.latitude, longitude: l.coordinate.longitude, altitude: height(l), accuracy: l.horizontalAccuracy)
        tape?.add(fix)
        live.add(fix, pauses: pauses)
        pace = live.pace
        if let h = fix.altitude { hills.add(h); climb = hills.meters }
        if l.horizontalAccuracy <= 35 { extend(Place(fix.latitude, fix.longitude)) }
        move(to: live.distance, moving: live.moving)
    }

    private func extend(_ p: Place) { if path.last.map({ $0.meters(to: p) >= 5 }) ?? true { path.append(p) } }

    /// GPS gives the starting height and the pressure sensor does the rest, since it feels a single flight of stairs.
    private func height(_ l: CLLocation) -> Double? {
        let gps = l.verticalAccuracy > 0 && l.verticalAccuracy < 25 ? l.altitude : nil
        guard CMAltimeter.isRelativeAltitudeAvailable(), CMAltimeter.authorizationStatus() != .denied else { return gps }
        guard let pressed else { return nil }
        if sea == nil, let gps { sea = gps - pressed }
        return sea.map { $0 + pressed }
    }

    private func lookAtPermission() { if [.denied, .restricted].contains(manager.authorizationStatus) { signal = .off } else if signal == .off { signal = .finding } }
}

extension Recorder: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { MainActor.assumeIsolated { locations.forEach(add) } }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            lookAtPermission()
            guard manager.authorizationStatus != .notDetermined else { return }
            let go = wanted
            wanted = false
            if allowed { if go { phase == .idle ? begin() : resume() } else if warm, phase == .idle, !indoor { manager.startUpdatingLocation(); askForMotion() } }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// The recording on disk: what it is, and two files that only ever grow.
@MainActor final class Tape {
    struct About: Codable {
        var run: Run
        var coach: Coach?
        var pausedAt: Date?
        var steps = 0.0
        var changed = Date.now
        init(run: Run, coach: Coach?) { self.run = run; self.coach = coach }
    }

    nonisolated static let home = URL.documentsDirectory.appending(path: "Recording")
    let place: URL
    private(set) var about: About
    private var track, heart: FileHandle?

    init(_ about: About) throws {
        self.about = about
        place = Self.home
        try? FileManager.default.removeItem(at: place)
        // Readable while the phone is locked, which it is for most of a run.
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        for name in ["track.csv", "heart.csv"] { try Data().write(to: place.appending(path: name), options: .completeFileProtectionUntilFirstUserAuthentication) }
        try write()
        try reach()
    }

    private init?(at place: URL) {
        guard let data = try? Data(contentsOf: place.appending(path: "about.json")), let about = try? JSONDecoder().decode(About.self, from: data) else { return nil }
        (self.place, self.about) = (place, about)
        try? reach()
    }

    static func open() -> Tape? { Tape(at: home) }

    private func reach() throws {
        track = try FileHandle(forWritingTo: place.appending(path: "track.csv"))
        heart = try FileHandle(forWritingTo: place.appending(path: "heart.csv"))
        // A crash can cut the last line short. Ending it keeps the next one whole.
        for h in [track, heart] { if let end = try h?.seekToEnd(), end > 0 { try h?.write(contentsOf: Data([10])) } }
    }

    func add(_ f: Fix) { try? track?.write(contentsOf: Data(Lines.fix(f).utf8)) }
    func add(_ b: Beat) { try? heart?.write(contentsOf: Data(Lines.beat(b).utf8)) }
    func keep(_ change: (inout About) -> Void) { change(&about); about.changed = .now; try? write() }
    func delete() { try? track?.close(); try? heart?.close(); try? FileManager.default.removeItem(at: place) }
    private func write() throws { try JSONEncoder().encode(about).write(to: place.appending(path: "about.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }

    nonisolated static func fixes(_ place: URL) -> [Fix] { Lines.fixes(place.appending(path: "track.csv")) }
    nonisolated static func beats(_ place: URL) -> [Beat] { Lines.beats(place.appending(path: "heart.csv")) }
}
