import Foundation

/// Everything on disk, as plain files you could read without the app: a folder for each run with run.json, track.csv and heart.csv, and a file for each gym session.
public struct Library: Sendable {
    public let root: URL
    public init(_ root: URL) { self.root = root }

    var runsFolder: URL { root.appending(path: "Runs") }
    var gymFolder: URL { root.appending(path: "Gym") }
    var binFolder: URL { root.appending(path: "Deleted") }
    func folder(_ id: UUID) -> URL { runsFolder.appending(path: id.uuidString) }

    // MARK: Runs

    public func runs() -> [Run] {
        let all = (try? FileManager.default.contentsOfDirectory(at: runsFolder, includingPropertiesForKeys: nil)) ?? []
        return all.compactMap { read(Run.self, $0.appending(path: "run.json")) }.sorted { $0.start > $1.start }
    }

    public func save(_ run: Run) throws { try write(run, folder(run.id).appending(path: "run.json")) }

    public func save(_ run: Run, fixes: [Fix], beats: [Beat]) throws {
        let f = folder(run.id)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        // The readings go first, so there's never a run on the list with nothing in it.
        if !fixes.isEmpty { try Data(fixes.map(Lines.fix).joined().utf8).write(to: f.appending(path: "track.csv"), options: .atomic) }
        if !beats.isEmpty { try Data(beats.map(Lines.beat).joined().utf8).write(to: f.appending(path: "heart.csv"), options: .atomic) }
        try? FileManager.default.removeItem(at: f.appending(path: "digest.json"))
        try save(run)
    }

    public func fixes(_ id: UUID) -> [Fix] { Lines.fixes(folder(id).appending(path: "track.csv")) }
    public func beats(_ id: UUID) -> [Beat] { Lines.beats(folder(id).appending(path: "heart.csv")) }
    public func track(_ run: Run) -> Track { Track(fixes(run.id), pauses: run.pauses).matching(run.told) }

    /// The kept one if it's still good, or a new one.
    public func digest(_ run: Run) -> Digest {
        let file = folder(run.id).appending(path: "digest.json")
        if let kept = read(Digest.self, file), kept.version == Digest.current { return kept }
        let new = Digest(run, track: track(run), beats: beats(run.id))
        try? write(new, file)
        return new
    }

    public func forgetDigest(_ id: UUID) { try? FileManager.default.removeItem(at: folder(id).appending(path: "digest.json")) }

    /// Before a run is cut, everything about it is set aside once, so the cut can be undone at any time.
    public func keepFirst(_ id: UUID) throws {
        let f = folder(id), to = f.appending(path: "first")
        guard !FileManager.default.fileExists(atPath: to.path) else { return }
        let making = f.appending(path: "first-making")
        try? FileManager.default.removeItem(at: making)
        try FileManager.default.createDirectory(at: making, withIntermediateDirectories: true)
        for name in ["run.json", "track.csv", "heart.csv"] where FileManager.default.fileExists(atPath: f.appending(path: name).path) { try FileManager.default.copyItem(at: f.appending(path: name), to: making.appending(path: name)) }
        try FileManager.default.moveItem(at: making, to: to)
    }
    public func hasFirst(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: folder(id).appending(path: "first").path) }
    public func dropFirst(_ id: UUID) { try? FileManager.default.removeItem(at: folder(id).appending(path: "first")) }
    public func first(_ id: UUID) -> (run: Run, fixes: [Fix], beats: [Beat])? {
        let f = folder(id).appending(path: "first")
        return read(Run.self, f.appending(path: "run.json")).map { ($0, Lines.fixes(f.appending(path: "track.csv")), Lines.beats(f.appending(path: "heart.csv"))) }
    }

    /// Deleted things wait a month in their own folder, so a slip can be undone.
    public func delete(run id: UUID) throws { try bin(folder(id), as: "run-\(id.uuidString)") }
    public func restore(run id: UUID) throws { try move(binFolder.appending(path: "run-\(id.uuidString)"), folder(id)) }
    public func delete(session id: UUID) throws { try bin(gymFolder.appending(path: "\(id.uuidString).json"), as: "gym-\(id.uuidString).json") }
    public func restore(session id: UUID) throws { try move(binFolder.appending(path: "gym-\(id.uuidString).json"), gymFolder.appending(path: "\(id.uuidString).json")) }

    public func emptyOldBin(days: Double = 30, now: Date = .now) {
        let all = (try? FileManager.default.contentsOfDirectory(at: binFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for f in all where (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map({ now.timeIntervalSince($0) > days * 86400 }) ?? false { try? FileManager.default.removeItem(at: f) }
    }

    // MARK: Gym

    public func sessions() -> [GymSession] {
        let all = (try? FileManager.default.contentsOfDirectory(at: gymFolder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "json" }.compactMap { read(GymSession.self, $0) }.sorted { $0.start > $1.start }
    }
    public func save(_ session: GymSession) throws { try write(session, gymFolder.appending(path: "\(session.id.uuidString).json")) }

    // MARK: Everything small

    /// One thing in one file, such as your settings or your routines.
    public func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? { read(type, root.appending(path: "\(name).json")) }
    public func keep<T: Encodable>(_ value: T, _ name: String) throws { try write(value, root.appending(path: "\(name).json")) }
    public func drop(_ name: String) { try? FileManager.default.removeItem(at: root.appending(path: "\(name).json")) }

    // MARK: Files

    private func read<T: Decodable>(_ type: T.Type, _ url: URL) -> T? { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) } }

    private func write<T: Encodable>(_ value: T, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }

    private func bin(_ from: URL, as name: String) throws {
        try move(from, binFolder.appending(path: name))
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: binFolder.appending(path: name).path)
    }

    private func move(_ from: URL, _ to: URL) throws {
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: to) }
        try FileManager.default.moveItem(at: from, to: to)
    }
}

/// One reading to a line, so a recording can be added to as it happens and a half-written last line costs one second.
public enum Lines {
    public static func fix(_ f: Fix) -> String { String(format: "%.2f,%.7f,%.7f,%@,%.1f\n", f.time, f.latitude, f.longitude, f.altitude.map { String(format: "%.1f", $0) } ?? "", f.accuracy) }
    public static func beat(_ b: Beat) -> String { String(format: "%.1f,%.0f\n", b.time, b.rate) }

    public static func fixes(_ url: URL) -> [Fix] {
        rows(url).compactMap { r in
            guard r.count == 5, let t = Double(r[0]), let lat = Double(r[1]), let lon = Double(r[2]), let acc = Double(r[4]), abs(lat) <= 90, abs(lon) <= 180 else { return nil }
            return Fix(time: t, latitude: lat, longitude: lon, altitude: Double(r[3]), accuracy: acc)
        }
    }

    public static func beats(_ url: URL) -> [Beat] {
        rows(url).compactMap { r in
            guard r.count == 2, let t = Double(r[0]), let rate = Double(r[1]) else { return nil }
            return Beat(time: t, rate: rate)
        }
    }

    private static func rows(_ url: URL) -> [[Substring]] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map { $0.split(separator: ",", omittingEmptySubsequences: false) }
    }
}
