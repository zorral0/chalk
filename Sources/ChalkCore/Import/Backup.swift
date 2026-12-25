import Foundation

/// Your whole library in one zip. Inside are the same plain files the app keeps, so it can be read without the app too.
public struct Backup: Sendable {
    /// Goes first in the zip, so a backup can be told from any other one.
    private struct Label: Codable { var version: Int, made: Date, runs, sessions: Int }
    private static let labelName = "chalk-backup.json"
    private static let version = 1

    /// Which one stays when something is both in the backup and in the library.
    public enum Winner: Sendable { case library, backup }

    public struct Result: Hashable, Sendable {
        public var runs = 0, sessions = 0
        /// Runs and sessions that were here already and stayed as they were.
        public var alreadyHere = 0
        /// Runs and sessions in the backup that couldn't be read, so they were left out.
        public var unreadable = 0
        public init() {}
    }

    public let made: Date
    public let runs, sessions: Int
    private let zip: Zip
    private let base: String

    // MARK: Making one

    /// "Chalk 2026-12-23.zip"
    public static func name(_ date: Date = .now) -> String {
        "Chalk " + date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()) + ".zip"
    }

    /// Writes beside where it's going and moves it there once it's whole, so there's never half a backup under the real name.
    /// - Parameter progress: from 0 to 1. Cancel the task it runs in to stop it.
    public static func write(_ library: Library, to url: URL, progress: (Double) -> Void = { _ in }) throws {
        let files = FileManager.default, from = library.root
        var names: [String] = []
        if let all = files.enumerator(atPath: from.path) {
            for case let name as String in all where all.fileAttributes?[.type] as? FileAttributeType == .typeRegular {
                // Hidden files belong to the system.
                if !name.split(separator: "/").contains(where: { $0.hasPrefix(".") }), from.appending(path: name).standardizedFileURL != url.standardizedFileURL { names.append(name) }
            }
        }
        names.sort()
        let label = Label(version: version, made: .now, runs: names.filter(isRun).count, sessions: names.filter(isSession).count)

        let draft = url.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).zip")
        defer { try? files.removeItem(at: draft) }
        let zip = try ZipWriter(draft)
        do {
            try zip.add(labelName, JSONEncoder().encode(label), packed: false)
            for (i, name) in names.enumerated() {
                do { try autoreleasepool { try zip.add(name, from: from.appending(path: name)) } }
                // Something deleted while the backup was running isn't a reason to lose the rest.
                catch where !files.fileExists(atPath: from.appending(path: name).path) { continue }
                progress(Double(i + 1) / Double(names.count + 1))
            }
            try zip.finish()
        } catch let error as CocoaError where error.code == .fileWriteOutOfSpace { throw Import.Problem.noRoom }
        // It only counts if it opens again.
        _ = try Backup(Zip(draft))
        if files.fileExists(atPath: url.path) { _ = try files.replaceItemAt(url, withItemAt: draft) } else { try files.moveItem(at: draft, to: url) }
        progress(1)
    }

    /// A run that was cut keeps its whole self in a folder inside its own, which isn't another run.
    private static func isRun(_ name: String) -> Bool { name.hasPrefix("Runs/") && name.hasSuffix("/run.json") && name.split(separator: "/").count == 3 }
    private static func isSession(_ name: String) -> Bool { name.hasPrefix("Gym/") && name.hasSuffix(".json") && name.split(separator: "/").count == 2 }

    // MARK: Opening one

    static func isOne(_ zip: Zip) -> Bool { label(in: zip) != nil }

    /// It may have been unzipped and zipped again inside a folder of its own.
    private static func label(in zip: Zip) -> Zip.Entry? {
        zip.entries.lazy.filter { ($0.name == labelName || $0.name.hasSuffix("/" + labelName)) && !$0.name.hasPrefix("__MACOSX/") }.min { $0.name.count < $1.name.count }
    }

    public init(_ url: URL) throws { try self.init(Zip(url)) }

    init(_ zip: Zip) throws {
        guard let entry = Self.label(in: zip) else { throw Import.Problem.notABackup }
        // Read loosely, so a newer kind of backup can still say that it's newer.
        guard let about = try JSONSerialization.jsonObject(with: zip.data(entry, limit: 1 << 16)) as? [String: Any], let version = about["version"] as? Int else { throw Import.Problem.notABackup }
        guard version <= Self.version else { throw Import.Problem.newerBackup }
        base = String(entry.name.dropLast(Self.labelName.count))
        self.zip = zip
        made = Date(timeIntervalSinceReferenceDate: about["made"] as? Double ?? 0)
        runs = max(0, about["runs"] as? Int ?? 0)
        sessions = max(0, about["sessions"] as? Int ?? 0)

        var seen = Set<String>()
        for e in zip.entries where e.name.hasPrefix(base) {
            // Two names that differ only in capitals are one file on most disks.
            guard let safe = Zip.safe(e.name), !e.isLink, seen.insert(safe.lowercased()).inserted else { throw Import.Problem.unsafe }
        }
    }

    // MARK: Putting it back

    /// Unpacks everything beside the library and checks it before touching anything. If any of it is damaged, the library stays as it was.
    /// Then things move in one at a time, each whole, so stopping halfway leaves a library that works, and doing it again finishes the job.
    /// Nothing that's only in the library is ever removed.
    public func restore(into library: Library, keeping winner: Winner = .library, progress: (Double) -> Void = { _ in }) throws -> Result {
        let files = FileManager.default
        try files.createDirectory(at: library.root, withIntermediateDirectories: true)
        // On the same disk, so moving in is instant.
        let bench = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: library.root, create: true)
        defer { try? files.removeItem(at: bench) }

        let wanted = zip.entries.filter { $0.name.hasPrefix(base) && !$0.isFolder && !$0.name.hasPrefix("__MACOSX/") && $0.name != base + Self.labelName }
        for (i, e) in wanted.enumerated() {
            try autoreleasepool { try zip.unpack(e, into: bench) }
            progress(Double(i + 1) / Double(wanted.count) * 0.9)
        }
        let new = Library(base.isEmpty ? bench : bench.appending(path: base))
        var result = Result()

        // Each run is a folder that belongs together.
        for folder in Self.inside(new.runsFolder) {
            guard let id = UUID(uuidString: folder.lastPathComponent), Self.read(Run.self, folder.appending(path: "run.json"))?.id == id else { result.unreadable += 1; continue }
            let isHere = Self.read(Run.self, library.folder(id).appending(path: "run.json")) != nil
            if isHere, winner == .library { result.alreadyHere += 1; continue }
            try Self.place(folder, library.folder(id))
            result.runs += 1
        }
        for file in Self.inside(new.gymFolder) where file.pathExtension == "json" {
            let to = library.gymFolder.appending(path: file.lastPathComponent)
            guard let session = Self.read(GymSession.self, file), file.lastPathComponent == "\(session.id.uuidString).json" else { result.unreadable += 1; continue }
            if winner == .library, Self.read(GymSession.self, to) != nil { result.alreadyHere += 1; continue }
            try Self.place(file, to)
            result.sessions += 1
        }
        // What was in the bin goes back in the bin, unless it's alive here.
        for item in Self.inside(new.binFolder) {
            let to = library.binFolder.appending(path: item.lastPathComponent), id = item.deletingPathExtension().lastPathComponent.dropFirst(4)
            let alive = [library.runsFolder.appending(path: String(id)), library.gymFolder.appending(path: "\(id).json")]
            if !files.fileExists(atPath: to.path), !alive.contains(where: { files.fileExists(atPath: $0.path) }) {
                try Self.place(item, to)
                // The month it waits starts over.
                try? files.setAttributes([.modificationDate: Date.now], ofItemAtPath: to.path)
            }
        }
        // Settings, routines, and whatever else the app keeps by now.
        let done: Set = [new.runsFolder.lastPathComponent, new.gymFolder.lastPathComponent, new.binFolder.lastPathComponent]
        for name in (files.enumerator(atPath: new.root.path)?.allObjects as? [String] ?? []) where !done.contains(String(name.prefix { $0 != "/" })) {
            let from = new.root.appending(path: name), to = library.root.appending(path: name)
            var isFolder: ObjCBool = false
            guard files.fileExists(atPath: from.path, isDirectory: &isFolder), !isFolder.boolValue else { continue }
            if files.fileExists(atPath: to.path) {
                if let both = Self.joined(from, to, winner) { try both.write(to: to, options: .atomic); continue }
                if winner == .library { continue }
            }
            try Self.place(from, to)
        }
        progress(1)
        return result
    }

    private static func inside(_ folder: URL) -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).sorted { $0.path < $1.path } }
    private static func read<T: Decodable>(_ type: T.Type, _ url: URL) -> T? { autoreleasepool { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) } } }

    /// The old one, if there is one, goes only when the new one is in its place.
    private static func place(_ from: URL, _ to: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        if files.fileExists(atPath: to.path) { _ = try files.replaceItemAt(to, withItemAt: from) } else { try files.moveItem(at: from, to: to) }
    }

    /// Two lists of things with ids become one list with everything in it. Nothing if either isn't such a list, or if the winner has it all.
    private static func joined(_ backup: URL, _ library: URL, _ winner: Winner) -> Data? {
        func list(_ url: URL) -> [[String: Any]]? {
            guard let all = (try? Data(contentsOf: url)).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [[String: Any]], !all.isEmpty, all.allSatisfy({ $0["id"] is String }) else { return nil }
            return all
        }
        guard let old = list(library), let new = list(backup) else { return nil }
        let (first, second) = winner == .library ? (old, new) : (new, old), ids = Set(first.compactMap { $0["id"] as? String })
        let more = second.filter { !ids.contains($0["id"] as? String ?? "") }
        return more.isEmpty ? nil : try? JSONSerialization.data(withJSONObject: first + more)
    }
}
