import Foundation

/// One GPS reading, exactly as the watch or phone gave it.
public struct Fix: Codable, Hashable, Sendable {
    public var time: TimeInterval
    public var latitude, longitude: Double
    public var altitude: Double?
    /// Meters either way. Below zero means the reading has no position.
    public var accuracy: Double

    public init(time: TimeInterval, latitude: Double, longitude: Double, altitude: Double? = nil, accuracy: Double = 5) {
        self.time = time
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.accuracy = accuracy
    }
}

/// A stretch of time, such as a pause.
public struct Span: Codable, Hashable, Sendable {
    public var start, end: TimeInterval
    public init(_ start: TimeInterval, _ end: TimeInterval) { self.start = start; self.end = max(start, end) }
    public var length: TimeInterval { end - start }
}

public enum Earth {
    /// Meters between two places.
    public static func meters(_ a: Fix, _ b: Fix) -> Double {
        let rad = Double.pi / 180
        let up = (b.latitude - a.latitude) * rad, across = (b.longitude - a.longitude) * rad
        let h = pow(sin(up / 2), 2) + cos(a.latitude * rad) * cos(b.latitude * rad) * pow(sin(across / 2), 2)
        return 2 * 6_371_008.8 * asin(min(1, sqrt(h)))
    }
}

extension [Fix] {
    /// Some apps save a route to Apple Health with every point stamped the moment it was saved, microseconds apart. The line is right, but not when you were where.
    /// - Returns: nothing if these have times of their own. Otherwise the line at one even speed, or no points at all if it can't be this run.
    public func asLine(from start: TimeInterval, lasting time: TimeInterval, covering distance: Double) -> [Fix]? {
        guard count > 1, let first = map(\.time).min(), let last = map(\.time).max() else { return nil }
        var sums = [0.0]
        for (a, b) in zip(self, dropFirst()) { sums.append(sums[sums.count - 1] + Earth.meters(a, b)) }
        let whole = sums[count - 1]
        // Nobody runs 15 meters a second for a whole run, so faster than that isn't when it happened.
        guard whole > (last - first) * 15 || last == first else { return nil }
        guard whole > 0, time > 0, distance > 0, abs(whole / distance - 1) <= 0.05 else { return [] }
        return indices.map { var f = self[$0]; f.time = start + time * sums[$0] / whole; return f }
    }
}

/// A run after the bad readings are taken out: how far you'd gone and how long you'd been moving, at every moment.
public struct Track: Sendable {
    public struct Point: Hashable, Sendable {
        public var time: TimeInterval
        public var latitude, longitude: Double
        public var altitude: Double?
        /// Meters since the start.
        public var distance: Double
        /// Seconds spent moving since the start.
        public var moving: TimeInterval
    }

    public private(set) var points: [Point] = []
    private(set) var pauses: [Span] = []
    /// How much of the hills in the heights is real, from 0 to 1.
    private(set) var trust = 1.0

    /// With what the watch itself measured. It counts steps as well as places, so its distance is better than the line between the places,
    /// and it's the one you saw on your wrist. Far apart, one of them missed part of the run, and then the line is kept.
    public func matching(_ told: Run.Told?) -> Track {
        guard let told else { return self }
        var t = self
        let share = distance > 0 ? told.distance / distance : 0
        if (0.95...1.05).contains(share), share != 1 { for i in t.points.indices { t.points[i].distance *= share } }
        return t.trusting(climb: told.climb)
    }

    /// With the climb the watch itself felt. If that's less than its heights add up to, the heights drifted, and the hills count for that much less.
    public func trusting(climb: Double?) -> Track {
        guard let climb else { return self }
        var t = self
        let all = self.climb().up
        t.trust = all > 0 ? min(1, max(0, climb / all)) : 1
        return t
    }

    public var distance: Double { points.last?.distance ?? 0 }
    public var moving: TimeInterval { points.last?.moving ?? 0 }
    public var elapsed: TimeInterval { (points.last?.time ?? 0) - (points.first?.time ?? 0) }

    /// Nobody runs faster than this, so a jump that needs it is the GPS.
    static let fastest = 12.5
    /// Slower than this is standing at a light.
    static let standing = 0.7
    /// With no readings for this long, the signal was lost or the recording was paused.
    static let gap = 12.0

    public init(_ fixes: [Fix], pauses: [Span] = []) {
        let kept = Self.trusted(fixes, pauses)
        guard let first = kept.first else { return }
        self.pauses = pauses
        let smooth = Self.settled(kept, pauses)
        var distance = 0.0, moving = 0.0
        points.reserveCapacity(smooth.count)
        points.append(Point(time: first.time, latitude: smooth[0].latitude, longitude: smooth[0].longitude, altitude: smooth[0].altitude, distance: 0, moving: 0))
        for i in smooth.indices.dropFirst() {
            let a = smooth[i - 1], b = smooth[i], time = b.time - a.time
            if !Self.paused(between: a.time, b.time, pauses) {
                let step = Earth.meters(a, b)
                if time > Self.gap {
                    // A tunnel: count the straight line if somebody could have been running it.
                    if (1.0...7.0).contains(step / time) { distance += step; moving += time }
                } else if Self.pace(at: i, smooth) >= Self.standing {
                    distance += step
                    moving += time
                }
            }
            points.append(Point(time: b.time, latitude: b.latitude, longitude: b.longitude, altitude: b.altitude, distance: distance, moving: moving))
        }
    }

    /// Readings in order, with a sensible accuracy, and no jumps.
    private static func trusted(_ fixes: [Fix], _ pauses: [Span]) -> [Fix] {
        var out: [Fix] = [], refused = 0
        for f in fixes.sorted(by: { $0.time < $1.time }) where f.accuracy >= 0 && f.accuracy <= 35 {
            guard !pauses.contains(where: { f.time > $0.start && f.time < $0.end }) else { continue }
            if let last = out.last {
                let time = f.time - last.time
                guard time > 0 else { continue }
                // After a few refusals in a row it's the last kept reading that was wrong, so start again from here.
                if Earth.meters(last, f) / time > fastest, refused < 4, !paused(between: last.time, f.time, pauses) { refused += 1; continue }
            }
            refused = 0
            out.append(f)
        }
        return out
    }

    /// GPS wobbles from side to side, which adds distance nobody ran. Each place leans on its neighbors within two seconds.
    private static func settled(_ fixes: [Fix], _ pauses: [Span]) -> [Fix] {
        fixes.indices.map { i in
            let here = fixes[i]
            var out = here, lat = 0.0, lon = 0.0, weight = 0.0
            // The same reach on both sides, or the ends of a stretch would be pulled inward.
            let reach = [1, 2].last { n in
                guard fixes.indices.contains(i - n), fixes.indices.contains(i + n) else { return false }
                return fixes[i + n].time - fixes[i - n].time <= Double(n) * 2 + 1 && !paused(between: fixes[i - n].time, fixes[i + n].time, pauses)
            } ?? 0
            for j in (i - reach)...(i + reach) {
                let w = [1, 0.6, 0.2][abs(j - i)]
                lat += fixes[j].latitude * w
                lon += fixes[j].longitude * w
                weight += w
            }
            out.latitude = lat / weight
            out.longitude = lon / weight
            return out
        }
    }

    /// Speed over the few seconds around a reading, so one slow step isn't a stop.
    private static func pace(at i: Int, _ fixes: [Fix]) -> Double {
        var a = i - 1, b = i
        while a > 0, fixes[i].time - fixes[a].time < 3, fixes[a].time - fixes[a - 1].time <= gap { a -= 1 }
        while b < fixes.count - 1, fixes[b].time - fixes[i].time < 2, fixes[b + 1].time - fixes[b].time <= gap { b += 1 }
        let time = fixes[b].time - fixes[a].time
        return time > 0 ? Earth.meters(fixes[a], fixes[b]) / time : 0
    }

    private static func paused(between a: TimeInterval, _ b: TimeInterval, _ pauses: [Span]) -> Bool {
        pauses.contains { $0.start < b && $0.end > a && $0.length > 0 }
    }

    // MARK: Asking it things

    /// When you'd gone this far, on the clock, between readings if need be.
    public func time(at distance: Double) -> TimeInterval? { value(at: distance, \.time) }
    /// Moving time when you'd gone this far.
    public func moving(at distance: Double) -> TimeInterval? { value(at: distance, \.moving) }

    private func value(at distance: Double, _ key: KeyPath<Point, Double>) -> Double? {
        guard distance >= 0, let last = points.last, distance <= last.distance, last.distance > 0 else { return nil }
        // The first reading at or past it.
        var low = 0, high = points.count - 1
        while low < high { let mid = (low + high) / 2; if points[mid].distance >= distance { high = mid } else { low = mid + 1 } }
        guard low > 0 else { return points[0][keyPath: key] }
        let a = points[low - 1], b = points[low], step = b.distance - a.distance
        return step > 0 ? a[keyPath: key] + (b[keyPath: key] - a[keyPath: key]) * (distance - a.distance) / step : b[keyPath: key]
    }
}
