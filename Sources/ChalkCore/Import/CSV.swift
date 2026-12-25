import Foundation

/// Goes through a CSV one row at a time. Quotes, doubled quotes, and commas and line breaks inside them all work.
struct CSV: Sequence, IteratorProtocol {
    private let bytes: [UInt8]
    private let comma: UInt8
    private var at = 0
    /// Nobody's list has more columns than this. A broken file might.
    private static let widest = 500

    init(_ data: Data) {
        // Excel sometimes saves in UTF-16.
        let wide = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        bytes = wide ? Array((String(data: data, encoding: .utf16) ?? "").utf8) : [UInt8](data)
        at = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        // In countries that write 1,5 a spreadsheet saves with semicolons.
        let first = bytes[at...].prefix { $0 != 10 && $0 != 13 }
        comma = first.lazy.filter { $0 == UInt8(ascii: ";") }.count > first.lazy.filter { $0 == UInt8(ascii: ",") }.count ? UInt8(ascii: ";") : UInt8(ascii: ",")
    }

    /// The next row that isn't blank.
    mutating func next() -> [String]? {
        while at < bytes.count {
            let row = line()
            if row.count > 1 || row.first?.isEmpty == false { return row }
        }
        return nil
    }

    private mutating func line() -> [String] {
        var row: [String] = [], cell: [UInt8] = [], start = at, isQuoted = false
        // Plain cells are cut straight out. Only quoted ones are put together letter by letter.
        func end(_ stop: Int) {
            guard row.count < Self.widest else { cell = []; return }
            row.append(String(decoding: isQuoted ? cell[...] : bytes[start..<stop], as: UTF8.self))
            cell = []
        }
        while at < bytes.count {
            let b = bytes[at]
            if b == UInt8(ascii: "\""), at == start || isQuoted {
                isQuoted = true
                at += 1
                while at < bytes.count {
                    if bytes[at] == UInt8(ascii: "\"") {
                        guard at + 1 < bytes.count, bytes[at + 1] == UInt8(ascii: "\"") else { break }
                        at += 1
                    }
                    cell.append(bytes[at])
                    at += 1
                }
                at = Swift.min(at + 1, bytes.count)
            } else if b == comma {
                end(at)
                at += 1
                (start, isQuoted) = (at, false)
            } else if b == 10 || b == 13 {
                end(at)
                at += b == 13 && at + 1 < bytes.count && bytes[at + 1] == 10 ? 2 : 1
                return row
            } else {
                if isQuoted { cell.append(b) }
                at += 1
            }
        }
        end(at)
        return row
    }
}
