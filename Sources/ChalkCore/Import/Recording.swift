import Foundation

/// Everything a file or a row said, before deciding what it is.
struct Recording: Sendable {
    enum Sport: Equatable, Sendable { case run, strength, other(String), unsaid }

    var sport = Sport.unsaid
    var isIndoor = false, isRace = false
    var name: String?, shoe: String?
    var note = ""
    var start: TimeInterval?
    var fixes: [Fix] = [], beats: [Beat] = [], pauses: [Span] = [], laps: [TimeInterval] = []
    var distance, moving, elapsed, climb, averageRate, highestRate, effort: Double?
    /// Seconds ahead of GMT, only if the file really said.
    var ahead: Int?
    /// The name of the time zone, which almost nothing says.
    var zone: String?
    /// The places are in order but have no times of their own.
    var isLine = false
    var blocks: [Block] = []
    var problem: Import.Problem?

    /// Nearly six days with a reading every second. Past that it isn't a run, and it won't fit in memory.
    static let mostReadings = 500_000

    /// Puts things in order and drops what can't be true.
    mutating func tidy() {
        func fair(_ x: Double?, _ range: ClosedRange<Double>) -> Double? { x.flatMap { range.contains($0) ? $0 : nil } }
        let week = 7 * 86400.0
        (distance, moving, elapsed) = (fair(distance, 0...1_000_000), fair(moving, 0...week), fair(elapsed, 0...week))
        (climb, averageRate, highestRate, effort) = (fair(climb, 0...50_000), fair(averageRate, 20...250), fair(highestRate, 20...250), fair(effort, 0...10))
        var times = fixes.map(\.time) + beats.map(\.time)
        guard !times.isEmpty else { return }
        times.sort()
        // A reading from days away is a clock that hadn't been set yet.
        let middle = times[times.count / 2]
        func near(_ t: Double) -> Bool { abs(t - middle) <= 4 * 86400 }
        // Nobody runs at exactly 0, 0. It's what a watch writes when it doesn't know.
        fixes = fixes.filter { near($0.time) && abs($0.latitude) <= 90 && abs($0.longitude) <= 180 && !($0.latitude == 0 && $0.longitude == 0) }.sorted { $0.time < $1.time }
        for i in fixes.indices { if let h = fixes[i].altitude, !(-500...9000).contains(h) { fixes[i].altitude = nil } }
        beats = beats.filter { near($0.time) && (20...250).contains($0.rate) }.sorted { $0.time < $1.time }
        laps = laps.filter(near).sorted()
        if let s = start, !near(s) { start = nil }

        var kept: [Span] = []
        for p in pauses.filter({ near($0.start) && near($0.end) && $0.length > 0 }).sorted(by: { $0.start < $1.start }) {
            if let last = kept.last, p.start <= last.end { kept[kept.count - 1].end = max(last.end, p.end) } else { kept.append(p) }
        }
        // Every reading is checked against every pause, so a broken file with a million of them would never finish.
        pauses = kept.count > 1000 ? kept.sorted { $0.length > $1.length }.prefix(1000).sorted { $0.start < $1.start } : kept
    }

    /// Lap presses. A watch that laps by itself every kilometer says nothing the splits don't, so those are left out.
    static func pressed(_ laps: [(end: TimeInterval, meters: Double?, seconds: Double?, byHand: Bool)]) -> [TimeInterval] {
        // The last one is the end of the run.
        let inner = laps.sorted { $0.end < $1.end }.dropLast()
        guard let first = inner.first else { return [] }
        if inner.count == 1 { return first.byHand ? [first.end] : [] }
        func even(_ x: [Double?], _ slack: Double) -> Bool { x.allSatisfy { v in v.map { abs($0 - (x[0] ?? 0)) <= slack } ?? false } && (x[0] ?? 0) > 0 }
        if even(inner.map(\.meters), (first.meters ?? 0) * 0.015) || !first.byHand && even(inner.map(\.seconds), 1.5) { return [] }
        return inner.map(\.end)
    }

    /// - Parameters:
    ///   - key: what the place it came from calls it. A file on its own gets one from its start and size.
    ///   - fallback: a start to use when the readings have none.
    func item(key: String? = nil, size: Int = 0, source: Run.Source = .file, fallback: TimeInterval? = nil) throws -> Import.Item {
        var r = self
        r.tidy()
        let first = [r.fixes.first?.time, r.beats.first?.time].compactMap { $0 }.min(), last = [r.fixes.last?.time, r.beats.last?.time].compactMap { $0 }.max()
        let lasted = Swift.max(r.elapsed ?? 0, (last ?? 0) - (first ?? 0))
        guard let start = r.start ?? first ?? fallback, (0..<32_503_680_000).contains(start) else {
            if case .other(let name) = sport { throw Import.Problem.otherSport(name) }
            throw r.distance == nil && lasted == 0 ? Import.Problem.nothingInIt : .noDate
        }
        let key = key ?? "file:\(Int64(start)):\(size)", date = Date(timeIntervalSince1970: start), zone = r.zone.flatMap(TimeZone.init(identifier:)) ?? r.zone(at: date)

        switch sport {
        case .other(let name): throw Import.Problem.otherSport(name)
        case .strength:
            guard source == .strava || lasted > 0 || !r.blocks.isEmpty else { throw Import.Problem.nothingInIt }
            let session = GymSession(id: Import.id(for: key), name: r.name ?? "Gym Session", start: date, end: lasted > 0 ? date + lasted : nil, blocks: r.blocks, effort: r.effort)
            return .gym(BroughtSession(session: session, key: key, note: r.note, beats: r.beats, problem: problem))
        case .run, .unsaid: break
        }

        let track = Track(r.fixes, pauses: r.pauses)
        if sport == .unsaid {
            guard track.distance > 0 else { throw Import.Problem.unsaidSport }
            // The best in the world hold 6 m/s for an hour or so.
            if track.moving > 0, track.distance / track.moving > 6.5 { throw Import.Problem.tooFast }
        }
        let distance = r.distance ?? track.distance
        guard distance > 0 || lasted >= 60 else { throw Import.Problem.nothingInIt }

        var run = Run(id: Import.id(for: key), name: r.name ?? Run.usualName(at: date, zone: zone), start: date, zone: zone.identifier, source: source, key: key, note: r.note, effort: r.effort,
                      isRace: r.isRace, isIndoor: r.isIndoor, pauses: r.pauses, laps: r.laps)
        // Positions indoors are made up. And if they cover less than half of what the watch counted, they'd make the run look short.
        if r.isIndoor || track.distance <= 0 || distance > track.distance * 2 {
            r.fixes = []
            let moving = r.moving ?? (track.moving > 0 ? track.moving : lasted - r.pauses.reduce(0) { $0 + $1.length })
            run.told = .init(distance: distance, moving: Swift.max(0, moving), elapsed: Swift.max(lasted, moving), climb: r.climb, averageRate: r.averageRate, highestRate: r.highestRate)
            // It was recorded as it happened but never saw the sky.
            // Apple Health says so itself, and there a route can be missing for other reasons.
            if last != nil, track.distance <= 0, source != .health { run.isIndoor = true }
        } else if r.isLine || source == .health {
            run.told = .init(distance: distance, moving: r.isLine ? r.moving ?? lasted : track.moving, elapsed: r.isLine ? lasted : track.elapsed, climb: r.climb)
            run.isLine = r.isLine
        }
        return .run(Brought(run: run, fixes: r.fixes, beats: r.beats, shoe: r.shoe, problem: problem))
    }

    /// The phone's own time zone, unless the file says the clock there read something else.
    private func zone(at date: Date) -> TimeZone {
        guard let ahead, TimeZone.current.secondsFromGMT(for: date) != ahead, let there = TimeZone(secondsFromGMT: ahead) else { return .current }
        return there
    }

    /// Time zones are whole quarters of an hour, so anything else is a clock that was set wrong.
    static func offset(_ seconds: Double) -> Int? {
        let quarter = (seconds / 900).rounded()
        return abs(quarter) <= 56 && abs(seconds - quarter * 900) <= 90 ? Int(quarter) * 900 : nil
    }
}

extension Recording.Sport {
    /// What Strava and the files call it, in the languages it's known in. Anything else is left for the file to say.
    static func named(_ text: String) -> (sport: Self, isIndoor: Bool) {
        let t = text.lowercased().replacingOccurrences(of: "[\\s_-]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        // Strava's oldest files say 9 for a run.
        if t.isEmpty { return (.unsaid, false) }
        if t == "9" || runs.contains(t) || t.range(of: "\\brun(ning)?\\b|run$", options: .regularExpression) != nil {
            return (.run, ["treadmill", "indoor", "virtual", "virtuel"].contains { t.contains($0) })
        }
        if lifts.contains(t) || t.contains("strength") || t.contains("weight training") || t == "weighttraining" { return (.strength, false) }
        return (.other(text.trimmingCharacters(in: .whitespacesAndNewlines)), false)
    }

    private static let runs: Set<String> = [
        "treadmill", "lauf", "traillauf", "virtueller lauf", "course à pied", "course à pied virtuelle", "trail", "carrera", "carrera de trail", "carrera virtual", "corsa", "corsa virtuale", "corrida", "corrida virtual",
        "hardlopen", "hardloopsessie", "löpning", "løb", "løping", "løpetur", "juoksu", "bieg", "běh", "забег", "бег", "koşu", "lari", "ラン", "ランニング", "跑步", "달리기",
    ]
    private static let lifts: Set<String> = [
        "krafttraining", "gewichtstraining", "musculation", "entraînement aux poids", "entrenamiento con pesas", "entrenamiento de fuerza", "allenamento con i pesi", "allenamento pesi", "treinamento com peso", "treino com pesos", "musculação",
        "krachttraining", "styrketräning", "styrketræning", "styrketrening", "trening siłowy", "силовая тренировка", "ウェイトトレーニング", "重量训练", "웨이트 트레이닝",
    ]
}

/// Reads "2026-12-23T07:30:00.5Z" and its cousins. The usual formatter is too slow for a reading every second.
enum Clock {
    static func iso(_ text: String) -> (time: TimeInterval, ahead: Int?)? {
        let b = Array(text.utf8.drop { $0 <= 32 }.prefix(48))
        var i = 0
        func number(_ digits: Int) -> Int? {
            guard i + digits <= b.count else { return nil }
            var x = 0
            for _ in 0..<digits { guard (48...57).contains(b[i]) else { return nil }; x = x * 10 + Int(b[i] - 48); i += 1 }
            return x
        }
        func skip(_ c: Character) -> Bool { if i < b.count, b[i] == c.asciiValue { i += 1; return true }; return false }

        guard let y = number(4), skip("-"), let m = number(2), skip("-"), let d = number(2), skip("T") || skip(" "), let h = number(2), skip(":"), let min = number(2) else { return nil }
        var s = 0.0, ahead: Int?
        if skip(":") {
            guard let whole = number(2) else { return nil }
            s = Double(whole)
            if skip(".") || skip(",") { var part = 0.1; while i < b.count, (48...57).contains(b[i]) { s += Double(b[i] - 48) * part; part /= 10; i += 1 } }
        }
        // Apple Health puts a space before the zone.
        while i + 1 < b.count, b[i] == 32 { i += 1 }
        if !skip("Z"), i < b.count, b[i] == 43 || b[i] == 45 {
            let sign = b[i] == 45 ? -1 : 1
            i += 1
            guard let hours = number(2) else { return nil }
            _ = skip(":")
            ahead = sign * (hours * 3600 + (number(2) ?? 0) * 60)
        }
        guard let t = seconds(y, m, d, h, min, s) else { return nil }
        // Nothing before the sign means GMT, which is what everybody writes and says nothing about where you were.
        return (t - Double(ahead ?? 0), ahead == 0 ? nil : ahead)
    }

    /// Seconds since 1970 in GMT.
    static func seconds(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int, _ s: Double) -> TimeInterval? {
        guard (1900...3000).contains(y), (1...12).contains(m), (1...31).contains(d), (0...24).contains(h), (0...59).contains(min), (0..<61).contains(s) else { return nil }
        // Days since 1970, counting years from March so the leap day comes last.
        let a = m <= 2 ? y - 1 : y, era = a / 400, year = a - era * 400
        let day = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let days = era * 146_097 + year * 365 + year / 4 - year / 100 + day - 719_468
        return Double(days) * 86400 + Double(h * 3600 + min * 60) + s
    }

    static func iso(_ time: TimeInterval) -> String {
        let date = Date(timeIntervalSince1970: time)
        return time == time.rounded() ? date.formatted(.iso8601) : date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}
