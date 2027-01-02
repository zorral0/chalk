import Foundation

/// What the Health app on an iPhone hands over with Export All Health Data: one enormous XML file, with the routes beside it as GPX.
/// Only workouts and the heart rate during them are read. Everything else in it is passed over unseen.
struct AppleExport: Sendable {
    /// A workout with everything but its readings.
    struct Workout: Sendable {
        var about = Recording()
        var end: TimeInterval = 0
        var key = "", type = ""
        var routes: [String] = []

        var start: TimeInterval { about.start ?? 0 }
        /// Enough to tell the better of two recordings of the same thing.
        var claim: Import.Claim { .init(start: start, end: end, worth: (about.averageRate == nil ? 0 : 2) + (routes.isEmpty ? 0 : 1)) }
    }

    private(set) var workouts: [Workout] = []
    private var beats: [Beat] = []
    /// The folder the big file is in, which its routes are named from.
    private let base: String

    /// People have years of readings in there. Nobody has this many.
    private static let mostBeats = 30_000_000
    private static let longest: Int64 = 32 << 30

    init(_ shelf: Shelf, _ name: String) throws {
        base = name.split(separator: "/").dropLast().map { $0 + "/" }.joined()
        var lines = Cutter(), found: [Workout] = [], beats: [Beat] = [], open: [UInt8]?, isIt = false
        try shelf.stream(name, limit: Self.longest) { raw in
            try lines.feed(raw) { line in
                if open != nil {
                    open! += line
                    guard open!.count < 16 << 20 else { throw Import.Problem.damaged }
                    if line.starts(with: "</Workout>") { if let w = Self.workout(open!) { found.append(w) }; open = nil }
                } else if line.starts(with: "<Record type=\"HKQuantityTypeIdentifierHeartRate\"") {
                    guard let at = line.value(of: "startDate").flatMap(Clock.iso)?.time, let rate = line.value(of: "value").flatMap(Double.init), (20...250).contains(rate) else { return }
                    guard beats.count < Self.mostBeats else { throw Import.Problem.tooBig }
                    beats.append(Beat(time: at, rate: rate))
                } else if line.starts(with: "<Workout ") {
                    if line.ends(with: "/>") { if let w = Self.workout(Array(line)) { found.append(w) } } else { open = Array(line) }
                } else if !isIt, line.starts(with: "<HealthData") { isIt = true }
            }
        }
        guard isIt else { throw Import.Problem.unknown }
        workouts = found.sorted { $0.start < $1.start }
        // Only what falls inside a workout is kept.
        beats.sort { $0.time < $1.time }
        var kept: [Beat] = [], at = 0, until = -Double.infinity
        for w in workouts {
            while at < beats.count, beats[at].time < w.start, beats[at].time > until { at += 1 }
            until = max(until, w.end)
            while at < beats.count, beats[at].time <= until { kept.append(beats[at]); at += 1 }
        }
        self.beats = kept
    }

    /// One of them with its route and heart rate.
    func recording(_ w: Workout, from shelf: Shelf) throws -> Recording {
        var r = w.about
        for name in w.routes {
            // Without its route a run still has its numbers and heart rate, so nothing here stops it.
            guard let data = try shelf.data(base + name), let fixes = try? GPX.read(data).flatMap(\.fixes) else { continue }
            if let line = fixes.asLine(from: w.start, lasting: w.end - w.start, covering: r.distance ?? 0) {
                // Routes saved in the same minute get the same file name, and only one is really in there. It goes to the run it fits, if there's just one.
                let fits = line.isEmpty ? 0 : workouts.count { $0.routes.contains(name) && fixes.asLine(from: 0, lasting: 1, covering: $0.about.distance ?? 0)?.isEmpty == false }
                if fits == 1 { (r.fixes, r.isLine) = (line, true) }
            } else {
                r.fixes += fixes.filter { $0.time >= w.start - 60 && $0.time <= w.end + 60 }
            }
        }
        // Heart rate comes from whatever was on you, even when another app did the recording.
        r.beats = Array(beats[beats.first(at: w.start)..<beats.first(at: w.end + 0.001)])
        return r
    }

    private static func workout(_ xml: [UInt8]) -> Workout? {
        let r = Reader()
        guard (try? r.walk(Data(xml))) != nil, let start = r.out.about.start, r.out.end >= start else { return nil }
        return r.out
    }

    private final class Reader: Tags {
        var out = Workout()
        /// The parts of a workout repeat all its numbers, so only what's directly under it counts.
        private var isInside = false
        private var from: TimeInterval?

        override func open(_ tag: String, _ a: [String: String]) {
            guard !isInside else { return }
            switch tag {
            case "WorkoutActivity": isInside = true
            case "Workout":
                let start = a["startDate"].flatMap(Clock.iso), kind = (a["workoutActivityType"] ?? "").replacingOccurrences(of: "HKWorkoutActivityType", with: "")
                out.about.start = start?.time
                out.end = a["endDate"].flatMap(Clock.iso)?.time ?? 0
                out.type = kind.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
                out.key = "apple:\(kind):\(Int64(start?.time ?? 0)):\(a["sourceName"] ?? "")"
                switch kind {
                case "Running": out.about.sport = .run
                case "TraditionalStrengthTraining", "FunctionalStrengthTraining": (out.about.sport, out.about.name) = (.strength, "Gym")
                case "CoreTraining": (out.about.sport, out.about.name) = (.strength, "Core")
                default: out.about.sport = .other(out.type)
                }
                out.about.elapsed = max(0, out.end - (start?.time ?? 0))
                out.about.moving = number(a["duration"], a["durationUnit"])
                if out.about.sport == .strength, let source = a["sourceName"] { out.about.note = "From \(source)" }
            case "MetadataEntry":
                switch a["key"] {
                case "HKIndoorWorkout": out.about.isIndoor = a["value"] == "1"
                // The times themselves are all written in the zone the phone was in when it made the file, which says nothing about the run.
                case "HKTimeZone": out.about.zone = a["value"]
                case "HKElevationAscended": if let parts = a["value"]?.split(separator: " "), parts.count == 2 { out.about.climb = number(String(parts[0]), String(parts[1])) }
                default: break
                }
            case "WorkoutStatistics":
                if a["type"] == "HKQuantityTypeIdentifierDistanceWalkingRunning" { out.about.distance = number(a["sum"], a["unit"]) }
                if a["type"] == "HKQuantityTypeIdentifierHeartRate" { out.about.averageRate = a["average"].flatMap(Double.init); out.about.highestRate = a["maximum"].flatMap(Double.init) }
            case "WorkoutEvent":
                guard let t = a["date"].flatMap(Clock.iso)?.time else { return }
                switch (a["type"] ?? "").replacingOccurrences(of: "HKWorkoutEventType", with: "") {
                case "Pause", "MotionPaused": from = from ?? t
                case "Resume", "MotionResumed": if let f = from, t > f { out.about.pauses.append(Span(f, t)) }; from = nil
                case "Lap": out.about.laps.append(t + (number(a["duration"], a["durationUnit"]) ?? 0))
                default: break
                }
            case "FileReference": if let p = a["path"] { out.routes.append(String(p.drop { $0 == "/" })) }
            // How hard it felt. The watch's own guess has another name and is left out.
            case "Record": if a["type"] == "HKQuantityTypeIdentifierWorkoutEffortScore" { out.about.effort = a["value"].flatMap(Double.init) }
            default: break
            }
        }

        override func close(_ tag: String, _ text: String) {
            if tag == "WorkoutActivity" { isInside = false }
            guard tag == "Workout" else { return }
            // Paused and then ended without going on again.
            if let f = from, out.end > f { out.about.pauses.append(Span(f, out.end)) }
            // The last lap ends with the run, which isn't a press.
            out.about.laps = out.about.laps.filter { $0 < out.end - 2 }
        }

        private static let units: [String: Double] = ["km": 1000, "m": 1, "cm": 0.01, "mi": 1609.344, "ft": 0.3048, "yd": 0.9144, "min": 60, "s": 1, "hr": 3600]

        /// In meters or seconds, whatever it was written in.
        private func number(_ text: String?, _ unit: String?) -> Double? {
            guard let x = text.flatMap(Double.init), x.isFinite, let k = Self.units[unit ?? ""] else { return nil }
            return x * k
        }
    }
}

/// Cuts a file into lines without ever holding more than one of them.
private struct Cutter {
    private var rest: [UInt8] = []

    mutating func feed(_ raw: UnsafeRawBufferPointer, _ take: (UnsafeRawBufferPointer) throws -> Void) throws {
        var from = 0
        while from < raw.count, let hit = memchr(raw.baseAddress! + from, 10, raw.count - from) {
            let to = raw.baseAddress!.distance(to: UnsafeRawPointer(hit)), piece = UnsafeRawBufferPointer(rebasing: raw[from..<to])
            from = to + 1
            if rest.isEmpty { try take(piece.trimmed) } else {
                rest += piece
                try rest.withUnsafeBytes { try take($0.trimmed) }
                rest.removeAll(keepingCapacity: true)
            }
        }
        rest += raw[from...]
        guard rest.count < 4 << 20 else { throw Import.Problem.damaged }
    }
}

private extension UnsafeRawBufferPointer {
    var trimmed: Self {
        var a = 0, b = count
        while a < b, self[a] <= 32 { a += 1 }
        while b > a, self[b - 1] <= 32 { b -= 1 }
        return Self(rebasing: self[a..<b])
    }
    func starts(with text: StaticString) -> Bool { count >= text.utf8CodeUnitCount && memcmp(baseAddress!, text.utf8Start, text.utf8CodeUnitCount) == 0 }
    func ends(with text: StaticString) -> Bool { count >= text.utf8CodeUnitCount && memcmp(baseAddress! + count - text.utf8CodeUnitCount, text.utf8Start, text.utf8CodeUnitCount) == 0 }
    /// What's between the quotes after a name.
    func value(of name: String) -> String? {
        let key = Array(" \(name)=\"".utf8)
        guard count > key.count, let hit = memmem(baseAddress!, count, key, key.count) else { return nil }
        let from = baseAddress!.distance(to: UnsafeRawPointer(hit)) + key.count
        guard let end = memchr(baseAddress! + from, 34, count - from) else { return nil }
        return String(decoding: self[from..<baseAddress!.distance(to: UnsafeRawPointer(end))], as: UTF8.self)
    }
}

private extension [Beat] {
    /// Where the first reading at or after a moment is.
    func first(at time: TimeInterval) -> Int {
        var low = 0, high = count
        while low < high { let mid = (low + high) / 2; if self[mid].time < time { low = mid + 1 } else { high = mid } }
        return low
    }
}

// MARK: The same thing twice

extension Import {
    /// When something was recorded, and how much there is to it.
    public struct Claim: Hashable, Sendable {
        public var start, end: TimeInterval
        public var worth: Int
        public init(start: TimeInterval, end: TimeInterval, worth: Int) { self.start = start; self.end = max(start, end); self.worth = worth }
        var length: TimeInterval { end - start }
    }

    /// Nobody does two runs at once, so where recordings overlap only one can count. One long recording may also be several short ones in another app.
    /// - Returns: which ones to leave out. What says more is kept, and the longer one if they say the same.
    public static func doubles(_ all: [Claim]) -> Set<Int> {
        var out = Set<Int>()
        let order = all.indices.sorted { (all[$0].length, all[$0].worth) > (all[$1].length, all[$1].worth) }
        for (n, i) in order.enumerated() where !out.contains(i) && all[i].length > 0 {
            let parts = order[(n + 1)...].filter { !out.contains($0) && all[$0].length > 0 && shared(all[i], all[$0]) >= all[$0].length * 0.8 }
            guard !parts.isEmpty else { continue }
            let time = parts.reduce(0) { $0 + all[$1].length }, worth = parts.reduce(0) { $0 + Double(all[$1].worth) * all[$1].length } / time
            if worth > Double(all[i].worth), covered(all[i], by: parts.map { all[$0] }) >= 0.7 { out.insert(i) } else { out.formUnion(parts) }
        }
        return out
    }

    /// How much of one the others cover between them, from 0 to 1.
    public static func covered(_ a: Claim, by others: [Claim]) -> Double {
        guard a.length > 0 else { return 0 }
        var sum = 0.0, at = a.start
        for b in others.sorted(by: { $0.start < $1.start }) {
            let from = max(at, b.start), to = min(a.end, b.end)
            if to > from { sum += to - from; at = to }
        }
        return sum / a.length
    }

    private static func shared(_ a: Claim, _ b: Claim) -> TimeInterval { max(0, min(a.end, b.end) - max(a.start, b.start)) }
}
