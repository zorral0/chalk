import ChalkCore
import Foundation

/// One run or gym session on the watch: about.json, and for a run track.csv and heart.csv, in a folder of their own.
/// Every reading and every set is written as it happens, so a crash costs a second at most.
@MainActor final class Recording {
    struct About: Codable {
        /// One or the other.
        var run: Run?
        var gym: GymFlow?
        /// The gym session as it goes in the log.
        var session: GymSession?

        var coach: Coach?
        /// What you set out to do, and every number so far.
        var plan: RunPlan?
        var board: Board?
        var pausedAt: TimeInterval?
        /// Meters from your steps, for a run without GPS.
        var steps = 0.0
        var usesSteps = false
        /// Over, but not yet asked how it felt.
        var ended: Date?
        /// Ready to send.
        var isFinished = false
        var changed = Date.now
    }

    nonisolated static let folder = URL.documentsDirectory.appending(path: "Recordings")

    let id: UUID
    let place: URL
    private(set) var about: About
    private var track, heart: FileHandle?

    init(_ about: About, id: UUID) throws {
        self.id = id
        self.about = about
        place = Self.folder.appending(path: id.uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try write()
        if about.run != nil {
            for name in ["track.csv", "heart.csv"] { try Data().write(to: place.appending(path: name)) }
            try open()
        }
    }

    private init?(at place: URL) {
        guard let id = UUID(uuidString: place.lastPathComponent), let data = try? Data(contentsOf: place.appending(path: "about.json")), let about = try? JSONDecoder().decode(About.self, from: data) else { return nil }
        (self.id, self.place, self.about) = (id, place, about)
        if about.run != nil, !about.isFinished { try? open() }
    }

    static func all() -> [Recording] { ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).compactMap { Recording(at: $0) } }

    func add(_ fix: Fix) { try? track?.write(contentsOf: Data(Lines.fix(fix).utf8)) }
    func add(_ beat: Beat) { try? heart?.write(contentsOf: Data(Lines.beat(beat).utf8)) }

    /// Changes what's kept beside the readings, and writes it down.
    func keep(_ change: (inout About) -> Void) {
        change(&about)
        about.changed = .now
        try? write()
    }

    nonisolated var fixes: [Fix] { Lines.fixes(place.appending(path: "track.csv")) }
    nonisolated var beats: [Beat] { Lines.beats(place.appending(path: "heart.csv")) }

    /// Closes it for good. What's missing, such as how it felt, stays missing.
    /// - Parameter distance: meters off the treadmill's own screen.
    func finish(effort: Double? = nil, distance: Double? = nil) {
        try? track?.close()
        try? heart?.close()
        (track, heart) = (nil, nil)
        let end = about.ended ?? about.changed
        if var run = about.run {
            run.effort = effort
            run.form = about.board?.form
            if about.usesSteps {
                let elapsed = max(0, end.timeIntervalSince(run.start))
                run.told = .init(distance: distance ?? about.steps, moving: max(0, elapsed - run.pauses.reduce(0) { $0 + $1.length }), elapsed: elapsed)
            }
            keep { $0.run = run; $0.isFinished = true; $0.board = nil; $0.plan = nil }
        } else if let gym = about.gym {
            var session = gym.finished(at: end, effort: effort)
            session.pulse = about.board.flatMap { Pulse($0) }
            keep { $0.session = session; $0.board = nil; $0.isFinished = true }
        }
    }

    /// Nothing in it worth keeping.
    var isEmpty: Bool {
        if about.run != nil { return about.steps < 20 && Track(fixes, pauses: about.run?.pauses ?? []).distance < 20 }
        return !(about.gym?.hasDone ?? false)
    }

    func delete() {
        try? track?.close()
        try? heart?.close()
        try? FileManager.default.removeItem(at: place)
    }

    /// Squeezed into one file for the phone.
    nonisolated func packed(_ about: About) throws -> URL {
        let file = place.appending(path: "packed")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        if let run = about.run { try Wire.pack(WatchParcel.run(run, fixes: fixes, beats: beats)).write(to: file, options: .atomic) }
        else if let session = about.session { try Wire.pack(WatchParcel.session(session)).write(to: file, options: .atomic) }
        return file
    }

    private func write() throws { try JSONEncoder().encode(about).write(to: place.appending(path: "about.json"), options: .atomic) }

    private func open() throws {
        track = try FileHandle(forWritingTo: place.appending(path: "track.csv"))
        heart = try FileHandle(forWritingTo: place.appending(path: "heart.csv"))
        // A crash can cut the last line short. Ending it keeps the next one whole.
        for h in [track, heart] { if let end = try h?.seekToEnd(), end > 0 { try h?.write(contentsOf: Data([10])) } }
    }
}
