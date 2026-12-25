import Foundation

/// One number you can put on the watch.
public enum Field: String, Codable, CaseIterable, Identifiable, Sendable {
    case distance, time, movingTime, dayTime
    case pace, averagePace, rollingPace, flatPace, averageFlatPace
    case rate, averageRate, highestRate, zone, zoneTime, share
    case lapPace, lapTime, lapDistance, lapRate, lapBefore
    case splitPace, splitTime
    case cadence, averageCadence, stride, power, averagePower, contact, bounce
    case climb, height, slope, climbRate
    case energy, load
    case lead, left, finish, home, battery
    public var id: String { rawValue }

    public enum Group: String, CaseIterable, Sendable { case basics, pace, heart, laps, form, hills, effort, ahead }
    public var group: Group {
        switch self {
        case .distance, .time, .movingTime, .dayTime, .battery: .basics
        case .pace, .averagePace, .rollingPace, .flatPace, .averageFlatPace: .pace
        case .rate, .averageRate, .highestRate, .zone, .zoneTime, .share: .heart
        case .lapPace, .lapTime, .lapDistance, .lapRate, .lapBefore, .splitPace, .splitTime: .laps
        case .cadence, .averageCadence, .stride, .power, .averagePower, .contact, .bounce: .form
        case .climb, .height, .slope, .climbRate: .hills
        case .energy, .load: .effort
        case .lead, .left, .finish, .home: .ahead
        }
    }
}

/// One page on the watch while you run.
public struct Screen: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case numbers, heart, laps, splits, hills, map }
    public var id: UUID
    public var kind: Kind
    /// What's on it, for a page of numbers. The first one is the biggest.
    public var fields: [Field]
    public init(id: UUID = UUID(), _ kind: Kind, _ fields: [Field] = []) { self.id = id; self.kind = kind; self.fields = fields }
    /// More than this can't be read on the move.
    public static let most = 6

    /// What you start with. Each keeps the same id everywhere, so the phone and the watch mean the same page.
    public static let usual: [Screen] = {
        func page(_ n: Int, _ kind: Kind, _ fields: [Field] = []) -> Screen { Screen(id: Import.id(for: "usual page \(n)"), kind, fields) }
        return [page(0, .numbers, [.distance, .pace, .time, .rate]), page(1, .numbers, [.lapPace, .lapDistance, .lapTime, .averagePace]), page(2, .heart), page(3, .map), page(4, .splits), page(5, .laps),
                page(6, .numbers, [.cadence, .stride, .power, .contact, .bounce]), page(7, .hills)]
    }()
}

/// How the watch behaves on a run. You can change it on either end, and the newest one counts.
public struct Setup: Codable, Hashable, Sendable {
    /// What a tap does.
    public enum Touch: String, Codable, CaseIterable, Sendable { case lap, pause, page, nothing }

    public var screens = Screen.usual
    /// Tapping the screen twice, and pinching two fingers together twice.
    public var doubleTap = Touch.lap, pinch = Touch.lap
    /// Seconds before it starts.
    public var countdown = 3
    public var pausesItself = false
    /// Meters between automatic splits. Nil is a kilometer or a mile.
    public var splitEvery: Double?
    public var alerts = Alerts()
    /// Through headphones, never out loud.
    public var speaks = true
    public var changed = Date.distantPast
    public init() {}

    /// Anything added later, or gone since, is allowed to be missing.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ usual: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? usual }
        screens = read(.screens, screens)
        doubleTap = read(.doubleTap, doubleTap)
        pinch = read(.pinch, pinch)
        countdown = read(.countdown, countdown)
        pausesItself = read(.pausesItself, pausesItself)
        splitEvery = (try? c.decodeIfPresent(Double.self, forKey: .splitEvery)) ?? nil
        alerts = read(.alerts, alerts)
        speaks = read(.speaks, speaks)
        changed = read(.changed, changed)
    }
}

/// What's worth a tap on the wrist.
public struct Alerts: Codable, Hashable, Sendable {
    public enum Every: Codable, Hashable, Sendable { case distance(Double), time(TimeInterval) }
    public var rate: ClosedRange<Double>?
    /// Seconds for each meter, quickest first.
    public var pace: ClosedRange<Double>?
    public var reminder: Every?
    public var words = "Drink"
    public init() {}
    public var isEmpty: Bool { rate == nil && pace == nil && reminder == nil }
}

/// Decides when an alert has something to say, without nagging.
public struct Watchdog: Codable, Hashable, Sendable {
    public enum Bark: Hashable, Sendable { case rateHigh(Double), rateLow(Double), tooFast(Double), tooSlow(Double), reminder(String) }

    private var outside: [String: TimeInterval] = [:], said: [String: TimeInterval] = [:]
    private var reminders = 0
    /// Seconds something has to last before it's said, and before it's said again.
    private static let patience = 10.0, again = 45.0

    public init() {}

    public mutating func look(_ alerts: Alerts, clock: TimeInterval, distance: Double, rate: Double?, pace: Double?) -> Bark? {
        if let every = alerts.reminder {
            let count: Int = switch every { case .distance(let d): d > 0 ? Int(distance / d) : 0; case .time(let t): t > 0 ? Int(clock / t) : 0 }
            if count > reminders { reminders = count; return .reminder(alerts.words) }
        }
        // A heart needs a while to get going, and so does GPS.
        if let range = alerts.rate, let rate {
            if holds("high", rate > range.upperBound, clock) { return .rateHigh(rate) }
            if holds("low", rate < range.lowerBound && clock > 180, clock) { return .rateLow(rate) }
        }
        if let range = alerts.pace, let pace, clock > 30 {
            if holds("fast", pace < range.lowerBound, clock) { return .tooFast(pace) }
            if holds("slow", pace > range.upperBound, clock) { return .tooSlow(pace) }
        }
        return nil
    }

    private mutating func holds(_ name: String, _ isOut: Bool, _ clock: TimeInterval) -> Bool {
        guard isOut else { outside[name] = nil; return false }
        let since = outside[name] ?? clock
        outside[name] = since
        guard clock - since >= Self.patience, clock - (said[name] ?? -.infinity) >= Self.again else { return false }
        said[name] = clock
        return true
    }
}
