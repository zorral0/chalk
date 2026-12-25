import Foundation

/// One heartbeat reading.
public struct Beat: Codable, Hashable, Sendable {
    public var time: TimeInterval
    /// Beats per minute.
    public var rate: Double
    public init(time: TimeInterval, rate: Double) { self.time = time; self.rate = rate }

    /// The readings a heart could have made. AirPods and wrists can lock on to your steps for the first minute or so and say 200, then drop to the truth.
    /// Nobody's heart gets that far above where it settles that soon, so those are left out. The recording itself keeps them.
    public static func trusted(_ beats: [Beat]) -> [Beat] {
        let fair = beats.filter { (30...240).contains($0.rate) }
        guard let start = fair.first?.time else { return [] }
        let settled = fair.filter { (240...600).contains($0.time - start) }.map(\.rate).sorted()
        guard settled.count >= 10 else { return fair }
        let most = settled[settled.count / 2] + 20
        guard let odd = fair.first(where: { $0.rate > most }), odd.time - start <= 120 else { return fair }
        return fair.filter { $0.time - start >= 240 || $0.rate <= most }
    }
}

/// What the scores need to know about you.
public struct Body: Codable, Hashable, Sendable {
    /// The two curves Banister published, from men's and women's blood lactate.
    public enum Curve: String, Codable, CaseIterable, Sendable { case men, women }

    public var resting, highest: Double
    public var curve: Curve
    public var kilograms: Double?

    public init(resting: Double = 60, highest: Double = 190, curve: Curve = .men, kilograms: Double? = nil) {
        self.resting = resting
        self.highest = highest
        self.curve = curve
        self.kilograms = kilograms
    }

    /// Tanaka, Monahan and Seals, 2001. For any one person it can be off by 10 beats or more, so a measured one always wins.
    public static func guessedHighest(age: Double) -> Double { 208 - 0.7 * age }

    /// How far between resting and flat out a heart rate is, from 0 to 1.
    public func reserve(_ rate: Double) -> Double {
        guard highest > resting else { return 0 }
        return min(1, max(0, (rate - resting) / (highest - resting)))
    }
}

/// How much a session took out of you. An hour as hard as you could hold for an hour is 100, whether it was a run or lifting.
public enum Load {
    /// Where an hour's best effort sits in the heart rate reserve.
    static let threshold = 0.85
    /// A reading stands for the time until the next one, but not for longer than this.
    static let longest = 15.0

    /// Banister's training impulse for one minute.
    static func impulse(_ reserve: Double, _ curve: Body.Curve) -> Double {
        switch curve {
        case .men: reserve * 0.64 * exp(1.92 * reserve)
        case .women: reserve * 0.86 * exp(1.67 * reserve)
        }
    }

    /// From heart rate. Nil when too little of the session has any.
    /// - Parameter lasting: how long the session was, so a strap that dropped out for a while doesn't make it look easy.
    public static func fromHeart(_ beats: [Beat], lasting seconds: TimeInterval, body: Body) -> Double? {
        guard seconds > 0, body.highest > body.resting else { return nil }
        var sum = 0.0, covered = 0.0
        for (a, b) in zip(beats, beats.dropFirst()) {
            let time = min(longest, max(0, b.time - a.time))
            sum += impulse(body.reserve(a.rate), body.curve) * time / 60
            covered += time
        }
        guard covered >= seconds * 0.5 else { return nil }
        return sum * max(1, seconds / covered) / (60 * impulse(threshold, body.curve)) * 100
    }

    /// From how hard it felt, 1 to 10, times how long it took (Foster, 2001). An hour's best effort feels like about 8.
    public static func fromFeel(_ effort: Double, lasting seconds: TimeInterval) -> Double {
        min(10, max(0, effort)) * max(0, seconds) / 60 / (8 * 60) * 100
    }
}

/// Where you stand at the end of one day.
public struct Standing: Hashable, Sendable {
    /// Days since the first one.
    public var day: Int
    public var load: Double
    /// What six weeks of training have built up.
    public var fitness: Double
    /// What the last week has cost.
    public var fatigue: Double
    /// How fresh you are: fitness less fatigue, so the three numbers always add up on screen.
    public var form: Double
}

public enum Trend {
    /// The slow average takes this many days to be worth believing.
    public static let settles = 42

    /// Two averages of the same loads, one slow and one quick (Banister's model, in its everyday form).
    /// It's always worked out from the first day, so mending or deleting a bad recording mends every day after it.
    public static func standings(_ loads: [Double], slow: Double = 42, quick: Double = 7) -> [Standing] {
        var fitness = 0.0, fatigue = 0.0
        return loads.enumerated().map { day, load in
            fitness += (load - fitness) * (1 - exp(-1 / slow))
            fatigue += (load - fatigue) * (1 - exp(-1 / quick))
            return Standing(day: day, load: load, fitness: fitness, fatigue: fatigue, form: fitness - fatigue)
        }
    }
}

/// How hard your heart worked, as shares of the fastest it goes.
public enum Zone: Int, CaseIterable, Codable, Sendable {
    case light, easy, steady, hard, allOut

    public var floor: Double { [0, 0.6, 0.7, 0.8, 0.9][rawValue] }
    public static func of(_ rate: Double, highest: Double) -> Zone { allCases.last { rate >= $0.floor * highest } ?? .light }

    public static func times(_ beats: [Beat], highest: Double) -> [Zone: TimeInterval] {
        var out: [Zone: TimeInterval] = [:]
        for (a, b) in zip(beats, beats.dropFirst()) { out[of(a.rate, highest: highest), default: 0] += min(Load.longest, max(0, b.time - a.time)) }
        return out
    }
}
