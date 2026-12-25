import Foundation

/// What the sensors say at one moment of a run. Anything that isn't known is nil.
public struct Moment: Codable, Hashable, Sendable {
    /// Seconds on the clock, pauses left out.
    public var clock: TimeInterval = 0
    /// Seconds spent moving, which leaves out red lights too.
    public var moving: TimeInterval = 0
    public var distance = 0.0
    public var climb = 0.0
    public var altitude: Double?
    /// Seconds for each meter.
    public var pace: Double?
    public var rate: Double?
    /// Steps a minute, both feet.
    public var cadence: Double?
    public var power: Double?
    /// Meters for each step.
    public var stride: Double?
    /// Milliseconds each foot is on the ground.
    public var contact: Double?
    /// Centimeters up and down with each step.
    public var bounce: Double?
    public var energy: Double?
    public init() {}
}

/// Works out everything a runner might want to see from one moment after another. It keeps only what it needs, so it stays small however long the run gets.
public struct Board: Codable, Hashable, Sendable {
    public struct Lap: Codable, Hashable, Identifiable, Sendable {
        public var number = 1
        public var distance = 0.0
        public var time: TimeInterval = 0
        public var climb = 0.0
        /// What the distance would have been on the flat.
        public var flat = 0.0
        public var rate, highestRate, cadence, power: Double?
        public var id: Int { number }
        /// Seconds for each meter. Nil until there's enough to go by.
        public var pace: Double? { distance >= 10 && time > 0 ? time / distance : nil }
        public init() {}
    }

    /// A point on one of the small charts.
    public struct Dot: Codable, Hashable, Sendable {
        public var x, y: Double
        public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    }

    public private(set) var now = Moment()
    public private(set) var laps: [Lap] = []
    /// Seconds in each heart rate zone.
    public private(set) var zones = Array(repeating: 0.0, count: Zone.allCases.count)
    public private(set) var highestRate: Double?
    /// So far, on the same scale as everything else in the log.
    public private(set) var load = 0.0
    /// Meters, as if it had all been flat.
    public private(set) var flat = 0.0
    /// How steep it is, as 0.05 for 5%.
    public private(set) var slope: Double?
    /// Height along the way, and heart rate over time.
    public private(set) var heights: [Dot] = [], pulse: [Dot] = []

    private var body: Body
    private var whole = Means(), lapMeans = Means()
    private var lapStart = Moment(), lapFlat = 0.0
    private var trail: [Step] = []
    private var heightStep = 10.0, pulseStep = 5.0

    /// Weighted by time, so ten seconds of something count for ten seconds.
    private struct Mean: Codable, Hashable, Sendable {
        var sum = 0.0, weight = 0.0
        var value: Double? { weight > 0 ? sum / weight : nil }
        mutating func add(_ x: Double?, _ time: Double) { if let x { sum += x * time; weight += time } }
    }
    private struct Means: Codable, Hashable, Sendable {
        var rate = Mean(), cadence = Mean(), power = Mean(), stride = Mean(), contact = Mean(), bounce = Mean()
        var highest: Double?
        mutating func add(_ m: Moment, _ time: Double) {
            rate.add(m.rate, time); cadence.add(m.cadence, time); power.add(m.power, time)
            stride.add(m.stride, time); contact.add(m.contact, time); bounce.add(m.bounce, time)
            if let r = m.rate { highest = max(highest ?? r, r) }
        }
    }
    /// The last mile or so, a few meters at a time.
    private struct Step: Codable, Hashable, Sendable { var distance, moving: Double; var altitude: Double? }

    public init(body: Body = Body()) { self.body = body }

    // MARK: Taking it in

    public mutating func add(_ m: Moment) {
        let time = m.clock - now.clock, gone = m.distance - now.distance
        // A gap longer than this means the sensors were off, and what they say now isn't true of all of it.
        let counted = min(15, max(0, time))
        if counted > 0 {
            whole.add(m, counted)
            lapMeans.add(m, counted)
            if let r = m.rate {
                highestRate = max(highestRate ?? r, r)
                zones[Zone.of(r, highest: body.highest).rawValue] += counted
                load += Load.impulse(body.reserve(r), body.curve) * counted / 60 / (60 * Load.impulse(Load.threshold, body.curve)) * 100
                if m.clock - (pulse.last?.x ?? -.infinity) >= pulseStep { pulse.append(Dot(m.clock, r)); thin(&pulse, &pulseStep) }
            }
        }
        now = m
        if gone > 0 {
            if m.distance - (trail.last?.distance ?? -.infinity) >= 5 {
                trail.append(Step(distance: m.distance, moving: m.moving, altitude: m.altitude))
                if let first = trail.first, m.distance - first.distance > 1800 { trail.removeFirst(trail.firstIndex { m.distance - $0.distance <= 1700 } ?? 0) }
                slope = steepness()
            }
            flat += gone * Hill.worth(slope ?? 0)
        }
        if let h = m.altitude, m.distance - (heights.last?.x ?? -.infinity) >= heightStep { heights.append(Dot(m.distance, h)); thin(&heights, &heightStep) }
    }

    /// Ends the lap you're in and starts the next. Answers with the one that ended.
    @discardableResult public mutating func lap() -> Lap {
        var done = lapNow
        done.number = laps.count + 1
        laps.append(done)
        (lapStart, lapFlat, lapMeans) = (now, flat, Means())
        return done
    }

    // MARK: Reading it

    public var lapNow: Lap {
        var l = Lap()
        l.number = laps.count + 1
        (l.distance, l.time) = (max(0, now.distance - lapStart.distance), max(0, now.clock - lapStart.clock))
        (l.climb, l.flat) = (max(0, now.climb - lapStart.climb), flat - lapFlat)
        (l.rate, l.highestRate, l.cadence, l.power) = (lapMeans.rate.value, lapMeans.highest, lapMeans.cadence.value, lapMeans.power.value)
        return l
    }
    /// The lap before this one.
    public var lapBefore: Lap? { laps.last }

    public var averagePace: Double? { now.distance >= 20 && now.moving > 0 ? now.moving / now.distance : nil }
    public var averageRate: Double? { whole.rate.value }
    public var averageCadence: Double? { whole.cadence.value }
    public var averagePower: Double? { whole.power.value }
    public var averageStride: Double? { whole.stride.value }
    public var averageContact: Double? { whole.contact.value }
    public var averageBounce: Double? { whole.bounce.value }

    /// The averages worth keeping with the run.
    public var form: Run.Form? {
        let f = Run.Form(cadence: averageCadence, power: averagePower, stride: averageStride, contact: averageContact, bounce: averageBounce, energy: now.energy)
        return f.isEmpty ? nil : f
    }

    /// Pace over the last so many meters, or over the whole run while it's shorter than that.
    public func pace(last meters: Double) -> Double? {
        guard now.distance > meters else { return averagePace }
        let from = now.distance - meters
        guard let i = trail.firstIndex(where: { $0.distance >= from }) else { return averagePace }
        let step = trail[i], gone = now.distance - step.distance
        return gone >= meters * 0.5 ? (now.moving - step.moving) / gone : averagePace
    }

    /// The pace this effort would give on the flat.
    public var flatPace: Double? { now.pace.map { $0 / Hill.worth(slope ?? 0) } }
    public var averageFlatPace: Double? { flat >= 20 && now.moving > 0 ? now.moving / flat : nil }
    /// Meters climbed in an hour at this rate.
    public var climbRate: Double? { slope.flatMap { s in now.pace.map { max(0, s / $0 * 3600) } } }
    public var zone: Zone? { now.rate.map { Zone.of($0, highest: body.highest) } }

    /// When you'd get to this distance, in seconds on the clock from the start.
    public func finish(at goal: Double) -> TimeInterval? {
        guard now.distance < goal else { return nil }
        guard now.distance >= 200, let all = averagePace, let late = pace(last: 1000) else { return nil }
        // Early on it goes by the whole run, and closer to the end by how you're going now.
        let part = now.distance / goal
        return now.clock + (goal - now.distance) * (all * (1 - part) + late * part)
    }

    // MARK: Inside

    /// The slope of the straight line that fits the last 80 meters best.
    private func steepness() -> Double? {
        let near = trail.reversed().prefix { now.distance - $0.distance <= 80 }.compactMap { s in s.altitude.map { (x: s.distance, y: $0) } }
        guard near.count >= 6, let a = near.first, let b = near.last, a.x - b.x >= 45 else { return near.isEmpty ? nil : slope }
        let n = Double(near.count), mx = near.reduce(0) { $0 + $1.x } / n, my = near.reduce(0) { $0 + $1.y } / n
        let up = near.reduce(0) { $0 + ($1.x - mx) * ($1.y - my) }, along = near.reduce(0) { $0 + ($1.x - mx) * ($1.x - mx) }
        return along > 0 ? min(0.45, max(-0.45, up / along)) : nil
    }

    /// Keeps a chart to about a hundred points by dropping every other one when it gets full.
    private func thin(_ dots: inout [Dot], _ step: inout Double) {
        guard dots.count > 160 else { return }
        dots = dots.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        step *= 2
    }
}
