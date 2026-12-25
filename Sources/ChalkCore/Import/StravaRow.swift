import Foundation

/// One line of the list in your own Strava export. The rest of the export, such as messages and contacts, is never opened.
struct StravaRow: Sendable {
    var id: String
    var type: String
    var sport: Recording.Sport
    var isIndoor: Bool
    var isRace = false
    var date: TimeInterval?
    var name, note, shoe, file: String?
    var distance, moving, elapsed, climb, averageRate, highestRate, effort: Double?
    var key: String { "strava:\(id)" }

    /// - Returns: the rows, how many lines made no sense, and whether the kinds of activity are in English.
    static func all(_ data: Data) throws -> (rows: [StravaRow], broken: Int, isEnglish: Bool) {
        var csv = CSV(data)
        guard let head = csv.next(), let columns = Columns(head) else { throw Import.Problem.noList }
        var out: [StravaRow] = [], seen = Set<String>(), broken = 0
        while let line = csv.next() {
            guard let row = StravaRow(line, columns) else { broken += 1; continue }
            if seen.insert(row.id).inserted { out.append(row) }
            // Ten a day for fifty years.
            guard out.count < 200_000 else { throw Import.Problem.tooBig }
        }
        return (out, broken, columns.isEnglish)
    }

    private init?(_ line: [String], _ c: Columns) {
        /// An empty cell is missing, not zero.
        func text(_ i: Int?) -> String? {
            guard let i, line.indices.contains(i) else { return nil }
            let t = line[i].trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        func number(_ i: Int?) -> Double? { text(i).flatMap(Self.number).flatMap { $0 > 0 ? $0 : nil } }
        guard let id = text(c.id), id.utf8.count <= 20, id.utf8.allSatisfy({ (48...57).contains($0) }), line.count > c.type else { return nil }
        self.id = id
        type = text(c.type) ?? ""
        (sport, isIndoor) = Recording.Sport.named(type)
        date = text(c.date).flatMap(Self.date)
        name = text(c.name)
        shoe = text(c.gear)
        // Without a name for the column, a recording still gives itself away.
        file = (text(c.file) ?? (c.file == nil ? line.first { $0.hasPrefix("activities/") } : nil)).flatMap { $0.hasPrefix("activities/") ? Zip.safe($0) : nil }
        moving = number(c.moving)
        elapsed = number(c.elapsed)
        climb = number(c.climb)
        averageRate = number(c.averageRate)
        highestRate = number(c.highestRate) ?? number(c.laterHighestRate)
        effort = number(c.effort).flatMap { (1...10).contains($0) ? $0 : nil }
        isRace = text(c.race).map { $0.lowercased() == "true" || Self.number($0) == 1 } ?? false
        distance = number(c.distance).map { d in
            // Old exports have one distance, in kilometers. A believable speed tells which this is.
            guard !c.hasMeters, let time = moving ?? elapsed else { return d }
            return d / time < 0.3 ? d * 1000 : d
        }
        // Totals for lifting have nowhere else to go.
        let lifted = [(number(c.sets), "sets"), (number(c.reps), "reps"), (number(c.weight), "kg")].compactMap { x, unit in x.flatMap { $0 < 1_000_000 ? "\(Int($0.rounded())) \(unit)" : nil } }
        note = [text(c.description), text(c.privateNote), sport == .strength && !lifted.isEmpty ? lifted.joined(separator: ", ") : nil].compactMap { $0 }.joined(separator: "\n")
    }

    /// Puts what the row says together with what its file says. The file knows best when it happened, and the row what it was called and what you corrected.
    func recording(_ file: Recording?, problem: Import.Problem?) -> Recording {
        var r = file ?? Recording()
        if case .run = sport { r.sport = .run } else if case .strength = sport { r.sport = .strength }
        r.isIndoor = r.isIndoor || isIndoor
        r.isRace = isRace
        (r.name, r.shoe) = (name, shoe)
        r.note = note.flatMap { $0.isEmpty ? nil : $0 } ?? r.note
        r.distance = distance ?? r.distance
        r.moving = moving ?? r.moving
        r.elapsed = r.elapsed ?? elapsed
        r.climb = climb ?? r.climb
        r.averageRate = averageRate ?? r.averageRate
        r.highestRate = highestRate ?? r.highestRate
        r.effort = effort ?? r.effort
        r.problem = problem ?? r.problem
        return r
    }

    /// Which column holds what. Names repeat, and they follow the language of the account.
    struct Columns {
        let isEnglish: Bool
        private(set) var id = 0, date = 1, name = 2, type = 3, description: Int? = 4
        private(set) var file, elapsed, moving, distance, climb, averageRate, highestRate, laterHighestRate, effort, race, gear, privateNote, weight, sets, reps: Int?
        /// The later distance is in meters. The first one is rounded, for reading.
        private(set) var hasMeters = false

        init?(_ head: [String]) {
            let names = head.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            func first(_ n: String) -> Int? { names.firstIndex(of: n) }
            func last(_ n: String) -> Int? { names.lastIndex(of: n) }
            isEnglish = first("activity id") != nil && first("activity type") != nil
            guard names.count >= 5 else { return nil }

            if isEnglish {
                id = first("activity id")!; type = first("activity type")!
                date = first("activity date") ?? 1; name = first("activity name") ?? 2; description = first("activity description")
                file = first("filename")
                elapsed = last("elapsed time"); distance = last("distance"); hasMeters = first("distance") != last("distance")
                moving = last("moving time"); climb = first("elevation gain")
                highestRate = first("max heart rate"); laterHighestRate = last("max heart rate"); averageRate = first("average heart rate")
                effort = first("perceived exertion"); race = first("competition"); gear = first("activity gear"); privateNote = first("activity private note")
                weight = first("total weight lifted"); sets = first("total sets"); reps = first("total reps")
                return
            }
            // In any language, elapsed time and distance come near the start and again two apart, just after the file's name. If they don't, only the first few columns can be trusted.
            guard names.count >= 30, names[5] != names[6], let again = last(names[5]), again > 10, last(names[6]) == again + 2, names.count > again + 16 else { return }
            (file, gear) = (again - 3, again - 4)
            (elapsed, moving, distance, climb, hasMeters) = (again, again + 1, again + 2, again + 5, true)
            (highestRate, averageRate) = (again + 15, again + 16)
            // Only the newer, wider list has these two.
            if names.count >= 80, again == 15 { (privateNote, effort) = (10, again + 28) }
        }
    }

    /// "1234.5", or "1.234,5" where that's how it's written.
    static func number(_ text: String) -> Double? {
        if let x = Double(text) { return x.isFinite ? x : nil }
        let t = text.filter { !$0.isWhitespace && $0 != "’" && $0 != "'" }
        guard t.utf8.count < 40, let comma = t.lastIndex(of: ",") else { return Double(t).flatMap { $0.isFinite ? $0 : nil } }
        let plain = t.lastIndex(of: ".").map { $0 > comma } ?? false ? t.replacingOccurrences(of: ",", with: "") : t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        return Double(plain).flatMap { $0.isFinite ? $0 : nil }
    }

    // MARK: Dates

    /// "Aug 12, 2020, 7:30:00 AM", in whatever order and language. It has no time zone and is taken as GMT, which is how Strava seems to write it.
    static func date(_ text: String) -> TimeInterval? {
        guard text.utf8.count < 100 else { return nil }
        let t = text.lowercased()
        let n = t.split { !("0"..."9").contains($0) }.compactMap { Int($0) }
        let words = t.split { !$0.isLetter }.map { $0.folding(options: .diacriticInsensitive, locale: nil) }
        var clock: ArraySlice<Int>, y: Int, m: Int, d: Int
        if let month = words.lazy.compactMap({ months[$0] }).first, n.count >= 4 {
            (y, m, d) = n[0] > 31 ? (n[0], month, n[1]) : (n[1], month, n[0])
            clock = n[2...]
        } else {
            guard n.count >= 5 else { return nil }
            // Year first in Japan, day first nearly everywhere else.
            (y, m, d) = n[0] > 31 ? (n[0], n[1], n[2]) : n[1] > 12 ? (n[2], n[0], n[1]) : (n[2], n[1], n[0])
            clock = n[3...]
        }
        guard clock.count >= 2, var h = clock.first else { return nil }
        let half = words.joined()
        let isAfternoon = half.hasSuffix("pm") || ["午後", "下午", "오후"].contains { t.contains($0) }, isMorning = half.hasSuffix("am") || ["午前", "上午", "오전"].contains { t.contains($0) }
        if isAfternoon, h < 12 { h += 12 } else if isMorning, h == 12 { h = 0 }
        clock = clock.dropFirst()
        return Clock.seconds(y, m, d, h, clock.first!, Double(clock.dropFirst().first ?? 0))
    }

    private static let months: [String: Int] = {
        var out: [String: Int] = [:]
        for language in ["en_US", "en_GB", "de", "fr", "es", "it", "pt", "nl", "sv", "da", "nb", "fi", "pl", "cs", "ru", "tr", "id", "hu"] {
            let f = DateFormatter()
            f.locale = Locale(identifier: language)
            for names in [f.monthSymbols, f.shortMonthSymbols, f.standaloneMonthSymbols, f.shortStandaloneMonthSymbols] {
                for (i, name) in (names ?? []).enumerated() where i < 12 {
                    let plain = name.lowercased().filter(\.isLetter).folding(options: .diacriticInsensitive, locale: nil)
                    if plain.count > 1, out[plain] == nil { out[plain] = i + 1 }
                }
            }
        }
        return out
    }()
}
