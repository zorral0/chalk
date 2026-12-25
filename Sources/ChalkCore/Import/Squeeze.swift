import Compression
import Foundation

/// Packs or unpacks a stream a piece at a time, so a big file never has to fit in memory.
final class Squeeze {
    private let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
    private let out = UnsafeMutablePointer<UInt8>.allocate(capacity: room)
    private static let room = 1 << 16

    private(set) var isDone = false

    init(packing: Bool) throws {
        guard compression_stream_init(stream, packing ? COMPRESSION_STREAM_ENCODE : COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            stream.deallocate(); out.deallocate()
            throw Import.Problem.damaged
        }
    }
    deinit {
        compression_stream_destroy(stream)
        stream.deallocate()
        out.deallocate()
    }

    func feed(_ piece: UnsafeRawBufferPointer, last: Bool, _ sink: (UnsafeRawBufferPointer) throws -> Void) throws {
        guard !isDone else { return }
        stream.pointee.src_ptr = piece.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(out)
        stream.pointee.src_size = piece.count
        while true {
            stream.pointee.dst_ptr = out
            stream.pointee.dst_size = Self.room
            let before = stream.pointee.src_size
            let status = compression_stream_process(stream, last ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
            let made = Self.room - stream.pointee.dst_size
            if made > 0 { try sink(UnsafeRawBufferPointer(start: out, count: made)) }
            switch status {
            case COMPRESSION_STATUS_END:
                isDone = true
                return
            case COMPRESSION_STATUS_OK:
                if stream.pointee.src_size == 0, made < Self.room, !last { return }
                // Nothing in, nothing out and not finished: the end is missing.
                if made == 0, stream.pointee.src_size == before { throw Import.Problem.damaged }
            default:
                throw Import.Problem.damaged
            }
        }
    }
}

/// The checksum zip and gzip use, eight bytes at a time.
struct CRC32 {
    private var state: UInt32 = 0xFFFF_FFFF
    var value: UInt32 { ~state }

    private static let table: [UInt32] = {
        var t: [UInt32] = (0..<256).map { i in
            var c = UInt32(i)
            for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
            return c
        }
        for i in 256..<2048 { t.append(t[Int(t[i - 256] & 255)] ^ (t[i - 256] >> 8)) }
        return t
    }()

    mutating func add(_ bytes: UnsafeRawBufferPointer) {
        var c = state, i = 0
        Self.table.withUnsafeBufferPointer { t in
            /// Four bytes through four of the eight tables.
            func four(_ x: UInt32, _ from: Int) -> UInt32 {
                let near = t[from + 768 + Int(x & 255)] ^ t[from + 512 + Int(x >> 8 & 255)]
                return near ^ t[from + 256 + Int(x >> 16 & 255)] ^ t[from + Int(x >> 24)]
            }
            while i + 8 <= bytes.count {
                let a = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: i, as: UInt32.self))
                let b = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: i + 4, as: UInt32.self))
                c = four(a ^ c, 1024) ^ four(b, 0)
                i += 8
            }
            while i < bytes.count { c = t[Int((c ^ UInt32(bytes[i])) & 255)] ^ (c >> 8); i += 1 }
        }
        state = c
    }

    static func of(_ data: Data) -> UInt32 {
        var c = CRC32()
        data.withUnsafeBytes { c.add($0) }
        return c.value
    }
}

enum Gzip {
    static func isOne(_ d: Data) -> Bool { d.count > 2 && d.prefix(3).elementsEqual([0x1F, 0x8B, 8]) }

    /// Unpacks it, but never past `limit` bytes, since a tiny file can hold an endless one.
    static func unpack(_ data: Data, limit: Int = Import.largest) throws -> Data {
        var out = Data()
        try data.withUnsafeBytes { all in
            var at = 0
            // One file can hold several packed pieces, one after another. Anything else after the first is padding.
            while at + 18 <= all.count, all[at] == 0x1F, all[at + 1] == 0x8B, all[at + 2] == 8 {
                try Task.checkCancellation()
                at = try body(all, at)
                var sum = CRC32()
                let squeeze = try Squeeze(packing: false), before = out.count
                try squeeze.feed(UnsafeRawBufferPointer(rebasing: all[at...]), last: true) {
                    guard out.count + $0.count <= limit else { throw Import.Problem.tooBig }
                    sum.add($0)
                    out.append(contentsOf: $0)
                }
                // The system doesn't say where the packed part stopped. The checksum and size come right after it, so finding those both checks the piece and gives the place.
                guard let end = find(sum.value, UInt32(truncatingIfNeeded: out.count - before), in: all, from: at) else { throw Import.Problem.damaged }
                at = end
            }
            guard at > 0 else { throw Import.Problem.damaged }
        }
        return out
    }

    private static func find(_ sum: UInt32, _ size: UInt32, in all: UnsafeRawBufferPointer, from start: Int) -> Int? {
        let want = UInt64(size) << 32 | UInt64(sum)
        guard all.count - 8 >= start else { return nil }
        return (start...(all.count - 8)).first { UInt64(littleEndian: all.loadUnaligned(fromByteOffset: $0, as: UInt64.self)) == want }.map { $0 + 8 }
    }

    /// Where the packed part begins, past the optional name, comment and extras.
    private static func body(_ b: UnsafeRawBufferPointer, _ start: Int) throws -> Int {
        let flags = b[start + 3]
        var at = start + 10
        if flags & 4 != 0 {
            guard at + 2 <= b.count else { throw Import.Problem.damaged }
            at += 2 + Int(b[at]) + Int(b[at + 1]) << 8
        }
        for bit in [UInt8(8), 16] where flags & bit != 0 {
            while at < b.count, b[at] != 0 { at += 1 }
            at += 1
        }
        if flags & 2 != 0 { at += 2 }
        guard at < b.count else { throw Import.Problem.damaged }
        return at
    }
}
