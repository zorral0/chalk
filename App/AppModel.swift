import ChalkCore
import SwiftUI

/// What the app knows about you, and how you like things.
struct You: Codable, Equatable {
    var body = Body()
    /// False while the highest heart rate is only a guess from age.
    var measured = false
    var birthYear: Int?
    var goals: [Goal] = []
    var habits = Habits()
    var planned = false
    /// The Monday or Sunday the plan began.
    var planStart: Date?
    var shoes: [Shoe] = []
    /// Weeks you were away or ill.
    var weeksOff: Set<Date> = []
    var speaks = true
    var restSound = true
    var barWeight = 20.0
    var seen: Set<String> = []
    /// What you typed in yourself, which Apple Health leaves alone.
    var byHand: Set<String> = []
    /// Runs and sessions from Apple Health that you deleted, so they don't come back.
    var thrown: Set<String> = []
    /// Pieces of road or trail you time yourself on.
    var stretches: [Stretch] = []
    /// How runs behave on the watch.
    var watch: Setup?
    /// Where you lift, and the one you're at. None yet means an ordinary gym with everything.
    var gyms: [GymPlace] = []
    var gym: UUID?
    /// How long you rest for an exercise, when a routine doesn't say.
    var rests: [Exercise.ID: TimeInterval] = [:]
    /// Notes that stay with an exercise.
    var pins: [Exercise.ID: String] = [:]
    var warmUps = Gym.WarmUp.usual
    /// The program you're on.
    var program: UUID?
    var measures: [Measure] = []
    /// Folders of routines that are closed.
    var folded: Set<String> = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        body = try c.decodeIfPresent(Body.self, forKey: .body) ?? body
        measured = try c.decodeIfPresent(Bool.self, forKey: .measured) ?? measured
        birthYear = try c.decodeIfPresent(Int.self, forKey: .birthYear)
        goals = try c.decodeIfPresent([Goal].self, forKey: .goals) ?? goals
        habits = try c.decodeIfPresent(Habits.self, forKey: .habits) ?? habits
        planned = try c.decodeIfPresent(Bool.self, forKey: .planned) ?? planned
        planStart = try c.decodeIfPresent(Date.self, forKey: .planStart)
        shoes = try c.decodeIfPresent([Shoe].self, forKey: .shoes) ?? shoes
        weeksOff = try c.decodeIfPresent(Set<Date>.self, forKey: .weeksOff) ?? weeksOff
        speaks = try c.decodeIfPresent(Bool.self, forKey: .speaks) ?? speaks
        restSound = try c.decodeIfPresent(Bool.self, forKey: .restSound) ?? restSound
        barWeight = try c.decodeIfPresent(Double.self, forKey: .barWeight) ?? barWeight
        seen = try c.decodeIfPresent(Set<String>.self, forKey: .seen) ?? seen
        byHand = try c.decodeIfPresent(Set<String>.self, forKey: .byHand) ?? byHand
        thrown = try c.decodeIfPresent(Set<String>.self, forKey: .thrown) ?? thrown
        stretches = try c.decodeIfPresent([Stretch].self, forKey: .stretches) ?? stretches
        watch = try c.decodeIfPresent(Setup.self, forKey: .watch)
        gyms = try c.decodeIfPresent([GymPlace].self, forKey: .gyms) ?? gyms
        gym = try c.decodeIfPresent(UUID.self, forKey: .gym)
        rests = try c.decodeIfPresent([Exercise.ID: TimeInterval].self, forKey: .rests) ?? rests
        pins = try c.decodeIfPresent([Exercise.ID: String].self, forKey: .pins) ?? pins
        warmUps = try c.decodeIfPresent([Gym.WarmUp].self, forKey: .warmUps) ?? warmUps
        program = try c.decodeIfPresent(UUID.self, forKey: .program)
        measures = try c.decodeIfPresent([Measure].self, forKey: .measures) ?? measures
        folded = try c.decodeIfPresent(Set<String>.self, forKey: .folded) ?? folded
    }
}

/// What the second sheet holds.
enum Card: Hashable { case run(UUID), session(UUID), start, running, lifting }

/// Full pages that cover the rest until they're done with.
enum Modal: Hashable, Identifiable {
    case settings, bring, fitness, records, predictions, routes, calendar, balance, plan, goals, muscles, health
    case routine(UUID?)
    case exercise(String)
    case route(UUID)
    case stretches, stretch(UUID), cut(UUID)
    case workout(Workout)
    case share(UUID)
    case edit(UUID)
    case fix(UUID)
    case review(Int)
    case builder, program(UUID), shelf, gyms, body, report
    var id: Self { self }
}

@MainActor @Observable final class AppModel {
    enum Tab: String { case log, training, gym }

    private(set) var library: Library
    private(set) var isSample: Bool
    private(set) var runs: [Run] = []
    private(set) var digests: [UUID: Digest] = [:]
    private(set) var sessions: [GymSession] = []
    private(set) var over = Overview()
    private(set) var ready = false
    var you = You() { didSet { if ready, you != oldValue { keepYou(rework: you.body != oldValue.body); if you.stretches != oldValue.stretches || you.watch != oldValue.watch || you.goals != oldValue.goals || you.gyms != oldValue.gyms || you.gym != oldValue.gym || you.pins != oldValue.pins || you.warmUps != oldValue.warmUps || you.program != oldValue.program { timings.look() } } } }
    private(set) var routines: [Routine] = []
    private(set) var ownExercises: [Exercise] = []
    private(set) var programs: [Program] = []

    var tab = Tab.log
    var card: Card?
    var modal: Modal?
    var problem: String?
    /// A line that comes up for a moment, with a way to undo.
    var notice: Notice?
    /// How far along a run a finger is, in meters.
    var finger: Double?
    var flight: Flight?
    /// The muscle picked on the big figure.
    var muscle: Muscle?

    let recorder = Recorder()
    let gym = GymFloor()
    let timings = Timings()

    struct Notice: Equatable {
        var words: String
        var undo: (@MainActor () -> Void)?
        let id = UUID()
        static func == (a: Notice, b: Notice) -> Bool { a.id == b.id }
    }

    init() {
        let sample = CommandLine.arguments.contains("--sample") || UserDefaults.standard.bool(forKey: "sample")
        isSample = sample
        library = Self.place(sample)
        recorder.model = self
        gym.model = self
        timings.model = self
        GymDoor.act = { [weak self] act in
            guard let self else { return }
            await self.open()
            switch act { case .tick: self.gym.tickNext(); case .rest(let s): self.gym.restLonger(s); case .skip: self.gym.endRest() }
            // Long enough for the Lock Screen to hear of it before the app sleeps again.
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    private static func place(_ sample: Bool) -> Library { Library((sample ? URL.applicationSupportDirectory : URL.documentsDirectory).appending(path: sample ? "Sample" : "Chalk")) }

    // MARK: Opening and saving

    /// However many ask at once, such as a file being opened while the app starts, it only happens once.
    func open() async {
        if opening == nil { opening = Task { await load() } }
        await opening?.value
    }
    @ObservationIgnored private var opening: Task<Void, Never>?

    private func load() async {
        #if DEBUG
        if CommandLine.arguments.contains("--fresh") { try? FileManager.default.removeItem(at: library.root) }
        #endif
        if isSample, library.runs().isEmpty { await Sample.fill(library) }
        await read()
        ready = true
        recorder.carryOn()
        gym.carryOn()
        Watch.shared.start(self)
        let lib = library
        Task.detached(priority: .background) { lib.emptyOldBin() }
        #if DEBUG
        if CommandLine.arguments.contains("--program") {
            for p in programs { delete(program: p.id) }
            var p = Builder.make(Wish(days: 4), having: Set(Gear.allCases)); (p.start, p.skipped) = (.now, 6); follow(p)
        }
        #endif
        rehearse()
        refresh()
    }

    /// After a backup was put back, everything on disk may have changed.
    func readAgain() async { ready = false; await read(); ready = true }

    private func read() async {
        let lib = library
        let (r, d, s, y, plans, own, courses) = await Task.detached(priority: .userInitiated) {
            let runs = lib.runs()
            return (runs, Dictionary(uniqueKeysWithValues: runs.map { ($0.id, lib.digest($0)) }), lib.sessions(), lib.load(You.self, "you"), lib.load([Routine].self, "routines"), lib.load([Exercise].self, "exercises"), lib.load([Program].self, "programs"))
        }.value
        (runs, digests, sessions) = (r, d, s)
        you = y ?? You()
        routines = plans ?? Routine.starters
        ownExercises = own ?? []
        programs = courses ?? []
        await rework()
    }

    /// Works everything out again. It's quick enough to do after any change, so nothing old can linger.
    func rework() async {
        let (r, d, s, b) = (runs, digests, sessions, you.body)
        over = await Task.detached(priority: .userInitiated) { Overview(runs: r, digests: d, sessions: s, body: b) }.value
        timings.look()
    }

    /// Looks for anything new in Apple Health, quietly.
    func refresh() {
        guard ready, !isSample, Health.shared.isOn else { return }
        Task { await payUp(); await learn(); await Bringer.shared.health(into: self, all: false, quietly: true) }
    }

    /// Sends Apple Health whatever it wouldn't take before, such as when the phone was locked.
    private func payUp() async {
        let health = Health.shared, lib = library
        for owed in health.owed {
            guard let id = UUID(uuidString: owed) else { health.forgive(owed); continue }
            if let run = run(id), let digest = digests[id] {
                let (fixes, beats) = await Task.detached { (lib.fixes(id), lib.beats(id)) }.value
                await health.save(run, digest, fixes: fixes, beats: beats)
            } else if let session = sessions.first(where: { $0.id == id }) { await health.save(session) } else { health.forgive(owed) }
        }
    }

    private func keepYou(rework again: Bool) {
        attempt { try library.keep(you, "you") }
        if again { Task { await rework() } }
    }

    /// Runs something that writes, and says so if it couldn't.
    @discardableResult func attempt(_ work: () throws -> Void) -> Bool {
        do { try work(); return true } catch { problem = "That couldn’t be saved. \(error.localizedDescription)"; return false }
    }

    /// Why the log can't be swapped right now.
    var busy: String? { recorder.phase != .idle ? "Finish your run first" : gym.session != nil ? "Finish your gym session first" : nil }

    /// Swaps between your own log and made-up runs to look around with.
    func showSample(_ on: Bool) async {
        guard on != isSample else { return }
        if let busy { say(busy); return }
        (card, modal, tab) = (nil, nil, .log)
        isSample = on
        UserDefaults.standard.set(on, forKey: "sample")
        library = Self.place(on)
        ready = false
        if on, library.runs().isEmpty { await Sample.fill(library) }
        await read()
        ready = true
        Watch.shared.look()
    }

    // MARK: Runs

    func run(_ id: UUID) -> Run? { runs.first { $0.id == id } }
    func session(_ id: UUID) -> GymSession? { sessions.first { $0.id == id } }

    /// Adds many at once, such as from an export, and works everything out once at the end.
    func add(_ new: [(run: Run, digest: Digest)], sessions more: [GymSession] = []) async {
        let ids = Set(new.map(\.run.id)), gymIDs = Set(more.map(\.id))
        runs = (runs.filter { !ids.contains($0.id) } + new.map(\.run)).sorted { $0.start > $1.start }
        for n in new { digests[n.run.id] = n.digest }
        sessions = (sessions.filter { !gymIDs.contains($0.id) } + more).sorted { $0.start > $1.start }
        await rework()
    }

    /// Saves one and shows it, unless it's already here.
    @discardableResult func take(_ run: Run, fixes: [Fix], beats: [Beat]) async throws -> Bool {
        if runs.contains(where: { $0.id == run.id || ($0.key != nil && $0.key == run.key) }) { return false }
        let lib = library
        let digest = try await Task.detached(priority: .userInitiated) { try lib.save(run, fixes: fixes, beats: beats); return lib.digest(run) }.value
        await add([(run, digest)])
        return true
    }

    /// Saves a change to a run. Its numbers are worked out again if the change could move them.
    func change(_ run: Run) {
        guard let i = runs.firstIndex(where: { $0.id == run.id }) else { return }
        let old = runs[i], lib = library
        guard attempt({ try lib.save(run) }) else { return }
        runs[i] = run
        if old.effort != run.effort, run.source == .phone, !isSample { Task { await Health.shared.rate(run.id, run.effort) } }
        Task {
            if old.pauses != run.pauses || old.isIndoor != run.isIndoor || old.told != run.told {
                lib.forgetDigest(run.id)
                digests[run.id] = await Task.detached { lib.digest(run) }.value
            }
            await rework()
        }
    }

    /// Replaces a run's readings, such as after cutting off the drive home. The first version is kept, so it can go back.
    func rewrite(_ run: Run, fixes: [Fix], beats: [Beat]) async {
        let lib = library
        do {
            let digest = try await Task.detached { try lib.save(run, fixes: fixes, beats: beats); return lib.digest(run) }.value
            await add([(run, digest)])
        } catch { problem = "That couldn’t be saved. \(error.localizedDescription)" }
    }

    func delete(run id: UUID) {
        guard let run = run(id), attempt({ try library.delete(run: id) }) else { return }
        let digest = digests[id]
        if card == .run(id) { card = nil }
        withAnimation { runs.removeAll { $0.id == id } }
        digests[id] = nil
        throwOut(run.key, true)
        Task { await rework() }
        notice = Notice(words: "Deleted “\(run.name)”") { [self] in
            guard attempt({ try library.restore(run: id) }), let digest else { return }
            throwOut(run.key, false)
            Task { await add([(run, digest)]) }
        }
    }

    // MARK: Gym

    var exercises: [Exercise] { (Exercise.known + ownExercises).sorted { $0.name < $1.name } }
    func exercise(_ id: String) -> Exercise? { ownExercises.first { $0.id == id } ?? Exercise.known.first { $0.id == id } ?? sessions.lazy.flatMap(\.blocks).first { $0.exercise.id == id }?.exercise }

    /// Where you're lifting. Until you say otherwise, a gym that has everything, in the unit you lift in.
    var place: GymPlace {
        if let g = you.gyms.first(where: { $0.id == you.gym }) ?? you.gyms.first { return g }
        var g = GymPlace(id: Self.anywhere, isMetric: Show.kilos)
        if you.barWeight != 20 { g.bars[Gear.barbell.rawValue] = Show.kilos ? you.barWeight : (you.barWeight * Show.pounds / 5).rounded() * 5 }
        return g
    }
    private static let anywhere = Import.id(for: "a gym with everything")
    func save(_ place: GymPlace) {
        if let i = you.gyms.firstIndex(where: { $0.id == place.id }) { you.gyms[i] = place } else { you.gyms.append(place) }
        if you.gym == nil { you.gym = place.id }
    }

    // Programs

    var program: Program? { you.program.flatMap { id in programs.first { $0.id == id } } }
    /// The week you're in, and what's next in it.
    var spot: Program.Spot? { program.map { $0.spot(sessions) } }
    /// The next day of the program, as this week asks for it.
    var nextDay: Routine? { program.flatMap { p in let s = p.spot(sessions); return s.next.map { p.shaped($0, week: s.week) } } }

    func save(_ program: Program) {
        if let i = programs.firstIndex(where: { $0.id == program.id }) { programs[i] = program } else { programs.append(program) }
        attempt { try library.keep(programs, "programs") }
        Watch.shared.tell()
    }
    func follow(_ program: Program?) {
        if let program { save(program) }
        you.program = program?.id
        Watch.shared.tell()
    }
    func delete(program id: UUID) {
        let (old, was) = (programs, you.program)
        programs.removeAll { $0.id == id }
        if you.program == id { you.program = nil }
        attempt { try library.keep(programs, "programs") }
        notice = Notice(words: "Deleted the program") { [self] in programs = old; you.program = was; attempt { try library.keep(old, "programs") } }
    }

    /// A routine of your own, or a day of a program.
    func routine(_ id: UUID?) -> Routine? { id.flatMap { id in routines.first { $0.id == id } ?? programs.lazy.flatMap(\.days).first { $0.id == id } } }
    var folders: [String] { Array(Set(routines.compactMap(\.folder))).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    /// Opens a session. A day of the program is shaped by the week it's in.
    func lift(_ r: Routine?) {
        // One at a time: whatever is going on already comes back up.
        guard gym.session == nil, recorder.phase == .idle else { record(); return }
        if let r, let p = program, p.days.contains(where: { $0.id == r.id }) {
            let s = p.spot(sessions)
            gym.begin(p.shaped(r, week: s.week), isLight: s.isLight, week: s.week)
        } else { gym.begin(r) }
        modal = nil
        card = .lifting
    }

    func save(_ session: GymSession) {
        guard attempt({ try library.save(session) }) else { return }
        if let old = sessions.first(where: { $0.id == session.id }), old.effort != session.effort, session.key == nil, !isSample { Task { await Health.shared.rate(session.id, session.effort) } }
        sessions = (sessions.filter { $0.id != session.id } + [session]).sorted { $0.start > $1.start }
        Task { await rework() }
    }

    func delete(session id: UUID) {
        guard let session = session(id), attempt({ try library.delete(session: id) }) else { return }
        if card == .session(id) { card = nil }
        withAnimation { sessions.removeAll { $0.id == id } }
        throwOut(session.key, true)
        Task { await rework() }
        notice = Notice(words: "Deleted “\(session.name)”") { [self] in if attempt({ try library.restore(session: id) }) { throwOut(session.key, false); save(session) } }
    }

    private func throwOut(_ key: String?, _ out: Bool) {
        guard let key, key.hasPrefix("health:") else { return }
        if out { you.thrown.insert(key) } else { you.thrown.remove(key) }
    }

    func save(_ routine: Routine) {
        if var p = programs.first(where: { $0.days.contains { $0.id == routine.id } }), let i = p.days.firstIndex(where: { $0.id == routine.id }) { p.days[i] = routine; save(p); return }
        if let i = routines.firstIndex(where: { $0.id == routine.id }) { routines[i] = routine } else { routines.append(routine) }
        attempt { try library.keep(routines, "routines") }
        Watch.shared.tell()
    }
    func delete(routine id: UUID) {
        let old = routines
        routines.removeAll { $0.id == id }
        attempt { try library.keep(routines, "routines") }
        Watch.shared.tell()
        notice = Notice(words: "Deleted the routine") { [self] in routines = old; attempt { try library.keep(old, "routines") } }
    }
    func save(_ exercise: Exercise) {
        ownExercises.removeAll { $0.id == exercise.id }
        ownExercises.append(exercise)
        attempt { try library.keep(ownExercises, "exercises") }
        Watch.shared.tell()
    }
    func delete(exercise id: String) {
        ownExercises.removeAll { $0.id == id }
        attempt { try library.keep(ownExercises, "exercises") }
    }
    /// Puts routines in another order, or another folder.
    func arrange(_ new: [Routine]) {
        routines = new
        attempt { try library.keep(routines, "routines") }
        Watch.shared.tell()
    }

    // MARK: The plan

    /// The start of the week a date is in.
    static func week(of date: Date) -> Date { Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start ?? date }

    /// What this week or a later one asks for, or nothing if you don't want a plan.
    func plan(weeksAhead: Int = 0) -> [Planned] {
        guard you.planned else { return [] }
        let this = Self.week(of: .now), start = you.planStart.map(Self.week) ?? this
        let number = max(0, Calendar.current.dateComponents([.weekOfYear], from: start, to: this).weekOfYear ?? 0) + weeksAhead
        let toRace = you.habits.race.flatMap { Calendar.current.dateComponents([.weekOfYear], from: this, to: Self.week(of: $0)).weekOfYear }.map { $0 - weeksAhead }
        // What you'd been running when the plan began, so the plan grows from there and not from itself.
        let before = over.weeks.filter { $0.start < start }.suffix(4).map(\.distance)
        return Planner.week(you.habits, recent: before.isEmpty ? 0 : before.reduce(0, +) / Double(before.count), score: over.score ?? 38, number: number, weeksToRace: toRace.flatMap { $0 >= 0 ? $0 : nil })
    }

    func planned(on date: Date) -> [Planned] {
        let ahead = Calendar.current.dateComponents([.weekOfYear], from: Self.week(of: .now), to: Self.week(of: date)).weekOfYear ?? 0
        guard ahead >= 0 else { return [] }
        return plan(weeksAhead: ahead).filter { $0.weekday == Calendar.current.component(.weekday, from: date) }
    }

    /// When you last did a routine, or long ago.
    func lastDone(_ r: Routine) -> Date { sessions.first { $0.routine == r.id || ($0.routine == nil && $0.name == r.name) }?.start ?? .distantPast }

    /// What to lift on a day the plan says to: the next day of your program if you follow one, or the routine that fits.
    func routine(for kind: Planned.Kind) -> Routine? {
        if let nextDay { return nextDay }
        let word = switch kind { case .legs: "leg"; case .upper: "upper"; default: "full" }
        return routines.first { $0.name.lowercased().contains(word) } ?? routines.first
    }

    // MARK: Looking around

    /// The big round button: starts something, or goes back to what's going on.
    func record() {
        modal = nil
        if recorder.phase != .idle { card = .running } else if gym.session != nil { card = .lifting } else { card = card == .start ? nil : .start }
    }

    /// In the gym there's no route to show, so your muscles are.
    var showsBody: Bool {
        switch card {
        case .session, .lifting: true
        case nil: tab == .gym
        default: false
        }
    }

    func say(_ words: String) { notice = Notice(words: words) }

    private func rehearse() {
        #if DEBUG
        if let t = Rehearsal.value("--tab").flatMap(Tab.init) { tab = t }
        switch Rehearsal.value("--card") {
        case "run": card = runs.dropFirst(Rehearsal.value("--back").flatMap(Int.init) ?? 0).first.map { .run($0.id) }
        case "race": card = runs.first(where: \.isRace).map { .run($0.id) }
        case "session": card = sessions.first.map { .session($0.id) }
        case "start": card = .start
        case "lifting": if gym.session != nil { gym.discard() }; lift(Rehearsal.value("--day") == "next" ? nextDay ?? routines.first : routines.first { r in Rehearsal.value("--day").map { r.name.hasPrefix($0) } ?? false } ?? routines.first); gym.rehearse()
        default: break
        }
        if let file = Rehearsal.value("--open") { modal = .bring; Task { await Bringer.shared.open(URL(filePath: file), into: self) } }
        let pages: [String: Modal] = ["settings": .settings, "bring": .bring, "fitness": .fitness, "records": .records, "predictions": .predictions, "routes": .routes, "calendar": .calendar, "balance": .balance, "stretches": .stretches, "plan": .plan, "goals": .goals, "muscles": .muscles, "health": .health, "routine": .routine(routines.first?.id), "exercise": .exercise(Rehearsal.value("--exercise") ?? "squat"), "review": .review(Calendar.current.component(.year, from: .now)), "builder": .builder, "shelf": .shelf, "gyms": .gyms, "body": .body, "report": .report]
        if Rehearsal.value("--page") == "program", let p = you.program { modal = .program(p); return }
        if let p = Rehearsal.value("--page") {
            modal = pages[p] ?? (p == "share" ? runs.first.map { .share($0.id) } : p == "edit" ? runs.first.map { .edit($0.id) } : p == "cut" ? runs.first { !$0.isLine && !$0.isIndoor }.map { .cut($0.id) } : p == "stretch" ? you.stretches.first.map { .stretch($0.id) } : p == "fix" ? sessions.first.map { .fix($0.id) } : p == "route" ? over.routes.first.map { .route($0.id) } : p == "workout" ? plan().first { $0.workout != nil }?.workout.map { .workout($0) } : nil)
        }
        #endif
    }
}
