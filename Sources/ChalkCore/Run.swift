import Foundation

/// One run: what it's called and how it was recorded. The readings themselves are kept beside it.
public struct Run: Codable, Hashable, Identifiable, Sendable {
    public enum Source: String, Codable, Sendable { case phone, watch, health, strava, file, sample }

    /// Totals somebody else worked out, for a run that came without its readings.
    public struct Told: Codable, Hashable, Sendable {
        public var distance: Double
        public var moving, elapsed: TimeInterval
        public var climb, averageRate, highestRate: Double?
        public init(distance: Double, moving: TimeInterval, elapsed: TimeInterval, climb: Double? = nil, averageRate: Double? = nil, highestRate: Double? = nil) {
            self.distance = distance; self.moving = moving; self.elapsed = elapsed
            self.climb = climb; self.averageRate = averageRate; self.highestRate = highestRate
        }
    }

    public var id: UUID
    public var name: String
    public var start: Date
    /// Where it was, so a morning run abroad stays a morning run.
    public var zone: String
    public var source: Source
    /// What the place it came from calls it, so bringing it in twice doesn't make two.
    public var key: String?
    public var note: String
    /// How hard it felt, 1 to 10.
    public var effort: Double?
    public var isRace, isIndoor: Bool
    public var shoe: UUID?
    public var pauses: [Span]
    /// When the lap button was pressed.
    public var laps: [TimeInterval]
    public var told: Told?
    /// The route came as a line with no times, so it can be drawn but says nothing about splits. The totals are what the app it came from said.
    public var isLine = false
    /// How you ran, on average, when the watch measured it.
    public var form: Form?

    public struct Form: Codable, Hashable, Sendable {
        /// Steps a minute, watts, meters for each step, milliseconds on the ground, and centimeters up and down.
        public var cadence, power, stride, contact, bounce, energy: Double?
        public init(cadence: Double? = nil, power: Double? = nil, stride: Double? = nil, contact: Double? = nil, bounce: Double? = nil, energy: Double? = nil) {
            self.cadence = cadence; self.power = power; self.stride = stride; self.contact = contact; self.bounce = bounce; self.energy = energy
        }
        public var isEmpty: Bool { [cadence, power, stride, contact, bounce, energy].allSatisfy { $0 == nil } }
    }
    /// Off when the GPS got it wrong. It stays in the log but can't set a record or a prediction.
    public var countsForRecords: Bool

    public init(id: UUID = UUID(), name: String, start: Date, zone: String = TimeZone.current.identifier, source: Source, key: String? = nil, note: String = "", effort: Double? = nil,
                isRace: Bool = false, isIndoor: Bool = false, shoe: UUID? = nil, pauses: [Span] = [], laps: [TimeInterval] = [], told: Told? = nil, countsForRecords: Bool = true) {
        self.id = id; self.name = name; self.start = start; self.zone = zone; self.source = source; self.key = key; self.note = note; self.effort = effort
        self.isRace = isRace; self.isIndoor = isIndoor; self.shoe = shoe; self.pauses = pauses; self.laps = laps; self.told = told; self.countsForRecords = countsForRecords
    }

    /// Anything added later is allowed to be missing, so old files always open.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        start = try c.decode(Date.self, forKey: .start)
        zone = try c.decodeIfPresent(String.self, forKey: .zone) ?? TimeZone.current.identifier
        source = try c.decodeIfPresent(Source.self, forKey: .source) ?? .file
        key = try c.decodeIfPresent(String.self, forKey: .key)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        effort = try c.decodeIfPresent(Double.self, forKey: .effort)
        isRace = try c.decodeIfPresent(Bool.self, forKey: .isRace) ?? false
        isIndoor = try c.decodeIfPresent(Bool.self, forKey: .isIndoor) ?? false
        shoe = try c.decodeIfPresent(UUID.self, forKey: .shoe)
        pauses = try c.decodeIfPresent([Span].self, forKey: .pauses) ?? []
        laps = try c.decodeIfPresent([TimeInterval].self, forKey: .laps) ?? []
        told = try c.decodeIfPresent(Told.self, forKey: .told)
        isLine = try c.decodeIfPresent(Bool.self, forKey: .isLine) ?? false
        form = try c.decodeIfPresent(Form.self, forKey: .form)
        countsForRecords = try c.decodeIfPresent(Bool.self, forKey: .countsForRecords) ?? true
    }

    public var timeZone: TimeZone { TimeZone(identifier: zone) ?? .current }

    public static func usualName(at date: Date, zone: TimeZone = .current) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        switch c.component(.hour, from: date) {
        case 4..<11: return "Morning Run"
        case 11..<14: return "Lunch Run"
        case 14..<18: return "Afternoon Run"
        case 18..<22: return "Evening Run"
        default: return "Night Run"
        }
    }
}

/// A line of places kept small: eight bytes for each, right to a hand's width. A plain list still opens too.
@propertyWrapper public struct Packed: Codable, Hashable, Sendable {
    public var wrappedValue: [Place]
    public init(wrappedValue: [Place]) { self.wrappedValue = wrappedValue }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        guard let data = try? c.decode(Data.self) else { wrappedValue = try c.decode([Place].self); return }
        let bytes = [UInt8](data)
        func read(_ i: Int) -> Double { Double(Int32(bitPattern: UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16 | UInt32(bytes[i + 3]) << 24)) / 1e6 }
        wrappedValue = stride(from: 0, to: bytes.count - 7, by: 8).map { Place(read($0), read($0 + 4)) }
    }

    public func encode(to encoder: Encoder) throws {
        var data = Data(capacity: wrappedValue.count * 8)
        for p in wrappedValue { for x in [p.latitude, p.longitude] { withUnsafeBytes(of: Int32((min(180, max(-180, x)) * 1e6).rounded()).littleEndian) { data.append(contentsOf: $0) } } }
        var c = encoder.singleValueContainer()
        try c.encode(data)
    }
}

public struct Place: Codable, Hashable, Sendable {
    public var latitude, longitude: Double
    public init(_ latitude: Double, _ longitude: Double) { self.latitude = latitude; self.longitude = longitude }

    public func meters(to b: Place) -> Double {
        Earth.meters(Fix(time: 0, latitude: latitude, longitude: longitude), Fix(time: 0, latitude: b.latitude, longitude: b.longitude))
    }
}

/// Everything about a run that's slow to work out and doesn't depend on you, so it's worked out once and kept.
public struct Digest: Codable, Hashable, Sendable {
    /// Goes up whenever the way any of this is worked out changes, which throws the kept ones away.
    public static let current = 3

    public struct Best: Codable, Hashable, Sendable {
        public var mark: Mark
        public var time: TimeInterval
        public var from: Double
        /// Seconds paused in it that were left out.
        public var paused: TimeInterval?
    }

    public var version = Digest.current
    public var distance = 0.0
    public var moving: TimeInterval = 0
    public var elapsed: TimeInterval = 0
    public var up = 0.0
    public var down = 0.0
    /// What the distance would have been on the flat for the same work.
    public var flat = 0.0
    /// Seconds spent at each heart rate. Load and zones both come from this, so changing your highest heart rate mends every run at once.
    public var rates: [Int: Double] = [:]
    public var averageRate, highestRate: Double?
    public var bests: [Best] = []
    /// The way it went, light enough to draw hundreds of.
    public var path: [Place] = []

    public init() {}

    /// The run as one effort, when it's just over a distance people race.
    private var whole: [Best] {
        guard distance > 0, elapsed > 0 else { return [] }
        let paused = Effort.leftOut(elapsed - moving, of: elapsed)
        return Mark.allCases.filter { $0.rawValue <= distance && $0.rawValue >= distance * 0.97 }.map { Best(mark: $0, time: (elapsed - paused) * $0.rawValue / distance, from: 0, paused: paused > 0 ? paused : nil) }
    }

    public init(_ run: Run, track raw: Track, beats: [Beat]) {
        let track = run.isLine ? raw : raw.matching(run.told)
        if run.isLine, let told = run.told {
            distance = told.distance; moving = told.moving; elapsed = max(told.moving, told.elapsed); up = told.climb ?? 0; flat = told.distance
            path = track.thinned()
            // Only the whole of it can be a record: 5.02 km says what 5 took, near enough.
            bests = whole
        } else if track.distance > 0 {
            distance = track.distance; moving = track.moving; elapsed = track.elapsed
            (up, down) = track.climb()
            // A watch feels climbing in the air pressure. The heights along its route drift by many meters.
            if let climb = run.told?.climb { (up, down) = (climb, max(0, climb - ((track.points.last { $0.altitude != nil }?.altitude ?? 0) - (track.points.first { $0.altitude != nil }?.altitude ?? 0)))) }
            flat = track.flatDistance()
            bests = run.isIndoor ? [] : track.bests().map { Best(mark: $0.key, time: $0.value.time, from: $0.value.from, paused: $0.value.paused > 0 ? $0.value.paused : nil) }
            // A run that reads 5.00 km is a 5 km, even if it's a step short.
            if !run.isIndoor, let m = Mark.allCases.first(where: { $0.rawValue > distance && $0.rawValue - distance < 5 }) {
                let paused = Effort.leftOut(run.pauses.reduce(0) { $0 + $1.length }, of: elapsed)
                bests.append(Best(mark: m, time: elapsed - paused, from: 0, paused: paused > 0 ? paused : nil))
            }
            bests.sort { $0.mark.rawValue < $1.mark.rawValue }
            path = track.thinned()
        } else if let told = run.told {
            distance = told.distance; moving = told.moving; elapsed = max(told.moving, told.elapsed); up = told.climb ?? 0; flat = told.distance
            // Another app measured it outdoors and only its route is missing.
            if run.source == .health, !run.isIndoor { bests = whole }
        }
        let good = Beat.trusted(beats)
        for (a, b) in zip(good, good.dropFirst()) { rates[Int(a.rate.rounded()), default: 0] += min(Load.longest, max(0, b.time - a.time)) }
        let total = rates.values.reduce(0, +)
        averageRate = total > 0 ? rates.reduce(0) { $0 + Double($1.key) * $1.value } / total : run.told?.averageRate
        // One odd reading isn't your highest: it has to last five seconds.
        var seen = 0.0
        highestRate = rates.keys.sorted(by: >).first { seen += rates[$0] ?? 0; return seen >= 5 }.map(Double.init) ?? run.told?.highestRate
    }

    /// Seconds for each meter.
    public func pace(race: Bool = false) -> Double { distance > 0 ? (race ? elapsed : moving) / distance : 0 }
    public var flatPace: Double { flat > 0 ? moving / flat : 0 }
}

extension Track {
    /// The line it took, with a point every few meters.
    public func thinned(to count: Int = 260) -> [Place] {
        let step = max(8, distance / Double(count))
        var out: [Place] = [], next = 0.0
        for p in points where p.distance >= next { out.append(Place(p.latitude, p.longitude)); next = p.distance + step }
        if let last = points.last, out.last != Place(last.latitude, last.longitude) { out.append(Place(last.latitude, last.longitude)) }
        return out
    }
}

extension Load {
    /// The same as from readings, but from how long was spent at each heart rate.
    public static func fromRates(_ rates: [Int: Double], lasting seconds: TimeInterval, body: Body) -> Double? {
        let covered = rates.values.reduce(0, +)
        guard seconds > 0, body.highest > body.resting, covered >= seconds * 0.5 else { return nil }
        let sum = rates.reduce(0) { $0 + impulse(body.reserve(Double($1.key)), body.curve) * $1.value / 60 }
        return sum * max(1, seconds / covered) / (60 * impulse(threshold, body.curve)) * 100
    }

    /// With no heart rate and no word on how it felt, pace has to do: hours, times how close to your one-hour pace, squared.
    /// - Parameter threshold: meters each second you could hold for an hour.
    public static func fromPace(flat: Double, moving: TimeInterval, threshold: Double) -> Double {
        guard moving > 0, threshold > 0 else { return 0 }
        let share = min(1.3, flat / moving / threshold)
        return moving / 3600 * share * share * 100
    }

    /// Where a load came from, so the app can say.
    public enum Basis: String, Codable, Sendable { case heart, feel, pace }

    /// Heart rate first, then how it felt, then pace.
    public static func of(_ run: Run, _ digest: Digest, body: Body, threshold: Double) -> (load: Double, basis: Basis) {
        if let load = fromRates(digest.rates, lasting: digest.moving, body: body) { return (load, .heart) }
        if let effort = run.effort { return (fromFeel(effort, lasting: digest.moving), .feel) }
        return (fromPace(flat: digest.flat, moving: digest.moving, threshold: threshold), .pace)
    }
}

extension Zone {
    public static func times(_ rates: [Int: Double], highest: Double) -> [Zone: TimeInterval] {
        rates.reduce(into: [:]) { $0[of(Double($1.key), highest: highest), default: 0] += $1.value }
    }
}
