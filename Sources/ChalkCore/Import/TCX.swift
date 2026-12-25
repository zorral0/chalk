import Foundation

/// TCX, Garmin's older format. It has laps, and runs on a treadmill with no positions at all.
enum TCX {
    static func read(_ data: Data) throws -> [Recording] {
        let r = Reader(), whole = try r.walk(data)
        guard !r.out.isEmpty else { throw r.sawPlaces ? Import.Problem.noTimes : whole ? .nothingInIt : .damaged }
        return r.out.map { var r = $0; if !whole { r.problem = .cutShort }; return r }
    }

    private final class Reader: Tags {
        struct Lap { var start: TimeInterval?, meters: Double?, seconds: Double?, byHand = false, average, highest: Double?, last: TimeInterval? }

        var out: [Recording] = []
        var sawPlaces = false
        private var now = Recording(), inActivity = false
        /// When the last stretch ended, until the next one says how long the pause was.
        private var stoppedAt: TimeInterval?
        private var laps: [Lap] = []
        private var inPoint = false, count = 0
        private var time: TimeInterval?, lat, lon, height, rate, meters: Double?
        /// The furthest the watch said it had gone.
        private var farthest: Double?
        private var before: String?

        override func open(_ tag: String, _ a: [String: String]) {
            switch tag {
            case "Activity":
                var r = Recording()
                (r.sport, r.isIndoor) = Recording.Sport.named(a["Sport"] ?? "")
                // "Other" is all TCX can say about anything that isn't a run or a ride.
                if case .other(let name) = r.sport, name.lowercased() == "other" { r.sport = .unsaid }
                (now, inActivity, laps, farthest, stoppedAt) = (r, true, [], nil, nil)
            case "Lap": laps.append(Lap(start: a["StartTime"].flatMap { Clock.iso($0)?.time }))
            case "Track":
                // A second track inside one lap means the watch was paused in between.
                stoppedAt = laps.last?.last
            case "Trackpoint":
                inPoint = true
                (time, lat, lon, height, rate, meters) = (nil, nil, nil, nil, nil, nil)
                count += 1
                if count > Recording.mostReadings { stopped = .tooBig }
            case "Course": sawPlaces = true
            case "AverageHeartRateBpm", "MaximumHeartRateBpm", "HeartRateBpm": before = tag
            default: break
            }
        }

        override func close(_ tag: String, _ text: String) {
            guard inActivity else { return }
            let x = Double(text).flatMap { $0.isFinite ? $0 : nil }
            if inPoint {
                switch tag {
                case "Time":
                    let t = Clock.iso(text)
                    time = t?.time
                    now.ahead = now.ahead ?? t?.ahead
                case "LatitudeDegrees": lat = x
                case "LongitudeDegrees": lon = x
                case "AltitudeMeters": height = x
                case "DistanceMeters": meters = x
                case "Value" where before == "HeartRateBpm": rate = x
                case "Trackpoint": keep()
                default: break
                }
                return
            }
            switch tag {
            case "Value" where before == "AverageHeartRateBpm" && !laps.isEmpty: laps[laps.count - 1].average = x
            case "Value" where before == "MaximumHeartRateBpm" && !laps.isEmpty: laps[laps.count - 1].highest = x
            case "DistanceMeters" where !laps.isEmpty: laps[laps.count - 1].meters = x.flatMap { $0 > 0 ? $0 : nil }
            case "TotalTimeSeconds" where !laps.isEmpty: laps[laps.count - 1].seconds = x.flatMap { $0 > 0 ? $0 : nil }
            case "TriggerMethod" where !laps.isEmpty: laps[laps.count - 1].byHand = text == "Manual"
            case "Id": now.start = now.start ?? Clock.iso(text)?.time
            case "Notes" where now.note.isEmpty: now.note = text
            case "Activity": finish()
            default: break
            }
        }

        override func walk(_ data: Data) throws -> Bool {
            let whole = try super.walk(data)
            if inActivity { finish() }
            return whole
        }

        private func keep() {
            inPoint = false
            guard let t = time else { if lat != nil { sawPlaces = true }; return }
            if let from = stoppedAt, t > from { now.pauses.append(Span(from, t)) }
            stoppedAt = nil
            if let lat, let lon { now.fixes.append(Fix(time: t, latitude: lat, longitude: lon, altitude: height)) }
            if let rate { now.beats.append(Beat(time: t, rate: rate)) }
            if let meters { farthest = max(farthest ?? 0, meters) }
            now.start = now.start ?? t
            if !laps.isEmpty { laps[laps.count - 1].last = t }
        }

        private func finish() {
            inActivity = false
            var r = now
            let told = laps.compactMap(\.meters).reduce(0, +), moving = laps.compactMap(\.seconds).reduce(0, +)
            r.start = laps.first?.start ?? r.start
            r.distance = told > 0 ? told : farthest.flatMap { $0 > 0 ? $0 : nil }
            r.moving = moving > 0 ? moving : nil
            if let start = r.start, let end = laps.compactMap({ l in [l.last, l.start.flatMap { s in l.seconds.map { s + $0 } }].compactMap { $0 }.max() }).max(), end > start { r.elapsed = end - start }
            let timed = laps.filter { $0.average != nil && $0.seconds != nil }, sum = timed.reduce(0) { $0 + $1.seconds! }
            if sum > 0 { r.averageRate = timed.reduce(0) { $0 + $1.average! * $1.seconds! } / sum }
            r.highestRate = laps.compactMap(\.highest).max()
            // A lap ends where the next one starts.
            r.laps = Recording.pressed(laps.indices.compactMap { i in
                let next = i + 1 < laps.count ? laps[i + 1].start : nil
                return (next ?? laps[i].last ?? laps[i].start.map { $0 + (laps[i].seconds ?? 0) }).map { ($0, laps[i].meters, laps[i].seconds, laps[i].byHand) }
            })
            guard !r.fixes.isEmpty || !r.beats.isEmpty || r.distance != nil || r.moving != nil else { return }
            out.append(r)
        }
    }
}
