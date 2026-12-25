import Foundation

/// What a hill does to your pace.
public enum Hill {
    /// Energy to run a meter on a slope, in joules for each kilogram (Minetti and others, 2002). They measured slopes up to 45%.
    public static func cost(_ slope: Double) -> Double {
        let i = min(0.45, max(-0.45, slope))
        return ((((155.4 * i - 30.4) * i - 43.3) * i + 46.3) * i + 19.5) * i + 3.6
    }

    /// How many flat meters one meter on this slope is worth.
    /// Real runners gain less from going down than the treadmill study says, because braking and footing hold them back,
    /// so downhill never counts for less than 0.88.
    public static func worth(_ slope: Double) -> Double { max(slope < 0 ? 0.88 : 1, cost(slope) / cost(0)) }
}

extension Track {
    /// Height at each reading, evened out over the ground covered rather than over time.
    func heights(reach: Double = 25) -> [Double]? {
        let known = points.filter { $0.altitude != nil }.count
        guard known > points.count / 2, let first = points.first(where: { $0.altitude != nil })?.altitude else { return nil }
        var last = first
        let raw = points.map { p in last = p.altitude ?? last; return last }
        var sums = [0.0]
        for h in raw { sums.append(sums[sums.count - 1] + h) }
        var a = 0, b = 0
        return points.indices.map { i in
            while points[i].distance - points[a].distance > reach { a += 1 }
            while b < points.count - 1, points[b + 1].distance - points[i].distance <= reach { b += 1 }
            b = max(b, i)
            return (sums[b + 1] - sums[a]) / Double(b + 1 - a)
        }
    }

    /// Meters climbed and dropped. Wiggles smaller than `least` are the sensor, not a hill.
    public func climb(least: Double = 2) -> (up: Double, down: Double) {
        heights().map { Self.climb(of: $0, least: least) } ?? (0, 0)
    }

    static func climb(of h: [Double], least: Double = 2) -> (up: Double, down: Double) {
        guard var turn = h.first else { return (0, 0) }
        var up = 0.0, down = 0.0, going = 0.0, edge = turn
        for x in h {
            if going >= 0, x > edge { edge = x } else if going <= 0, x < edge { edge = x }
            if going == 0 {
                if x - turn >= least { going = 1; edge = x } else if turn - x >= least { going = -1; edge = x }
            } else if going > 0, edge - x >= least {
                up += edge - turn; turn = edge; edge = x; going = -1
            } else if going < 0, x - edge >= least {
                down += turn - edge; turn = edge; edge = x; going = 1
            }
        }
        if going > 0 { up += edge - turn } else if going < 0 { down += turn - edge }
        return (up, down)
    }

    /// How far you'd have gone on the flat for the same work, between two distances.
    public func flatDistance(from: Double = 0, to: Double? = nil) -> Double {
        let end = to ?? distance
        guard let h = heights(), points.count > 1 else { return max(0, end - from) }
        var sum = 0.0, a = 0, b = 0
        for i in points.indices.dropFirst() {
            let step = points[i].distance - points[i - 1].distance
            guard step > 0, points[i].distance > from, points[i - 1].distance < end else { continue }
            // Uphill costs more than downhill gives back, so noise in the height always makes a run look harder and never evens out.
            // Taking the slope over 100 meters keeps that under half a percent.
            while a < i - 1, points[i].distance - points[a + 1].distance >= 50 { a += 1 }
            b = max(b, i)
            while b < points.count - 1, points[b].distance - points[i].distance < 50 { b += 1 }
            let run = points[b].distance - points[a].distance
            let slope = run >= 40 ? (h[b] - h[a]) / run : 0
            sum += (min(end, points[i].distance) - max(from, points[i - 1].distance)) * (1 + (Hill.worth(slope) - 1) * trust)
        }
        return sum
    }

    /// Seconds per meter, as if it had been flat.
    public func flatPace(_ split: Split) -> Double {
        let flat = flatDistance(from: split.from, to: split.to)
        return flat > 0 ? split.moving / flat : 0
    }
}

/// What a time over one distance says about another.
public enum Race {
    /// Riegel's rule: twice as far takes a little more than twice as long.
    public static func riegel(_ time: TimeInterval, over from: Double, to: Double, power: Double = 1.06) -> TimeInterval { time * pow(to / from, power) }

    /// Oxygen a speed needs, in ml/kg/min, for meters per minute (Daniels and Gilbert, 1979).
    static func oxygen(_ speed: Double) -> Double { -4.60 + 0.182258 * speed + 0.000104 * speed * speed }
    /// The share of your most you can hold for this many minutes.
    static func share(_ minutes: Double) -> Double { 0.8 + 0.1894393 * exp(-0.012778 * minutes) + 0.2989558 * exp(-0.1932605 * minutes) }

    /// One number for how fast you are, from any all-out effort between about 3 minutes and 4 hours.
    public static func score(_ time: TimeInterval, over distance: Double) -> Double {
        let minutes = time / 60
        return minutes > 0 ? oxygen(distance / minutes) / share(minutes) : 0
    }

    /// The time somebody with this score would run.
    public static func time(_ score: Double, over distance: Double) -> TimeInterval {
        // A faster time always means a higher score, so halve the gap until it closes.
        var quick = distance / 12, slow = distance / 0.8
        for _ in 0..<60 { let mid = (quick + slow) / 2; if self.score(mid, over: distance) > score { quick = mid } else { slow = mid } }
        return (quick + slow) / 2
    }

    /// Something you ran, and how long ago.
    public struct Proof: Hashable, Sendable {
        public var distance: Double
        public var time: TimeInterval
        public var daysAgo: Double
        public init(distance: Double, time: TimeInterval, daysAgo: Double) { self.distance = distance; self.time = time; self.daysAgo = daysAgo }
        public var score: Double { Race.score(time, over: distance) }
    }

    public struct Guess: Hashable, Sendable {
        /// An honest range, not one false number.
        public var quick, likely, slow: TimeInterval
        /// The run it leans on most, so you can see where it came from.
        public var from: Proof
    }

    /// - Parameter proofs: your best efforts of the last few months. Easy runs only make them look slower, so the best one leads.
    public static func guess(_ distance: Double, from proofs: [Proof]) -> Guess? {
        // Under 1500 m says more about speed than about racing, and nobody's form keeps for four months.
        let fair = proofs.filter { $0.distance >= 1500 && $0.time >= 210 && $0.daysAgo <= 120 && (20...85).contains($0.score) }
        // Older efforts fade a little, and a short one says less about a long race.
        func worth(_ p: Proof) -> Double { p.score * (1 - 0.0004 * max(0, p.daysAgo - 14)) - 1.1 * max(0, log2(distance / p.distance) - 1) }
        guard let best = fair.max(by: { worth($0) < worth($1) }) else { return nil }
        let likely = time(worth(best), over: distance)
        let doubt = 0.015 + 0.012 * abs(log2(distance / best.distance)) + 0.0002 * best.daysAgo
        return Guess(quick: likely * (1 - doubt), likely: likely, slow: likely * (1 + doubt * 1.5), from: best)
    }
}
