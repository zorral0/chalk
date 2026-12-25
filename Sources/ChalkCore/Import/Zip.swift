import Foundation

/// A file that's read a piece at a time, from anywhere in it, by more than one reader if need be.
final class Disk: Sendable {
    private let file: Int32
    let length: Int64

    init(_ url: URL) throws {
        file = open(url.path, O_RDONLY | O_CLOEXEC)
        guard file >= 0 else { throw Import.Problem.cannotOpen }
        length = Int64(lseek(file, 0, SEEK_END))
    }
    deinit { close(file) }

    /// All of what was asked for, or nothing.
    func read(at: Int64, _ count: Int) throws -> [UInt8] {
        guard at >= 0, count >= 0, at <= length, Int64(count) <= length - at else { throw Import.Problem.cutShort }
        guard count > 0 else { return [] }
        return try [UInt8](unsafeUninitializedCapacity: count) { room, made in
            while made < count {
                let n = pread(file, room.baseAddress! + made, count - made, off_t(at) + off_t(made))
                guard n > 0 else { throw Import.Problem.cannotOpen }
                made += n
            }
        }
    }
}

/// A zip read straight from disk. Only its list of files is kept in memory.
struct Zip: Sendable {
    struct Entry: Sendable {
        var name: String
        var method: UInt16
        var packed, size: Int64
        var crc: UInt32
        var offset: Int64
        var isLocked, isLink: Bool
        var isFolder: Bool { name.hasSuffix("/") }
    }

    let entries: [Entry]
    private let disk: Disk
    private let places: [String: Int]

    /// The list of files may take up this much. That's room for about half a million.
    private static let longestList: Int64 = 64 << 20

    static func isOne(_ url: URL) -> Bool { (try? Disk(url).read(at: 0, 4)).map { $0 == [0x50, 0x4B, 3, 4] || $0 == [0x50, 0x4B, 5, 6] } ?? false }

    init(_ url: URL) throws {
        disk = try Disk(url)
        // The list is found from a marker near the end. With no marker, the end is missing.
        let reach = min(disk.length, 65_557), from = disk.length - reach
        let tail = try disk.read(at: from, Int(reach))
        guard let end = stride(from: tail.count - 22, through: 0, by: -1).first(where: { tail.little($0, 4) == 0x0605_4B50 && $0 + 22 + Int(tail.little($0 + 20, 2)) <= tail.count }) else { throw Import.Problem.cutShort }
        var count = tail.little(end + 10, 2), size = tail.little(end + 12, 4), at = tail.little(end + 16, 4)
        var stop = from + Int64(end)

        // Past 4 GB or 65,535 files the real numbers are in a second marker.
        if count == 0xFFFF || size == 0xFFFF_FFFF || at == 0xFFFF_FFFF, stop >= 76 {
            let pointer = try disk.read(at: stop - 20, 20)
            if pointer.little(0, 4) == 0x0706_4B50 {
                let told = Int64(exactly: pointer.little(8, 8)) ?? -1
                // If something was put in front of the zip, the marker has moved but is still right before its pointer.
                for place in [told, stop - 76] where place >= 0 && place <= disk.length - 56 {
                    let big = try disk.read(at: place, 56)
                    guard big.little(0, 4) == 0x0606_4B50 else { continue }
                    (count, size, at, stop) = (big.little(32, 8), big.little(40, 8), big.little(48, 8), place)
                    break
                }
            }
        }
        guard let size = Int64(exactly: size), let at = Int64(exactly: at), size <= stop, at <= stop - size else { throw Import.Problem.damaged }
        guard size <= Self.longestList else { throw Import.Problem.tooBig }

        let shift = stop - size - at, list = try disk.read(at: stop - size, Int(size))
        var found: [Entry] = [], i = 0
        while i + 46 <= list.count, list.little(i, 4) == 0x0201_4B50 {
            let nameEnd = i + 46 + Int(list.little(i + 28, 2)), extraEnd = nameEnd + Int(list.little(i + 30, 2))
            guard extraEnd <= list.count else { throw Import.Problem.damaged }
            var packed = list.little(i + 20, 4), size = list.little(i + 24, 4), offset = list.little(i + 42, 4)
            // Numbers too big for their place are in the extras, in this order, and only the ones that didn't fit.
            var e = nameEnd
            while e + 4 <= extraEnd {
                let kind = list.little(e, 2), end = e + 4 + Int(list.little(e + 2, 2))
                guard end <= extraEnd else { break }
                if kind == 1 {
                    var p = e + 4
                    func next(_ x: inout UInt64) { if x == 0xFFFF_FFFF, p + 8 <= end { x = list.little(p, 8); p += 8 } }
                    next(&size); next(&packed); next(&offset)
                }
                e = end
            }
            guard let packed = Int64(exactly: packed), let size = Int64(exactly: size), let offset = Int64(exactly: offset), offset <= stop - shift, packed <= stop else { throw Import.Problem.damaged }
            found.append(Entry(name: Self.text(list[(i + 46)..<nameEnd]), method: UInt16(list.little(i + 10, 2)), packed: packed, size: size, crc: UInt32(list.little(i + 16, 4)),
                               offset: offset + shift, isLocked: list[i + 8] & 1 == 1, isLink: list[i + 5] == 3 && list.little(i + 38, 4) >> 28 == 0xA))
            i = extraEnd + Int(list.little(i + 32, 2))
        }
        guard UInt64(found.count) >= count else { throw Import.Problem.damaged }
        entries = found
        places = Dictionary(found.enumerated().map { ($0.element.name, $0.offset) }, uniquingKeysWith: { a, _ in a })
    }

    subscript(_ name: String) -> Entry? { places[name].map { entries[$0] } }

    /// Names are UTF-8 these days. Old Windows zips used the DOS letters.
    private static func text(_ bytes: ArraySlice<UInt8>) -> String {
        String(validating: bytes, as: UTF8.self)
            ?? String(data: Data(bytes), encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosLatinUS.rawValue))))
            ?? String(decoding: bytes, as: UTF8.self)
    }

    // MARK: Reading one

    /// Hands over an entry a piece at a time, and checks it against its size and checksum.
    func stream(_ e: Entry, limit: Int64 = Int64(Import.largest), _ sink: (UnsafeRawBufferPointer) throws -> Void) throws {
        guard !e.isLocked else { throw Import.Problem.locked }
        guard e.size <= limit else { throw Import.Problem.tooBig }
        let head = try disk.read(at: e.offset, 30)
        guard head.little(0, 4) == 0x0403_4B50 else { throw Import.Problem.damaged }
        var at = e.offset + 30 + Int64(head.little(26, 2) + head.little(28, 2)), left = e.packed
        guard at <= disk.length, left <= disk.length - at else { throw Import.Problem.cutShort }

        var sum = CRC32(), made: Int64 = 0
        func take(_ raw: UnsafeRawBufferPointer) throws {
            made += Int64(raw.count)
            // It said how big it is, so anything past that is a trick or a mistake.
            guard made <= e.size else { throw Import.Problem.damaged }
            sum.add(raw)
            try sink(raw)
        }
        let squeeze = e.method == 8 ? try Squeeze(packing: false) : nil
        guard squeeze != nil || e.method == 0 else { throw Import.Problem.damaged }
        repeat {
            try Task.checkCancellation()
            let piece = try disk.read(at: at, Int(min(left, 1 << 18)))
            at += Int64(piece.count)
            left -= Int64(piece.count)
            try piece.withUnsafeBytes { raw in
                if let squeeze { try squeeze.feed(raw, last: left == 0, take) } else { try take(raw) }
            }
        } while left > 0 && squeeze?.isDone != true
        guard made == e.size, sum.value == e.crc, squeeze?.isDone != false else { throw Import.Problem.damaged }
    }

    func data(_ e: Entry, limit: Int = Import.largest) throws -> Data {
        var out = Data()
        try stream(e, limit: Int64(limit)) { out.append(contentsOf: $0) }
        return out
    }

    // MARK: Onto disk

    /// The name with plain slashes, or nothing if it points outside the folder it's unpacked into.
    static func safe(_ name: String) -> String? {
        let parts = name.replacingOccurrences(of: "\\", with: "/").split(separator: "/", omittingEmptySubsequences: false)
        let real = parts.last == "" ? parts.dropLast() : parts[...]
        guard !real.isEmpty, real.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count < 256 && !$0.unicodeScalars.contains { $0.value < 32 } }) else { return nil }
        return real.joined(separator: "/")
    }

    /// The folder has to be new and empty, so nothing already there can be written over or written through.
    func unpack(_ e: Entry, into folder: URL, limit: Int64 = Int64(Import.largest)) throws {
        guard let name = Self.safe(e.name), !e.isLink else { throw Import.Problem.unsafe }
        let to = folder.appending(path: name)
        guard !e.isFolder else { return try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true) }
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        let file = open(to.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard file >= 0 else { throw errno == ENOSPC ? Import.Problem.noRoom : .damaged }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        do {
            try stream(e, limit: limit) { try handle.write(contentsOf: $0) }
            try handle.close()
        } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {
            throw Import.Problem.noRoom
        }
    }
}

extension [UInt8] {
    /// A number of up to eight bytes, smallest first. Past the end it's zero, which no marker is.
    func little(_ at: Int, _ bytes: Int) -> UInt64 {
        guard at >= 0, at + bytes <= count else { return 0 }
        var x: UInt64 = 0
        for i in (0..<bytes).reversed() { x = x << 8 | UInt64(self[at + i]) }
        return x
    }
}

/// Writes a zip a piece at a time. Files past 4 GB and more than 65,535 of them are fine.
final class ZipWriter {
    private let file: FileHandle
    private var at: UInt64 = 0
    private var list = Data()
    private var count: UInt64 = 0

    init(_ url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw Import.Problem.noRoom }
        file = try FileHandle(forWritingTo: url)
    }

    func add(_ name: String, _ data: Data, packed: Bool = true, date: Date = .now) throws {
        var rest = data[...]
        try add(name, size: UInt64(data.count), packed: packed, date: date) { defer { rest = rest.dropFirst(1 << 18) }; return Data(rest.prefix(1 << 18)) }
    }

    func add(_ name: String, from url: URL, packed: Bool = true) throws {
        let from = try FileHandle(forReadingFrom: url), about = try? FileManager.default.attributesOfItem(atPath: url.path)
        defer { try? from.close() }
        try add(name, size: (about?[.size] as? UInt64) ?? 0, packed: packed, date: about?[.modificationDate] as? Date ?? .now) { try from.read(upToCount: 1 << 18) ?? Data() }
    }

    private func add(_ name: String, size expected: UInt64, packed: Bool, date: Date, _ next: () throws -> Data) throws {
        // Decided before the first byte, with room to spare for a file that grows while it's read.
        let name = Data(name.utf8.prefix(65_535)), big = expected > 0xF000_0000, start = at, squeeze = packed ? try Squeeze(packing: true) : nil
        var sum = CRC32(), size: UInt64 = 0
        let head = 30 + UInt64(name.count) + (big ? 20 : 0)
        try file.seek(toOffset: start + head)
        at = start + head
        while true {
            try Task.checkCancellation()
            let piece = try next()
            size += UInt64(piece.count)
            try piece.withUnsafeBytes { raw in
                sum.add(raw)
                guard let squeeze else { try file.write(contentsOf: raw); at += UInt64(raw.count); return }
                try squeeze.feed(raw, last: raw.isEmpty) { try file.write(contentsOf: $0); at += UInt64($0.count) }
            }
            if piece.isEmpty { break }
        }
        let made = at - start - head
        guard big || max(size, made) < 0xFFFF_FFFF else { throw Import.Problem.tooBig }

        // Only now is it known how big it came out, so the head is filled in afterwards.
        var common = Data()
        common.little(big ? 45 : 20, 2); common.little(1 << 11, 2); common.little(packed ? 8 : 0, 2)
        common.little(Self.dos(date), 4); common.little(UInt64(sum.value), 4)
        common.little(big ? 0xFFFF_FFFF : made, 4); common.little(big ? 0xFFFF_FFFF : size, 4)
        common.little(UInt64(name.count), 2)
        var first = Data()
        first.little(0x0403_4B50, 4); first.append(common); first.little(big ? 20 : 0, 2); first.append(name)
        if big { first.little(1, 2); first.little(16, 2); first.little(size, 8); first.little(made, 8) }
        try file.seek(toOffset: start)
        try file.write(contentsOf: first)
        try file.seek(toOffset: at)

        let far = big || start >= 0xFFFF_FFFF
        list.little(0x0201_4B50, 4); list.little(3 << 8 | 45, 2); list.append(common)
        list.little(far ? (big ? 28 : 12) : 0, 2); list.little(0, 2); list.little(0, 2); list.little(0, 2)
        list.little(0o100644 << 16, 4); list.little(far ? 0xFFFF_FFFF : start, 4); list.append(name)
        if far {
            list.little(1, 2); list.little(big ? 24 : 8, 2)
            if big { list.little(size, 8); list.little(made, 8) }
            list.little(start, 8)
        }
        count += 1
    }

    /// Without this the file has no list and nothing can open it.
    func finish() throws {
        var end = Data()
        let size = UInt64(list.count)
        if count >= 0xFFFF || size >= 0xFFFF_FFFF || at >= 0xFFFF_FFFF {
            end.little(0x0606_4B50, 4); end.little(44, 8); end.little(3 << 8 | 45, 2); end.little(45, 2); end.little(0, 8)
            end.little(count, 8); end.little(count, 8); end.little(size, 8); end.little(at, 8)
            end.little(0x0706_4B50, 4); end.little(0, 4); end.little(at + size, 8); end.little(1, 4)
        }
        end.little(0x0605_4B50, 4); end.little(0, 4)
        end.little(min(count, 0xFFFF), 2); end.little(min(count, 0xFFFF), 2)
        end.little(min(size, 0xFFFF_FFFF), 4); end.little(min(at, 0xFFFF_FFFF), 4); end.little(0, 2)
        try file.seek(toOffset: at)
        try file.write(contentsOf: list)
        try file.write(contentsOf: end)
        try file.synchronize()
        try file.close()
    }

    /// Zip keeps the local date and time in two seconds at a time, from 1980.
    private static func dos(_ date: Date) -> UInt64 {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let y = UInt64(min(127, max(0, (c.year ?? 1980) - 1980)))
        let day = y << 9 | UInt64(c.month ?? 1) << 5 | UInt64(c.day ?? 1), time = UInt64(c.hour ?? 0) << 11 | UInt64(c.minute ?? 0) << 5 | UInt64((c.second ?? 0) / 2)
        return day << 16 | time
    }
}

private extension Data {
    mutating func little(_ x: UInt64, _ bytes: Int) { for i in 0..<bytes { append(UInt8(truncatingIfNeeded: x >> (8 * UInt64(i)))) } }
}
