import Foundation

/// An export from Strava or Apple Health, or any zip or folder of recordings. The count is ready straight away, and the files are opened one at a time.
public struct Batch: Sendable {
    public struct Count: Hashable, Sendable {
        public var runs = 0, sessions = 0
        /// Files that have to be opened to know what they are.
        public var unsure = 0
        /// What won't come in, by what it's called.
        public var others: [String: Int] = [:]
        /// Lines of the list that made no sense.
        public var broken = 0
        /// Recordings of something that's in there twice.
        public var doubles = 0
        public var first, last: Date?
        /// How many steps there will be.
        public var total: Int { runs + sessions + unsure }
    }

    public struct Step: Sendable {
        public enum Outcome: Sendable {
            case brought(Import.Item)
            case alreadyHere
            /// Not a run or a gym session, and what it's called.
            case other(String)
            /// The name of what it was, and why it couldn't come in.
            case failed(String, Import.Problem)
        }
        public var done, total: Int
        public var outcome: Outcome
        public var fraction: Double { total > 0 ? Double(done) / Double(total) : 1 }
    }

    enum Job: Sendable { case row(StravaRow), file(String), health(Int) }

    public let count: Count
    public let isStrava: Bool
    public var isHealth: Bool { health != nil }
    let health: AppleExport?
    let jobs: [Job]
    let shelf: Shelf
    /// The folder the list was in, for finding its files.
    let base: String

    init(_ shelf: Shelf) throws {
        self.shelf = shelf
        var count = Count()
        if let name = shelf.health {
            let all = try AppleExport(shelf, name)
            var jobs: [Job] = [], out = Set<Int>()
            // A run and a gym session may overlap, but not two runs.
            for sport in [Recording.Sport.run, .strength] {
                let these = all.workouts.indices.filter { all.workouts[$0].about.sport == sport }
                out.formUnion(Import.doubles(these.map { all.workouts[$0].claim }).map { these[$0] })
            }
            for (i, w) in all.workouts.enumerated() {
                switch w.about.sport {
                case .run where !out.contains(i): count.runs += 1
                case .strength where !out.contains(i): count.sessions += 1
                case .run, .strength: count.doubles += 1; continue
                default: count.others[w.type, default: 0] += 1; continue
                }
                jobs.append(.health(i))
                let d = Date(timeIntervalSince1970: w.start)
                (count.first, count.last) = (min(count.first ?? d, d), max(count.last ?? d, d))
            }
            (self.jobs, self.count, isStrava, base, health) = (jobs, count, false, "", all)
            return
        }
        health = nil
        guard let list = shelf.list else {
            guard !shelf.recordings.isEmpty else { throw Import.Problem.unknown }
            jobs = shelf.recordings.map(Job.file)
            count.unsure = jobs.count
            (self.count, isStrava, base) = (count, false, "")
            return
        }
        guard let data = try shelf.data(list, limit: 64 << 20) else { throw Import.Problem.noList }
        let (rows, broken, isEnglish) = try StravaRow.all(data)
        var jobs: [Job] = []
        for row in rows {
            switch row.sport {
            case .run: count.runs += 1
            case .strength: count.sessions += 1
            // In another language the name may be one we don't know, so the file has to say.
            case .other where !isEnglish && row.file != nil: count.unsure += 1
            case .other(let name): count.others[name, default: 0] += 1; continue
            case .unsaid: count.broken += 1; continue
            }
            jobs.append(.row(row))
            if let d = row.date.map(Date.init(timeIntervalSince1970:)) { (count.first, count.last) = (min(count.first ?? d, d), max(count.last ?? d, d)) }
        }
        count.broken += broken
        self.jobs = jobs
        (self.count, isStrava, base) = (count, true, String(list.dropLast("activities.csv".count)))
    }

    /// Everything in it, one at a time. The next file isn't opened until you ask for the next step, so nothing piles up in memory.
    /// Stop asking, or cancel the task that asks, and it stops too.
    public func steps(skipping known: Import.Known = .init()) -> AsyncStream<Step> {
        let walker = Walker(self, known)
        return AsyncStream { await walker.next() }
    }

    private actor Walker {
        private let batch: Batch, known: Import.Known
        private var at = 0
        /// One file can hold several, but a step only one.
        private var waiting: [Step.Outcome] = []

        init(_ batch: Batch, _ known: Import.Known) { self.batch = batch; self.known = known }

        func next() -> Step? {
            while waiting.isEmpty {
                guard !Task.isCancelled, at < batch.jobs.count else { return nil }
                let job = batch.jobs[at]
                waiting = autoreleasepool { look(job) }
                at += 1
            }
            let outcome = waiting.removeFirst()
            return Step(done: waiting.isEmpty ? at : at - 1, total: batch.jobs.count, outcome: outcome)
        }

        private func look(_ job: Job) -> [Step.Outcome] {
            do {
                switch job {
                case .row(let row): return [try self.row(row)]
                case .health(let i):
                    guard let all = batch.health else { return [] }
                    let w = all.workouts[i]
                    guard !known.has(w.key) else { return [.alreadyHere] }
                    do { return [.brought(try all.recording(w, from: batch.shelf).item(key: w.key, source: .health))] } catch let p as Import.Problem { return [.failed(w.type, p)] }
                case .file(let name):
                    let short = name.split(separator: "/").last.map(String.init) ?? name
                    do {
                        guard let data = try batch.shelf.data(name) else { throw Import.Problem.missingFile }
                        return try Import.items(in: data).map { known.has($0.key) ? .alreadyHere : .brought($0) }
                    } catch let p as Import.Problem {
                        if case .otherSport(let sport) = p { return [.other(sport)] }
                        return [.failed(short, p)]
                    }
                }
            } catch { return Task.isCancelled ? [] : [.failed("", .damaged)] }
        }

        private func row(_ row: StravaRow) throws -> Step.Outcome {
            guard !known.has(row.key) else { return .alreadyHere }
            var file: Recording?, problem: Import.Problem?
            if let name = row.file {
                do {
                    // Somebody may have unpacked them already.
                    let data = try batch.shelf.data(batch.base + name) ?? (name.hasSuffix(".gz") ? batch.shelf.data(batch.base + name.dropLast(3)) : nil)
                    if let data {
                        let all = try Import.recordings(in: data)
                        file = all.first { $0.sport == row.sport } ?? all.max { ($0.elapsed ?? 0) < ($1.elapsed ?? 0) }
                    } else { problem = .missingFile }
                } catch let p as Import.Problem { problem = p }
            }
            do {
                return .brought(try row.recording(file, problem: problem).item(key: row.key, source: .strava, fallback: row.date))
            } catch let p as Import.Problem {
                switch p {
                case .otherSport, .unsaidSport: return .other(row.type)
                default: return .failed(row.name ?? row.type, problem ?? p)
                }
            }
        }
    }
}
