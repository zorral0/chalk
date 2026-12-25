import Foundation

/// A piece of road or trail you want to time yourself on, every time you run it.
public struct Stretch: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var distance: Double
    public var climb: Double
    /// Equal steps from its start to its end.
    @Packed public var path: [Place]

    public init(id: UUID = UUID(), name: String, distance: Double, climb: Double = 0, path: [Place]) { self.id = id; self.name = name; self.distance = distance; self.climb = climb; self.path = path }

    /// Cut out of a run, between two distances.
    public init?(id: UUID = UUID(), name: String, track: Track, from: Double, to: Double) {
        let points = track.points.filter { $0.distance >= from && $0.distance <= to }
        guard points.count > 5, let a = points.first, let b = points.last, b.distance - a.distance >= Self.least else { return nil }
        let length = b.distance - a.distance
        self.init(id: id, name: name, distance: length, climb: Track.climb(of: points.compactMap(\.altitude)).up.rounded(), path: Routes.even(points.map { Place($0.latitude, $0.longitude) }, min(160, max(12, Int(length / 12)))))
    }

    /// Shorter than this, a second of GPS error matters more than how you ran.
    public static let least = 150.0

    /// One time over it.
    public struct Pass: Codable, Hashable, Sendable {
        /// When it began, in seconds since 1970, and how long it took. The clock runs through red lights, or resting would pay.
        public var start: TimeInterval
        public var time: TimeInterval
        /// Seconds from its start to each step of the path.
        public var marks: [Double]
        public init(start: TimeInterval, time: TimeInterval, marks: [Double]) { self.start = start; self.time = time; self.marks = marks }
    }

    /// Every time a run went over it, start to finish and in the right direction.
    public func passes(_ track: Track) -> [Pass] {
        // Most runs are nowhere near, so a rough look first saves the careful one.
        guard let gate = path.first, stride(from: 0, to: track.points.count, by: 10).contains(where: { gate.meters(to: Place(track.points[$0].latitude, track.points[$0].longitude)) < 120 }) else { return [] }
        var out: [Pass] = [], follow = Follower(self)
        for p in track.points { if case .finished(let pass) = follow.move(to: Place(p.latitude, p.longitude), distance: p.distance, time: p.time) { out.append(pass) } }
        return out
    }
}

/// Watches for one stretch while you run, and says how you're doing once you're on it.
public struct Follower: Sendable {
    public enum News: Hashable, Sendable { case began, finished(Stretch.Pass), left }

    public let stretch: Stretch
    /// Your best time over it, to run against.
    public var best: Stretch.Pass?
    /// Which step of the path you've reached. Nil when you aren't on it.
    public private(set) var step: Int?
    /// How far from its start you are, while you aren't on it.
    public private(set) var away: Double?

    private var marks: [Double] = []
    private var start: (distance: Double, time: TimeInterval, off: Double) = (0, 0, 0)
    private var strayed: Double?
    private var last: (place: Place, distance: Double, time: TimeInterval)?
    private static let near = 25.0, wide = 40.0

    public init(_ stretch: Stretch, best: Stretch.Pass? = nil) { self.stretch = stretch; self.best = best }

    /// - Parameters: how far the run has gone, and the time of day in seconds.
    public mutating func move(to place: Place, distance: Double, time: TimeInterval) -> News? {
        guard stretch.path.count > 2 else { return nil }
        let before = last
        defer { last = (place, distance, time) }
        guard let at = step else {
            let off = stretch.path[0].meters(to: place)
            away = off
            guard off <= Self.near else { return nil }
            (step, start, strayed, away) = (0, (distance, time, off), nil, nil)
            marks = [0]
            return .began
        }
        if at == 0, let before {
            // It begins where you come closest to its start, which is mostly somewhere between two readings.
            let part = min(1, max(0, Self.along(before.place, place, stretch.path[0]))), gate = Self.between(before.place, place, part), off = stretch.path[0].meters(to: gate)
            if off < start.off { start = (before.distance + (distance - before.distance) * part, before.time + (time - before.time) * part, off); if part == 1 { return nil } }
        }
        // The closest step from here on, but not so far on that it could be the way back.
        let ahead = at...min(stretch.path.count - 1, at + 10)
        guard let found = ahead.min(by: { stretch.path[$0].meters(to: place) < stretch.path[$1].meters(to: place) }) else { return nil }
        let off = stretch.path[found].meters(to: place), gone = distance - start.distance
        if off > Self.wide {
            strayed = strayed ?? distance
            if distance - (strayed ?? distance) > 60 || gone > stretch.distance * 1.3 { return leave() }
            return nil
        }
        strayed = nil
        if found > at {
            // Between two readings, the steps passed on the way share the time out evenly.
            let from = marks[marks.count - 1], to = max(from, time - start.time)
            for n in 1...(found - at) { marks.append(from + (to - from) * Double(n) / Double(found - at)) }
            step = found
        }
        if gone > stretch.distance * 1.3 { return leave() }
        guard found == stretch.path.count - 1 else { return nil }
        guard gone >= stretch.distance * 0.8 else { return leave() }
        // The line is seldom right where a reading was. It can lie a few steps on, too.
        var end = time
        if let before, time > before.time { end = before.time + (time - before.time) * min(4, max(0, Self.along(before.place, place, stretch.path[found]))) }
        marks[marks.count - 1] = max(marks.count > 1 ? marks[marks.count - 2] : 0, end - start.time)
        let pass = Stretch.Pass(start: start.time, time: end - start.time, marks: marks)
        step = nil
        return .finished(pass)
    }

    /// How far a place lies along the way from one to another: 0 at the first, 1 at the second.
    private static func along(_ a: Place, _ b: Place, _ p: Place) -> Double {
        let squash = cos(a.latitude * .pi / 180), x = (b.longitude - a.longitude) * squash, y = b.latitude - a.latitude, long = x * x + y * y
        return long > 0 ? ((p.longitude - a.longitude) * squash * x + (p.latitude - a.latitude) * y) / long : 1
    }
    private static func between(_ a: Place, _ b: Place, _ part: Double) -> Place { Place(a.latitude + (b.latitude - a.latitude) * part, a.longitude + (b.longitude - a.longitude) * part) }

    private mutating func leave() -> News { step = nil; return .left }

    /// Meters still to go.
    public var left: Double? { step.map { stretch.distance * (1 - Double($0) / Double(stretch.path.count - 1)) } }
    public func time(at now: TimeInterval) -> TimeInterval? { step.map { _ in max(0, now - start.time) } }
    /// Seconds ahead of your best at the step you've reached. Behind is less than nothing.
    public var lead: Double? {
        guard let step, let best, best.marks.indices.contains(step), marks.indices.contains(step), step > 0 else { return nil }
        return best.marks[step] - marks[step]
    }
}

extension Track {
    /// The part that goes up the most, from its foot to its top, in meters along the way. Nil without a hill worth the name.
    public var steepest: ClosedRange<Double>? {
        // Every fifty meters is enough to find a hill, and hides the wobble of GPS heights.
        let step = 50.0
        var heights: [(at: Double, height: Double)] = [], next = 0.0
        for p in points where p.distance >= next { if let h = p.altitude { heights.append((p.distance, h)); next = p.distance + step } }
        guard heights.count > 4 else { return nil }
        var best: (range: ClosedRange<Double>, gain: Double)?, foot = heights[0], top = heights[0]
        for h in heights.dropFirst() {
            if h.height > top.height { top = h }
            // Down by more than a third of the climb, and the hill is over.
            if h.height < top.height - max(4, (top.height - foot.height) / 3) || h.at == heights[heights.count - 1].at {
                let gain = top.height - foot.height
                if top.at - foot.at >= Stretch.least, gain > best?.gain ?? 0 { best = (foot.at...top.at, gain) }
                (foot, top) = (h, h)
            } else if h.height <= foot.height + 1, top.height < foot.height + 2 { (foot, top) = (h, h) } // Still flat, so the hill hasn't begun.
        }
        return best.flatMap { $0.gain >= 8 ? $0.range : nil }
    }
}
