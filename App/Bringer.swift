import ChalkCore
import SwiftUI
import UniformTypeIdentifiers

/// Brings in files, exports, backups and Apple Health, one at a time, and says how it went.
@MainActor @Observable final class Bringer {
    static let shared = Bringer()

    /// `bare` came in with only their numbers, since the recording itself couldn't be read.
    struct Result: Equatable { var runs = 0, sessions = 0, already = 0, twins = 0, doubles = 0, thrown = 0, bare = 0, failed = 0; var others: [String: Int] = [:]; var problems: [String] = [] }
    enum State { case idle, looking, asking(Batch, URL), working(Double, String), done(Result), failed(String) }

    private(set) var state = State.idle
    @ObservationIgnored private var task: Task<Void, Never>?

    var isBusy: Bool { switch state { case .looking, .working: true; default: false } }
    func reset() { if !isBusy { state = .idle } }
    func cancel() { task?.cancel() }

    // MARK: Files

    func open(_ url: URL, into model: AppModel) async {
        guard !isBusy, !model.isSample else { model.problem = model.isSample ? "Leave the made-up runs first, then bring this in." : "Something is already coming in."; return }
        // A small file is read before the page has finished opening, and a page can't close while it opens.
        let settled = Date.now.addingTimeInterval(model.modal == .bring ? 0 : 1)
        model.modal = .bring
        state = .looking
        let held = url.startAccessingSecurityScopedResource(), kilos = Show.kilos
        do {
            switch try await Task.detached(priority: .userInitiated, operation: { try Import.open(url, metric: kilos) }).value {
            case .items(let items):
                await take(items, into: model, after: settled)
                if held { url.stopAccessingSecurityScopedResource() }
            case .batch(let batch): state = .asking(batch, url)
            case .backup(let backup):
                state = .working(0, "Putting your backup back")
                let lib = model.library
                let r = try await Task.detached(priority: .userInitiated) { try backup.restore(into: lib) { p in Task { @MainActor in Bringer.shared.step(p) } } }.value
                if held { url.stopAccessingSecurityScopedResource() }
                await model.readAgain()
                state = .done(Result(runs: r.runs, sessions: r.sessions, already: r.alreadyHere, failed: r.unreadable))
            }
        } catch {
            if held { url.stopAccessingSecurityScopedResource() }
            state = .failed(error.localizedDescription)
        }
    }

    private func step(_ p: Double) { if case .working(_, let words) = state { state = .working(p, words) } }

    private func take(_ items: [Import.Item], into model: AppModel, after settled: Date) async {
        var r = Result(), found: [(run: Run, digest: Digest)] = [], gyms: [GymSession] = []
        for i in items { await keep(i, model, &r, &found, &gyms) }
        await model.add(found, sessions: gyms)
        state = .done(r)
        if items.count == 1 { try? await Task.sleep(for: .seconds(max(0, settled.timeIntervalSinceNow))) }
        if items.count == 1, let one = found.first { model.modal = nil; model.card = .run(one.run.id); state = .idle } else if items.count == 1, let g = gyms.first { model.modal = nil; model.card = .session(g.id); state = .idle }
    }

    func start(_ batch: Batch, from url: URL, into model: AppModel) {
        let words = batch.isHealth && batch.count.runs == 0 ? "Bringing in your gym sessions" : "Bringing in your runs"
        state = .working(0, words)
        task = Task {
            var r = Result(), found: [(run: Run, digest: Digest)] = [], gyms: [GymSession] = []
            for await step in batch.steps(skipping: .init(runs: model.runs, sessions: model.sessions)) {
                if Task.isCancelled { break }
                switch step.outcome {
                case .brought(let item): await keep(item, model, &r, &found, &gyms)
                case .alreadyHere: r.already += 1
                case .other(let name): r.others[name, default: 0] += 1
                case .failed(let name, let why): r.failed += 1; if r.problems.count < 5 { r.problems.append("\(name): \(why.localizedDescription)") }
                }
                state = .working(step.fraction, words)
            }
            r.doubles = batch.count.doubles
            for (name, n) in batch.count.others { r.others[name, default: 0] += n }
            url.stopAccessingSecurityScopedResource()
            state = .working(1, "Adding it all up")
            await model.add(found, sessions: gyms)
            state = .done(r)
        }
    }

    func dismiss(_ url: URL) { url.stopAccessingSecurityScopedResource(); state = .idle }

    /// Saves one thing, unless the same run is already here from somewhere else.
    private func keep(_ item: Import.Item, _ model: AppModel, _ r: inout Result, _ found: inout [(run: Run, digest: Digest)], _ gyms: inout [GymSession]) async {
        let lib = model.library
        switch item {
        case .run(var b):
            let outline = Import.Outline(b)
            if twin(outline, model, found) { r.twins += 1; return }
            if let name = b.shoe { b.run.shoe = model.shoe(named: name) }
            let ready = b
            let digest = await Task.detached(priority: .userInitiated) { () -> Digest?? in (try? lib.add(.run(ready))).map { $0 ? lib.digest(ready.run) : nil } }.value
            switch digest {
            case .some(.some(let d)): found.append((b.run, d)); r.runs += 1; if b.problem != nil { r.bare += 1 }
            case .some(.none): r.already += 1
            case .none: r.failed += 1
            }
        case .gym(let g):
            if twin(g.session, model, gyms, within: 600) { r.twins += 1; return }
            switch try? lib.add(item) {
            case true?: var s = g.session; s.note = s.note.isEmpty ? g.note : s.note; s.key = g.key; gyms.append(s); r.sessions += 1
            case false?: r.already += 1
            case nil: r.failed += 1
            }
        }
    }

    private func twin(_ o: Import.Outline, _ model: AppModel, _ found: [(run: Run, digest: Digest)]) -> Bool {
        let near = model.runs.filter { abs($0.start.timeIntervalSince(o.start)) < 2 * 86400 }.compactMap { r in model.digests[r.id].map { Import.Outline(r, $0) } }
        return Import.isHere(o, among: found.suffix(8).map { .init($0.run, $0.digest) } + near)
    }

    /// Two gym sessions that start together or lie inside each other are the same one.
    private func twin(_ s: GymSession, _ model: AppModel, _ found: [GymSession], within gap: TimeInterval) -> Bool {
        (model.sessions + found.suffix(8)).contains { old in
            let shared = min(old.start + old.length, s.start + s.length).timeIntervalSince(max(old.start, s.start))
            return abs(old.start.timeIntervalSince(s.start)) < gap || (s.length > 0 && shared >= min(s.length, old.length) * 0.8 && shared > 60)
        }
    }

    // MARK: Apple Health

    /// Everything the first time, and what's new after that.
    func health(into model: AppModel, all: Bool, quietly: Bool = false) async {
        guard Health.shared.isOn, !isBusy, !model.isSample else { return }
        if !quietly { state = .looking }
        let since = all ? nil : UserDefaults.standard.object(forKey: "healthSince") as? Date
        let found = await Health.shared.workouts(since: since.map { $0.addingTimeInterval(-7 * 86400) })
        var r = Result(), runs: [(run: Run, digest: Digest)] = [], gyms: [GymSession] = []
        let here = Set(model.runs.compactMap(\.key) + model.sessions.compactMap(\.key)), lib = model.library
        let doubles = await Health.shared.doubles(found)
        for (i, w) in found.enumerated() where !here.contains(Health.key(w)) {
            if !quietly { state = .working(Double(i) / Double(found.count), "Bringing in from Apple Health") }
            if model.you.thrown.contains(Health.key(w)) { r.thrown += 1; continue }
            if doubles.contains(w.uuid) { r.doubles += 1; continue }
            // One recorded on the watch by Chalk carries its own id.
            switch await Health.shared.open(w) {
            case .run(let run, let fixes, let beats):
                let b = Brought(run: run, fixes: fixes, beats: beats)
                if twin(.init(b), model, runs) { r.twins += 1; continue }
                if let d = await Task.detached(priority: .userInitiated, operation: { () -> Digest? in try? lib.save(run, fixes: fixes, beats: beats); return lib.digest(run) }).value { if d.distance > 0 || d.moving > 60 { runs.append((run, d)); r.runs += 1 } else { try? lib.delete(run: run.id) } }
            case .gym(let s):
                if twin(s, model, gyms, within: 900) { r.twins += 1; continue }
                if (try? lib.save(s)) != nil { gyms.append(s); r.sessions += 1 }
            }
            // Shown as it goes, since years of runs take a while.
            if runs.count >= 40 { await model.add(runs, sessions: gyms); (runs, gyms) = ([], []) }
        }
        if !runs.isEmpty || !gyms.isEmpty { await model.add(runs, sessions: gyms) }
        UserDefaults.standard.set(Date.now, forKey: "healthSince")
        if quietly { if r.runs + r.sessions > 0 { model.say("\(Show.count(r.runs + r.sessions, "session")) came in from Apple Health") } } else { state = .done(r) }
    }
}

extension AppModel {
    /// The shoe with this name, made if there isn't one.
    func shoe(named name: String) -> UUID {
        if let s = you.shoes.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) { return s.id }
        let new = Shoe(name: name)
        you.shoes.append(new)
        return new.id
    }

    /// Fills in what Apple Health knows and you haven't set by hand.
    func learn() async {
        let k = await Health.shared.know()
        var y = you
        if let year = k.birthYear { y.birthYear = year }
        if let r = k.resting, !y.byHand.contains("resting") { y.body.resting = r.rounded() }
        if let w = k.kilograms { y.body.kilograms = w }
        if let woman = k.isWoman, !y.byHand.contains("curve") { y.body.curve = woman ? .women : .men }
        you = y
        settleHighest()
    }

    /// The highest heart rate: what you've really reached, if that beats the guess from your age.
    func settleHighest() {
        guard !you.measured else { return }
        let age = you.birthYear.map { Double(Calendar.current.component(.year, from: .now) - $0) }
        let guess = age.map(ChalkCore.Body.guessedHighest) ?? 190
        // One run with a loose strap can show anything, so the third highest run decides.
        let seen = runs.compactMap { digests[$0.id]?.highestRate }.filter { $0 < 215 }.sorted(by: >)
        let reached = seen.count >= 6 ? seen[2] : 0
        let high = max(guess, reached).rounded()
        if you.body.highest != high { you.body.highest = high }
    }
}
