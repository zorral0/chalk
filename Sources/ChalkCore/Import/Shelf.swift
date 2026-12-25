import Foundation

/// A zip or a folder, which look the same from here on. Files are opened only when asked for by name.
struct Shelf: Sendable {
    private enum Kind: Sendable { case zip(Zip), folder(URL) }
    private let kind: Kind
    /// Strava's list of activities, if there is one.
    let list: String?
    /// The big file in what Apple's Health app exports.
    let health: String?
    /// GPX, TCX and FIT files, for when there's no list.
    let recordings: [String]

    init(_ zip: Zip) {
        kind = .zip(zip)
        let names = zip.entries.lazy.map(\.name).filter { !$0.hasPrefix("__MACOSX/") }
        list = names.filter { $0 == Self.listName || $0.hasSuffix("/" + Self.listName) }.min { $0.count < $1.count }
        health = list == nil ? zip.entries.filter { !$0.name.hasPrefix("__MACOSX/") && Self.isHealth($0.name) }.max { $0.size < $1.size }?.name : nil
        recordings = list == nil && health == nil ? names.filter(Self.isRecording) : []
    }

    init(folder: URL) throws {
        kind = .folder(folder)
        let files = FileManager.default
        // The folder itself, or one inside it when a zip was unpacked into a folder of its own.
        let inside = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        let places = [""] + inside.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }.map { $0.lastPathComponent + "/" }.sorted()
        list = places.map { $0 + Self.listName }.first { files.fileExists(atPath: folder.appending(path: $0).path) }
        health = list == nil ? places.lazy.flatMap { p in ((try? files.contentsOfDirectory(atPath: folder.appending(path: p).path)) ?? []).sorted().map { p + $0 } }
            .first { Self.isHealth(p: folder.lastPathComponent, $0) } : nil
        guard list == nil, health == nil, let all = files.enumerator(atPath: folder.path) else { recordings = []; return }
        var found: [String] = []
        for case let name as String in all where Self.isRecording(name) && found.count < 200_000 { found.append(name) }
        recordings = found.sorted()
    }

    private static let listName = "activities.csv"

    /// The file is named in the phone's language, but its folder isn't. There's a second one for hospitals, which is no use here.
    private static func isHealth(p folder: String = "", _ name: String) -> Bool {
        let parts = "\(folder)/\(name)".lowercased().split(separator: "/")
        guard let file = parts.last, file.hasSuffix(".xml"), !file.hasPrefix("."), !file.hasSuffix("_cda.xml") else { return false }
        return file == "export.xml" || parts.dropLast().last == "apple_health_export"
    }

    static func isRecording(_ name: String) -> Bool {
        guard let file = name.lowercased().split(separator: "/").last, !file.hasPrefix(".") else { return false }
        let parts = file.split(separator: ".")
        return parts.count > 1 && Import.kinds.contains(String(parts.last == "gz" && parts.count > 2 ? parts[parts.count - 2] : parts[parts.count - 1]))
    }

    /// Nothing if there's no such file.
    func data(_ name: String, limit: Int = Import.largest) throws -> Data? {
        switch kind {
        case .zip(let zip):
            guard let e = zip[name] else { return nil }
            return try zip.data(e, limit: limit)
        case .folder(let folder):
            guard let safe = Zip.safe(name) else { throw Import.Problem.unsafe }
            let url = folder.appending(path: safe)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return try Self.data(of: url, limit: limit)
        }
    }

    /// A piece at a time, for what's too big to hold.
    func stream(_ name: String, limit: Int64, _ sink: (UnsafeRawBufferPointer) throws -> Void) throws {
        switch kind {
        case .zip(let zip):
            guard let e = zip[name] else { throw Import.Problem.missingFile }
            try zip.stream(e, limit: limit, sink)
        case .folder(let folder):
            guard let safe = Zip.safe(name) else { throw Import.Problem.unsafe }
            let disk = try Disk(folder.appending(path: safe))
            guard disk.length <= limit else { throw Import.Problem.tooBig }
            var at: Int64 = 0
            while at < disk.length {
                try Task.checkCancellation()
                let piece = try disk.read(at: at, Int(min(1 << 20, disk.length - at)))
                at += Int64(piece.count)
                try piece.withUnsafeBytes(sink)
            }
        }
    }

    static func data(of url: URL, limit: Int = Import.largest) throws -> Data {
        let about = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard about.isRegularFile == true else { throw Import.Problem.cannotOpen }
        guard let size = about.fileSize, size <= limit else { throw Import.Problem.tooBig }
        do { return try Data(contentsOf: url) } catch { throw Import.Problem.cannotOpen }
    }
}
