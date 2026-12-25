import Foundation

/// FIT, the format watches write. Every message is described in the file before it's used, so unknown ones can be stepped over.
struct FIT {
    /// FIT counts seconds from the last day of 1989.
    private static let epoch = 631_065_600.0
    private static let biggest = 64 << 20

    static func isOne(_ d: Data) -> Bool { d.count >= 12 && d.prefix(12).suffix(4).elementsEqual(Array(".FIT".utf8)) }

    static func read(_ data: Data) throws -> [Recording] {
        guard data.count <= biggest else { throw Import.Problem.tooBig }
        let bytes = [UInt8](data)
        var out: [Recording] = [], at = 0, why: Import.Problem?
        // Several can be joined end to end.
        while at + 12 <= bytes.count, bytes[at] >= 12, bytes[(at + 8)..<(at + 12)].elementsEqual(".FIT".utf8) {
            var one = FIT(bytes: bytes)
            at = try one.parse(from: at)
            do { out += try one.recordings() } catch let p as Import.Problem { why = why ?? p }
        }
        guard !out.isEmpty else { throw why ?? .damaged }
        return out
    }

    // MARK: Messages

    private struct Field { var number: UInt8, at: Int, size: Int, type: UInt8 }
    private struct Definition { var message: UInt16, isBig: Bool, fields: [Field], length: Int }

    /// One message, whose numbers are looked up when asked for.
    private struct Message {
        let bytes: [UInt8], at: Int, shape: Definition

        /// Nothing if the field isn't there or the watch left it blank.
        func number(_ field: UInt8, over scale: Double = 1) -> Double? {
            guard let f = shape.fields.first(where: { $0.number == field }) else { return nil }
            func raw(_ size: Int) -> UInt64? {
                guard f.size >= size else { return nil }
                var x: UInt64 = 0
                for i in 0..<size { x = x << 8 | UInt64(bytes[at + f.at + (shape.isBig ? i : size - 1 - i)]) }
                return x
            }
            func whole(_ size: Int, blank: UInt64) -> Double? { raw(size).flatMap { $0 == blank ? nil : Double($0) / scale } }
            switch f.type & 0x1F {
            case 0, 2, 13: return whole(1, blank: 0xFF)
            case 1: return raw(1).flatMap { $0 == 0x7F ? nil : Double(Int8(truncatingIfNeeded: $0)) / scale }
            case 3: return raw(2).flatMap { $0 == 0x7FFF ? nil : Double(Int16(truncatingIfNeeded: $0)) / scale }
            case 4: return whole(2, blank: 0xFFFF)
            case 5: return raw(4).flatMap { $0 == 0x7FFF_FFFF ? nil : Double(Int32(truncatingIfNeeded: $0)) / scale }
            case 6: return whole(4, blank: 0xFFFF_FFFF)
            case 8: return raw(4).flatMap { let x = Double(Float(bitPattern: UInt32($0))); return x.isFinite ? x / scale : nil }
            case 9: return raw(8).flatMap { let x = Double(bitPattern: $0); return x.isFinite ? x / scale : nil }
            case 10: return whole(1, blank: 0)
            case 11: return whole(2, blank: 0)
            case 12: return whole(4, blank: 0)
            default: return nil
            }
        }

        /// Small numbers are times since the watch was switched on, not dates.
        func time(_ field: UInt8) -> TimeInterval? { number(field).flatMap { (0x1000_0000...0xFFFF_FFFE).contains($0) ? $0 + epoch : nil } }
    }

    private let bytes: [UInt8]
    private init(bytes: [UInt8]) { self.bytes = bytes }

    private var fixes: [Fix] = [], beats: [Beat] = []
    private var far: [(time: TimeInterval, meters: Double)] = []
    private var speeds: [(time: TimeInterval, speed: Double)] = []
    private var timer: [(time: TimeInterval, isRunning: Bool)] = []
    private var laps: [(end: TimeInterval, meters: Double?, seconds: Double?, byHand: Bool)] = []
    private var sessions: [Session] = []
    private var sets: [(time: TimeInterval?, seconds: Double?, reps: Double?, kilograms: Double?, category: Int, isActive: Bool)] = []
    private var sport: (sport: Double, sub: Double?)?
    private var kind: Double?, ahead: Int?
    private var problem: Import.Problem?

    private struct Session {
        var start, end: TimeInterval?, sport, sub, meters, timer, elapsed, climb, average, highest, effort: Double?
    }

    /// - Returns: where the next file would begin.
    private mutating func parse(from start: Int) throws -> Int {
        let head = Int(bytes[start]), size = bytes.little(start + 4, 4), room = bytes.count - start - head
        guard room > 0 else { throw Import.Problem.cutShort }
        // A watch that died before the end never wrote the size, so it's read as far as it goes.
        let isWhole = size > 0 && size <= UInt64(room), end = isWhole ? start + head + Int(size) : bytes.count, sum = bytes.little(end, 2)
        if !isWhole { problem = .cutShort } else if sum != 0, sum != UInt64(Self.checksum(bytes[start..<end])) { problem = .damaged }

        var shapes = [Definition?](repeating: nil, count: 16), at = start + head, clock: UInt32 = 0, count = 0
        while at < end {
            let header = bytes[at]
            at += 1
            count += 1
            if count % 4096 == 0 { try Task.checkCancellation() }
            if header & 0xC0 == 0x40 {
                guard let (shape, next) = definition(at, end, hasExtras: header & 0x20 != 0) else { problem = problem ?? .damaged; break }
                shapes[Int(header & 15)] = shape
                at = next
                continue
            }
            // The short kind of header holds the last five bits of the time.
            let isShort = header & 0x80 != 0
            guard let shape = shapes[Int(isShort ? header >> 5 & 3 : header & 15)], at + shape.length <= end else { problem = problem ?? .damaged; break }
            let m = Message(bytes: bytes, at: at, shape: shape)
            at += shape.length
            if isShort {
                clock = clock &+ ((UInt32(header & 31) &- clock) & 31)
            } else if let t = m.number(253), (0...0xFFFF_FFFE).contains(t) { clock = UInt32(t) }
            try take(m, time: clock >= 0x1000_0000 ? Double(clock) + Self.epoch : nil)
        }
        return isWhole ? end + 2 : bytes.count
    }

    private func definition(_ start: Int, _ end: Int, hasExtras: Bool) -> (Definition, Int)? {
        guard start + 5 <= end else { return nil }
        let isBig = bytes[start + 1] == 1, a = UInt16(bytes[start + 2]), b = UInt16(bytes[start + 3]), count = Int(bytes[start + 4])
        var at = start + 5, length = 0, fields: [Field] = []
        guard at + count * 3 <= end else { return nil }
        for _ in 0..<count {
            fields.append(Field(number: bytes[at], at: length, size: Int(bytes[at + 1]), type: bytes[at + 2]))
            length += Int(bytes[at + 1])
            at += 3
        }
        // Fields other apps added are only counted, so they can be stepped over.
        if hasExtras {
            guard at < end, at + 1 + Int(bytes[at]) * 3 <= end else { return nil }
            let extras = Int(bytes[at])
            at += 1
            for _ in 0..<extras { length += Int(bytes[at + 1]); at += 3 }
        }
        return (Definition(message: isBig ? a << 8 | b : b << 8 | a, isBig: isBig, fields: fields, length: length), at)
    }

    private mutating func take(_ m: Message, time: TimeInterval?) throws {
        switch m.shape.message {
        case 0: kind = m.number(0)
        case 12: sport = m.number(0).map { ($0, m.number(1)) }
        case 18:
            guard sessions.count < 100 else { return }
            let effort = m.number(193, over: 10).flatMap { (1...10).contains($0) ? $0 : nil }
            sessions.append(Session(start: m.time(2), end: time, sport: m.number(5), sub: m.number(6), meters: m.number(9, over: 100), timer: m.number(8, over: 1000), elapsed: m.number(7, over: 1000),
                                    climb: m.number(22), average: m.number(16), highest: m.number(17), effort: effort))
        case 19: if let time, laps.count < 10_000 { laps.append((time, m.number(9, over: 100), m.number(7, over: 1000), m.number(24) == 0)) }
        case 20: if let time { try reading(m, time) }
        case 21:
            guard let time, m.number(0) == 0, let type = m.number(1), timer.count < 100_000 else { return }
            if type == 0 { timer.append((time, true)) } else if [1, 4, 8, 9].contains(type) { timer.append((time, false)) }
        case 34:
            // The watch writes the clock on its face beside the real time, which gives the time zone exactly.
            if let time, let face = m.time(5) { ahead = Recording.offset(face - time) }
        case 225:
            guard sets.count < 5000 else { return }
            sets.append((m.time(6) ?? m.time(254), m.number(0, over: 1000), m.number(3), m.number(4, over: 16), m.number(7).flatMap { Int(exactly: $0) } ?? 65_534, m.number(5) == 1))
        default: break
        }
    }

    private mutating func reading(_ m: Message, _ t: TimeInterval) throws {
        guard fixes.count + beats.count + far.count + speeds.count < Recording.mostReadings * 3 else { throw Import.Problem.tooBig }
        if let lat = m.number(0, over: 2_147_483_648), let lon = m.number(1, over: 2_147_483_648) {
            fixes.append(Fix(time: t, latitude: lat * 180, longitude: lon * 180, altitude: (m.number(78, over: 5) ?? m.number(2, over: 5)).map { $0 - 500 }, accuracy: m.number(31) ?? 5))
        }
        if let rate = m.number(3), rate > 0 { beats.append(Beat(time: t, rate: rate)) }
        if let meters = m.number(5, over: 100) { far.append((t, meters)) } else if let speed = m.number(73, over: 1000) ?? m.number(6, over: 1000) { speeds.append((t, speed)) }
    }

    /// Garmin's own checksum, four bits at a time.
    static func checksum(_ bytes: ArraySlice<UInt8>) -> UInt16 {
        let table: [UInt16] = [0, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401, 0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400]
        var c: UInt16 = 0
        for b in bytes {
            c = c >> 4 ^ table[Int(c & 15)] ^ table[Int(b & 15)]
            c = c >> 4 ^ table[Int(c & 15)] ^ table[Int(b >> 4)]
        }
        return c
    }

    // MARK: Putting it together

    /// One for each session, since a triathlon keeps its run in the same file as the rest.
    private func recordings() throws -> [Recording] {
        if kind == 5 || kind == 6 { throw Import.Problem.noTimes }
        let all = sessions.isEmpty ? [Session()] : sessions, isOne = all.count == 1
        let out = all.compactMap { s -> Recording? in
            func inside(_ t: TimeInterval) -> Bool { isOne || t >= (s.start ?? -.infinity) && t <= (s.end ?? s.start.map { $0 + (s.elapsed ?? 0) } ?? .infinity) }
            var r = Recording()
            let code = s.sport ?? sport?.sport, sub = s.sub ?? sport?.sub ?? nil
            (r.sport, r.isIndoor) = Self.sport(code, sub)
            r.fixes = fixes.filter { inside($0.time) }
            r.beats = beats.filter { inside($0.time) }
            let distances = far.filter { inside($0.time) }, paces = speeds.filter { inside($0.time) }
            let times = [r.fixes.first?.time, r.beats.first?.time, distances.first?.time, paces.first?.time, r.fixes.last?.time, r.beats.last?.time, distances.last?.time, paces.last?.time].compactMap { $0 }
            let presses = timer.filter { inside($0.time) }.sorted { $0.time < $1.time }
            r.start = s.start ?? presses.first { $0.isRunning }?.time ?? times.min()
            r.distance = [s.meters, distances.map(\.meters).max().map { $0 - (isOne ? 0 : distances[0].meters) }, covered(paces)].compactMap { $0 }.first { $0 > 0 }
            r.moving = s.timer
            r.elapsed = s.elapsed ?? r.start.flatMap { a in times.max().map { max(0, $0 - a) } }
            (r.climb, r.averageRate, r.highestRate, r.effort, r.ahead, r.problem) = (s.climb, s.average, s.highest, s.effort, ahead, problem)

            var stopped: TimeInterval?
            for p in presses {
                if p.isRunning { if let from = stopped { r.pauses.append(Span(from, p.time)) }; stopped = nil } else { stopped = stopped ?? p.time }
            }
            r.laps = Recording.pressed(laps.filter { inside($0.end) })
            if r.sport == .strength { r.blocks = blocks(from: r.start) }
            let isEmpty = r.fixes.isEmpty && r.beats.isEmpty && r.blocks.isEmpty && r.distance == nil && (r.elapsed ?? 0) <= 0
            return isEmpty ? nil : r
        }
        guard !out.isEmpty else { throw problem ?? .nothingInIt }
        return out
    }

    /// For a watch that only wrote speed.
    private func covered(_ s: [(time: TimeInterval, speed: Double)]) -> Double? {
        s.isEmpty ? nil : zip(s, s.dropFirst()).reduce(0) { $0 + $1.0.speed * min(Track.gap, max(0, $1.1.time - $1.0.time)) }
    }

    private static func sport(_ code: Double?, _ sub: Double?) -> (Recording.Sport, Bool) {
        if sub == 20 { return (.strength, false) }
        let names: [Double: String] = [2: "a ride", 3: "a multisport break", 4: "a gym machine", 5: "a swim", 6: "basketball", 7: "soccer", 8: "tennis", 10: "a workout", 11: "a walk", 12: "cross-country skiing", 13: "skiing", 14: "snowboarding",
                                       15: "rowing", 16: "mountaineering", 17: "a hike", 19: "paddling", 21: "an e-bike ride", 25: "golf", 30: "skating", 31: "climbing", 35: "snowshoeing", 37: "paddleboarding", 38: "surfing"]
        switch code {
        case 1: return (.run, sub == 1 || sub == 45 || sub == 58)
        case nil, 0: return (.unsaid, false)
        case let c?: return (.other(names[c] ?? "another sport"), false)
        }
    }

    /// Sets of the same exercise go together, even when you went back and forth between two.
    private func blocks(from start: TimeInterval?) -> [Block] {
        var out: [Block] = []
        for s in sets where s.isActive && s.category != 32 && s.category != 2 {
            let e = Self.exercise(s.category), reps = Int(min(1000, max(0, s.reps ?? 0))), seconds = s.seconds.map { min(86_400, max(0, $0)) }
            let done = (s.time ?? start).map { Date(timeIntervalSince1970: $0 + (seconds ?? 0)) }
            let lift = Lift(kind: s.category == 31 ? .warmUp : .working, kilograms: min(2000, max(0, s.kilograms ?? 0)), reps: reps, seconds: e.kind == .time || reps == 0 ? seconds : nil, done: done)
            if let i = out.firstIndex(where: { $0.exercise.id == e.id }) { out[i].lifts.append(lift) } else { out.append(Block(exercise: e, lifts: [lift])) }
        }
        return out
    }

    /// The watch says "squat" but not which one, so these stay apart from the exercises in the log. A goblet squat mustn't count as a back squat record.
    private static func exercise(_ category: Int) -> Exercise {
        let all: [Int: (String, Exercise.Kind, [Muscle], [Muscle])] = [
            0: ("Bench Press", .weight, [.chest], [.triceps, .shoulders]), 1: ("Calf Raise", .weight, [.calves], []), 3: ("Carry", .time, [.forearms], [.upperBack, .abs]),
            4: ("Chop", .weight, [.abs], []), 5: ("Core", .bodyweight, [.abs], []), 6: ("Crunch", .bodyweight, [.abs], []), 7: ("Curl", .weight, [.biceps], [.forearms]),
            8: ("Deadlift", .weight, [.glutes, .hamstrings, .lowerBack], [.upperBack, .lats, .forearms]), 9: ("Fly", .weight, [.chest], [.shoulders]), 10: ("Hip Raise", .weight, [.glutes], [.hamstrings]),
            11: ("Hip Stability", .bodyweight, [.hips], [.glutes]), 12: ("Hip Swing", .weight, [.glutes, .hamstrings], [.lowerBack]), 13: ("Back Extension", .bodyweight, [.lowerBack], [.glutes, .hamstrings]),
            14: ("Lateral Raise", .weight, [.shoulders], []), 15: ("Leg Curl", .weight, [.hamstrings], []), 16: ("Leg Raise", .bodyweight, [.abs], [.hips]), 17: ("Lunge", .weight, [.quads, .glutes], [.hamstrings, .hips]),
            18: ("Olympic Lift", .weight, [.glutes, .quads], [.hamstrings, .shoulders, .upperBack]), 19: ("Plank", .time, [.abs], [.lowerBack]), 20: ("Jumps", .bodyweight, [.quads, .calves], [.glutes]),
            21: ("Pull-Up", .bodyweight, [.lats], [.biceps, .upperBack]), 22: ("Push-Up", .bodyweight, [.chest], [.triceps, .shoulders]), 23: ("Row", .weight, [.upperBack, .lats], [.biceps]),
            24: ("Shoulder Press", .weight, [.shoulders], [.triceps]), 25: ("Shoulder Stability", .weight, [.shoulders], []), 26: ("Shrug", .weight, [.upperBack], [.forearms]), 27: ("Sit-Up", .bodyweight, [.abs], []),
            28: ("Squat", .weight, [.quads, .glutes], [.hamstrings, .lowerBack]), 29: ("Total Body", .weight, [], []), 30: ("Triceps Extension", .weight, [.triceps], []), 31: ("Warm-Up", .weight, [], []),
        ]
        let e = all[category] ?? ("Exercise", .weight, [], []), id = all[category] == nil ? "watch-other" : "watch-\(e.0.lowercased().replacingOccurrences(of: " ", with: "-"))"
        return Exercise(id: id, name: e.0, kind: e.1, main: e.2, helpers: e.3)
    }
}
