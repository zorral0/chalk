import ChalkCore
import Foundation

/// The Apple Watch, seen from the app: what comes from it goes in the log, and what it needs to know goes back.
@MainActor final class Watch {
    static let shared = Watch()
    private weak var model: AppModel?
    private var last: WatchNews?
    private struct NotNow: Error {}

    var isThere: Bool { WatchInbox.shared.hasWatch }

    func start(_ model: AppModel) {
        self.model = model
        let box = WatchInbox.shared
        // While you're looking around in the made-up log, the watch keeps its recordings. They come in once you're back.
        box.onRun = { [weak self] run, fixes, beats in
            guard let model = self?.model, model.ready, !model.isSample else { throw NotNow() }
            if try await model.take(run, fixes: fixes, beats: beats) { model.say("“\(run.name)” came in from your watch") }
        }
        box.onSession = { [weak self] session in
            guard let model = self?.model, model.ready, !model.isSample else { throw NotNow() }
            guard model.session(session.id) == nil else { return }
            model.save(session)
            guard model.session(session.id) != nil else { throw NotNow() }
            model.say("“\(session.name)” came in from your watch")
        }
        box.onSetup = { [weak self] new in
            guard let model = self?.model, model.ready, !model.isSample else { return false }
            if new.changed > model.you.watch?.changed ?? .distantPast { model.you.watch = new }
            return true
        }
        tell()
    }

    /// Sends your routines, last sets, plan, routes and best times. The watch works without the phone, so it's told a week ahead.
    func tell() {
        guard let model, model.ready, !model.isSample else { return }
        let days = (0..<7).flatMap { n -> [WatchNews.Day] in
            let date = Calendar.current.date(byAdding: .day, value: n, to: .now) ?? .now
            return model.planned(on: date).map { .init(date: date, name: $0.title, planned: $0, routine: $0.isLift ? model.routine(for: $0.kind)?.id : nil) }
        }
        var news = WatchNews(routines: model.routines, own: model.ownExercises, sessions: model.sessions, days: days, body: model.you.body, metric: Show.metric, kilos: Show.kilos)
        (news.setup, news.bar) = (model.you.watch, model.you.barWeight)
        (news.coming, news.warmUps) = (coming(model), model.you.warmUps)
        news.place = model.you.gyms.isEmpty ? nil : model.place
        news.pins = model.you.pins.isEmpty ? nil : model.you.pins
        news.learn(model.sessions)
        news.week = week(model)
        news.marks = Mark.allCases.compactMap { m in
            let best = model.over.records[m]?.first?.time, isUsual = [.k1, .mile, .k5, .k10, .half, .marathon].contains(m)
            guard best != nil || (isUsual && model.over.score != nil) else { return nil }
            return .init(name: m.name, distance: m.rawValue, best: best, likely: model.over.guess(m.rawValue)?.guess.likely)
        }
        // The ones you've run last. More than this wouldn't be looked through on a watch, and has to fit in one message.
        news.timed = model.you.stretches.map { s in let all = model.timings.rows[s.id] ?? []; return Timed(stretch: s, best: all.first?.pass, times: all.count) }
            .sorted { a, b in (model.timings.latest(a.id) ?? .distantFuture) > (model.timings.latest(b.id) ?? .distantFuture) }.prefix(15).map { $0 }
        news.ways = last?.ways ?? []
        send(news)
        // Routes need whole recordings read, so they follow when they're ready.
        let wanted = wanted(model), lib = model.library, old = chases
        job?.cancel()
        job = Task {
            let (ways, new) = await Task.detached(priority: .utility) { Self.ways(wanted, lib, old) }.value
            guard !Task.isCancelled, self.model?.isSample == false else { return }
            chases = new
            news.ways = ways
            send(news)
        }
    }

    private func send(_ news: WatchNews) {
        guard news != last else { return }
        last = news
        WatchInbox.shared.send(news)
    }

    /// The next days of the program, as if you'd do them one after the other, so the watch also knows them on its own.
    private func coming(_ model: AppModel) -> [WatchNews.Coming]? {
        guard let p = model.program else { return nil }
        var done = model.sessions, out: [WatchNews.Coming] = []
        for n in 0..<4 {
            let spot = p.spot(done)
            guard let day = spot.next else { break }
            out.append(.init(routine: p.shaped(day, week: spot.week), isLight: spot.isLight, words: "Week \(spot.week + 1)\(p.weeks > 0 ? " of \(p.weeks)" : "")\(spot.isLight ? ", easy" : "")"))
            var s = GymSession(name: day.name, start: .now.addingTimeInterval(Double(n) + 1))
            s.routine = day.id
            done.append(s)
        }
        return out.isEmpty ? nil : out
    }

    private func week(_ model: AppModel) -> WatchNews.Week? {
        let start = AppModel.week(of: .now), w = model.over.weeks.last { $0.start == start } ?? Overview.Week(start: start)
        guard let now = model.over.standings.last else { return nil }
        return .init(start: start, distance: w.distance, load: w.load, runs: w.runs, lifts: w.lifts, goal: model.you.goals.first { $0.kind == .distance && $0.period == .week }?.target, fitness: now.fitness, form: now.form)
    }

    // MARK: Routes

    private struct Wanted: Sendable { var id: UUID; var name: String; var times: Int; var ran: Date; var path: [Place]; var best, last: Run }
    private var chases: [UUID: Chase] = [:]
    private var job: Task<Void, Never>?

    /// The routes you repeat, then the runs you did last, ten in all.
    private func wanted(_ model: AppModel) -> [Wanted] {
        func pace(_ r: Run) -> Double { model.digests[r.id]?.pace() ?? .infinity }
        let good = model.runs.filter { !$0.isLine && !$0.isIndoor && (model.digests[$0.id]?.path.count ?? 0) > 10 && (model.digests[$0.id]?.distance ?? 0) > 1000 }
        var out: [Wanted] = [], used: Set<UUID> = []
        for route in model.over.routes {
            let runs = good.filter { route.runs.contains($0.id) }.sorted { $0.start > $1.start }
            guard let last = runs.first, let best = runs.min(by: { pace($0) < pace($1) }) else { continue }
            used.formUnion(route.runs)
            out.append(Wanted(id: route.id, name: last.name, times: runs.count, ran: last.start, path: route.path, best: best, last: last))
        }
        out = Array(out.sorted { $0.ran > $1.ran }.prefix(7))
        for r in good.sorted(by: { $0.start > $1.start }) where out.count < 10 && !used.contains(r.id) { out.append(Wanted(id: r.id, name: r.name, times: 1, ran: r.start, path: model.digests[r.id]?.path ?? [], best: r, last: r)) }
        return out
    }

    nonisolated private static func ways(_ wanted: [Wanted], _ lib: Library, _ old: [UUID: Chase]) -> ([Way], [UUID: Chase]) {
        var known: [UUID: Chase] = [:]
        func chase(_ run: Run) -> Chase? {
            if let c = known[run.id] ?? old[run.id] { known[run.id] = c; return c }
            let c = Chase(name: run.name, track: lib.track(run))
            known[run.id] = c
            return c
        }
        let ways = wanted.compactMap { w -> Way? in
            guard var best = chase(w.best), var last = chase(w.last) else { return nil }
            (best.name, last.name) = ("Your best here", "Last time")
            return Way(id: w.id, name: w.name, distance: best.distance, times: w.times, ran: w.ran, path: Routes.even(w.path, 140), best: best, last: last)
        }
        return (ways, known)
    }

    func look() { WatchInbox.shared.look() }
}
