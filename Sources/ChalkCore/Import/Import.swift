import Foundation

/// A run that was brought in, with its readings.
public struct Brought: Sendable {
    public var run: Run
    public var fixes: [Fix]
    public var beats: [Beat]
    /// What the shoes were called where it came from.
    public var shoe: String?
    /// What went wrong, when only part of it could be read.
    public var problem: Import.Problem?
    public init(run: Run, fixes: [Fix], beats: [Beat], shoe: String? = nil, problem: Import.Problem? = nil) { self.run = run; self.fixes = fixes; self.beats = beats; self.shoe = shoe; self.problem = problem }
}

/// A gym session that was brought in. A session has no place for heart rate, so it comes beside it.
public struct BroughtSession: Sendable {
    public var session: GymSession
    /// The same idea as a run's key. The session's id is made from it.
    public var key: String
    public var note: String
    public var beats: [Beat]
    public var problem: Import.Problem?
}

/// Bringing in what other apps and watches saved.
public enum Import {
    public enum Item: Sendable {
        case run(Brought), gym(BroughtSession)

        public var key: String {
            switch self {
            case .run(let r): r.run.key ?? ""
            case .gym(let g): g.key
            }
        }
        public var name: String {
            switch self {
            case .run(let r): r.run.name
            case .gym(let g): g.session.name
            }
        }
        public var start: Date {
            switch self {
            case .run(let r): r.run.start
            case .gym(let g): g.session.start
            }
        }
        public var problem: Problem? {
            switch self {
            case .run(let r): r.problem
            case .gym(let g): g.problem
            }
        }
    }

    /// What was inside a file.
    public enum Found: Sendable {
        /// One activity, or the few that were in one file.
        case items([Item])
        /// A whole export or a folder of files, to go through one at a time.
        case batch(Batch)
        case backup(Backup)
    }

    public enum Problem: LocalizedError, Hashable, Sendable {
        case cannotOpen, unknown, damaged, cutShort, tooBig, locked, unsafe, noRoom
        case noTimes, nothingInIt, noDate, tooFast, unsaidSport, missingFile
        case otherSport(String)
        case noList, notABackup, newerBackup

        public var errorDescription: String? {
            switch self {
            case .cannotOpen: "This file couldn’t be opened."
            case .unknown: "This isn’t a GPX, TCX or FIT file, an export from Strava, Hevy, Strong or Apple Health, or a Chalk backup."
            case .damaged: "Part of this file is damaged."
            case .cutShort: "The end of this file is missing. Try downloading it again."
            case .tooBig: "This file is too big to bring in."
            case .locked: "This zip has a password. Unzip it first."
            case .unsafe: "This zip tries to write outside its own folder, so it wasn’t opened."
            case .noRoom: "There isn’t enough room left on this device."
            case .noTimes: "This is a route with no times, not a run."
            case .nothingInIt: "There’s nothing recorded in this file."
            case .noDate: "This doesn’t say when it happened."
            case .tooFast: "This is too fast to be a run."
            case .unsaidSport: "This doesn’t say if it’s a run or a gym session."
            case .missingFile: "Its recording isn’t in the export, so only the totals came in."
            case .otherSport(let name): "This is marked as \(name). Only runs and gym sessions come in."
            case .noList: "The list of activities in this export couldn’t be read."
            case .notABackup: "This isn’t a Chalk backup."
            case .newerBackup: "This backup is from a newer version of Chalk. Update the app first."
            }
        }
    }

    /// No single file may unpack to more than this.
    static let largest = 200 << 20
    static let kinds: Set<String> = ["gpx", "tcx", "fit"]

    /// The one way in: a GPX, TCX or FIT file (packed or not), a spreadsheet of sets from Hevy, Strong or this app, an export from Strava or Apple Health as a zip or a folder, any zip or folder of such files, or a backup.
    /// It can take a second, so don't call it on the main thread. If the file came from a picker, start its security scope first and keep it until a batch is done.
    public static func open(_ url: URL, metric: Bool = false) throws -> Found {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { throw Problem.cannotOpen }
        if isFolder.boolValue { return .batch(try Batch(Shelf(folder: url))) }
        guard Zip.isOne(url) else { return .items(try items(in: url, metric: metric)) }
        let zip = try Zip(url)
        if Backup.isOne(zip) { return .backup(try Backup(zip)) }
        let shelf = Shelf(zip)
        // Garmin hands over one file in a zip of its own.
        if shelf.list == nil, shelf.recordings.count == 1, let data = try shelf.data(shelf.recordings[0]) { return .items(try items(in: data, metric: metric)) }
        return .batch(try Batch(shelf))
    }

    static func items(in url: URL, metric: Bool = false) throws -> [Item] {
        try items(in: Shelf.data(of: url), metric: metric)
    }

    /// Everything in one file that's a run or a gym session. If nothing is, the first reason why not.
    static func items(in data: Data, metric: Bool = false) throws -> [Item] {
        // Unpacked first, so a file has the same key whether it was packed or not.
        let data = Gzip.isOne(data) ? try Gzip.unpack(data) : data
        if LiftSheet.isOne(data) { return try LiftSheet.read(data, metric: metric) }
        var out: [Item] = [], why: (any Error)?
        for r in try recordings(in: data) { do { out.append(try r.item(size: data.count)) } catch { why = why ?? error } }
        guard !out.isEmpty else { throw why ?? Problem.nothingInIt }
        return out
    }

    /// Goes by what's inside, because names lie.
    static func recordings(in data: Data) throws -> [Recording] {
        if Gzip.isOne(data) { return try recordings(in: Gzip.unpack(data)) }
        if FIT.isOne(data) { return try FIT.read(data) }
        let start = String(decoding: data.prefix(4096).filter { $0 != 0 }, as: UTF8.self).lowercased()
        if start.contains("trainingcenterdatabase") { return try TCX.read(data) }
        if start.contains("<gpx") || start.contains(":gpx") { return try GPX.read(data) }
        throw Problem.unknown
    }

    // MARK: Telling things apart

    /// The same key always makes the same id, so bringing something in twice lands in the same place.
    public static func id(for key: String) -> UUID {
        func hash(_ seed: UInt64) -> UInt64 { key.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 } }
        var a = hash(0xCBF2_9CE4_8422_2325), b = hash(0x9E37_79B9_7F4A_7C15)
        a = a & ~0xF000 | 0x8000
        b = b & ~(3 << 62) | 2 << 62
        let x = (0..<8).map { UInt8(truncatingIfNeeded: a >> (56 - 8 * UInt64($0))) } + (0..<8).map { UInt8(truncatingIfNeeded: b >> (56 - 8 * UInt64($0))) }
        return UUID(uuid: (x[0], x[1], x[2], x[3], x[4], x[5], x[6], x[7], x[8], x[9], x[10], x[11], x[12], x[13], x[14], x[15]))
    }

    /// What's already in the log, so it can be passed over without opening its file again.
    public struct Known: Sendable {
        var keys: Set<String>, ids: Set<UUID>
        public init(runs: [Run] = [], sessions: [GymSession] = []) {
            keys = Set(runs.compactMap(\.key))
            ids = Set(runs.map(\.id)).union(sessions.map(\.id))
        }
        public func has(_ key: String) -> Bool { keys.contains(key) || ids.contains(Import.id(for: key)) }
    }

    /// When a run was and how far it went, which is enough to know it again.
    public struct Outline: Hashable, Sendable {
        public var start: Date
        public var elapsed: TimeInterval
        public var distance: Double
        public init(start: Date, elapsed: TimeInterval, distance: Double) { self.start = start; self.elapsed = elapsed; self.distance = distance }
        public init(_ run: Run, _ digest: Digest) { self.init(start: run.start, elapsed: digest.elapsed, distance: digest.distance) }
        var claim: Claim { .init(start: start.timeIntervalSince1970, end: start.timeIntervalSince1970 + elapsed, worth: 0) }
        public init(_ brought: Brought) { self.init(brought.run, Digest(outlineOf: brought)) }
    }

    /// Whether what's already here covers most of the time a new one took, whoever recorded it.
    public static func isHere(_ new: Outline, among old: [Outline]) -> Bool {
        covered(new.claim, by: old.map(\.claim)) >= 0.6 || old.contains { sameRun(new, $0) }
    }

    /// Whether two recordings are of the same run, say one from the watch and one from an export.
    /// They have to cover mostly the same time, and nearly the same distance when both have one.
    public static func sameRun(_ a: Outline, _ b: Outline) -> Bool {
        let short = min(a.elapsed, b.elapsed), long = max(a.elapsed, b.elapsed)
        let from = max(a.start, b.start), to = min(a.start + a.elapsed, b.start + b.elapsed), shared = to.timeIntervalSince(from)
        // A run typed in by hand may have a start and no length.
        guard short > 0 else { return shared >= -60 && near(a.distance, b.distance) }
        return shared >= short * 0.8 && shared >= long * 0.6 && near(a.distance, b.distance)
    }

    private static func near(_ a: Double, _ b: Double) -> Bool { a <= 0 || b <= 0 || abs(a - b) <= max(a, b) * 0.1 + 100 }
}

private extension Digest {
    /// Only what an outline needs, without looking for records.
    init(outlineOf b: Brought) {
        self.init()
        let track = Track(b.fixes, pauses: b.run.pauses)
        distance = track.distance > 0 ? track.distance : b.run.told?.distance ?? 0
        elapsed = track.distance > 0 ? track.elapsed : b.run.told?.elapsed ?? 0
    }
}

extension Library {
    /// Keeps something that was brought in. What's already here is never written over, so your own changes to it stay.
    /// - Returns: false if it was here before.
    @discardableResult
    public func add(_ item: Import.Item) throws -> Bool {
        switch item {
        case .run(let b):
            guard !FileManager.default.fileExists(atPath: folder(b.run.id).appending(path: "run.json").path) else { return false }
            try save(b.run, fixes: b.fixes, beats: b.beats)
        case .gym(let g):
            guard !FileManager.default.fileExists(atPath: gymFolder.appending(path: "\(g.session.id.uuidString).json").path) else { return false }
            var session = g.session
            if session.note.isEmpty { session.note = g.note }
            session.key = g.key
            try save(session)
        }
        return true
    }
}
