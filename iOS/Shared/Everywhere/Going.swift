import ChalkCore
import Foundation

// What the numbers on the wrist and on the phone are worked out from while a run is still going. No sensors in here, so it can be checked on its own.

/// Distance and moving time from GPS as it arrives. Going over the whole run every second would cost the battery,
/// so only the last few minutes are, and the rest is put aside. It comes out the same as the finished run does on the phone.
struct LiveTrack {
    private(set) var distance = 0.0
    private(set) var moving = 0.0
    /// Seconds for each meter over the last stretch, or nil while standing still.
    private(set) var pace: Double?

    private var tail: [Fix] = []
    private var aside = (distance: 0.0, moving: 0.0)
    /// The moment everything before is put aside.
    private var cut = -Double.infinity
    /// How far back the pace looks. Shorter jumps about, longer lags behind.
    private static let stretch = 18.0

    init() {}

    /// Picks a run back up from its readings.
    init(_ fixes: [Fix], pauses: [Span]) {
        guard let last = fixes.last else { return }
        let whole = Track(fixes, pauses: pauses)
        (distance, moving) = (whole.distance, whole.moving)
        guard let edge = whole.points.last(where: { $0.time <= last.time - 40 }) else { tail = fixes; return }
        aside = (edge.distance, edge.moving)
        cut = edge.time
        tail = fixes.filter { $0.time >= cut - 20 }
    }

    mutating func add(_ fix: Fix, pauses: [Span]) {
        tail.append(fix)
        let near = pauses.filter { $0.end >= tail[0].time }, track = Track(tail, pauses: near)
        // Readings from just before the cut are kept so that the first ones after it are evened out the same way as ever.
        let before = track.points.last { $0.time <= cut }
        distance = aside.distance + track.distance - (before?.distance ?? 0)
        moving = aside.moving + track.moving - (before?.moving ?? 0)
        look(track, since: near.last?.end)

        if tail.count > 150, let edge = track.points.last(where: { $0.time <= fix.time - 40 }), edge.time > cut {
            aside = (aside.distance + edge.distance - (before?.distance ?? 0), aside.moving + edge.moving - (before?.moving ?? 0))
            cut = edge.time
            tail.removeAll { $0.time < cut - 20 }
        } else if tail.count > 600, track.points.isEmpty { tail.removeAll() }
    }

    private mutating func look(_ track: Track, since pause: TimeInterval?) {
        pace = nil
        guard let last = track.points.last else { return }
        let start = max(last.time - Self.stretch, pause ?? 0)
        guard let first = track.points.first(where: { $0.time >= start }) else { return }
        let time = last.time - first.time, distance = last.distance - first.distance
        if time >= 6, distance / time >= 0.7 { pace = time / distance }
    }
}

/// Pace indoors, where distance comes from your steps a few seconds at a time.
struct StepPace {
    private var seen: [(time: TimeInterval, distance: Double)] = []

    mutating func add(_ distance: Double, at time: TimeInterval) {
        if distance != seen.last?.distance { seen.append((time, distance)) }
        while seen.count > 2, time - seen[1].time >= 20 { seen.removeFirst() }
    }

    func pace(at time: TimeInterval) -> Double? {
        guard let first = seen.first, let last = seen.last, last.distance > first.distance, time - last.time < 12 else { return nil }
        return (last.time - first.time) / (last.distance - first.distance)
    }
}

/// How long each kilometer or mile took, as they're finished.
struct SplitClock {
    let unit: Double
    /// Moving seconds for each whole one so far.
    private(set) var done: [TimeInterval] = []
    private var last = (distance: 0.0, moving: 0.0)
    private var from = 0.0

    init(unit: Double) { self.unit = unit }

    init(unit: Double, track: Track) {
        self.unit = unit
        var marks = [0.0]
        while let m = track.moving(at: unit * Double(marks.count)) { marks.append(m) }
        done = zip(marks, marks.dropFirst()).map { $1 - $0 }
        from = marks[marks.count - 1]
        last = (track.distance, track.moving)
    }

    /// Answers true when that finished one.
    mutating func move(distance: Double, moving: TimeInterval) -> Bool {
        defer { last = (distance, moving) }
        var finished = false
        while distance >= unit * Double(done.count + 1) {
            let mark = unit * Double(done.count + 1), step = distance - last.distance
            let at = step > 0 ? last.moving + (moving - last.moving) * min(1, max(0, (mark - last.distance) / step)) : moving
            done.append(at - from)
            from = at
            finished = true
        }
        return finished
    }

    /// How the one you're in is going.
    func now(distance: Double, moving: TimeInterval) -> (distance: Double, time: TimeInterval) { (max(0, distance - unit * Double(done.count)), max(0, moving - from)) }
}

/// Meters climbed so far. It works like ChalkCore's Track.climb, one height at a time.
struct LiveClimb {
    private var turn: Double?
    private var edge = 0.0, going = 0.0, up = 0.0, even = 0.0
    private static let least = 2.0

    var meters: Double { up + (going > 0 ? edge - (turn ?? edge) : 0) }

    mutating func add(_ height: Double) {
        guard let turn else { (self.turn, edge, even) = (height, height, height); return }
        // Evened out over about the last ten seconds.
        even += (height - even) * 0.15
        if going > 0 {
            if even > edge { edge = even } else if edge - even >= Self.least { up += edge - turn; self.turn = edge; edge = even; going = -1 }
        } else if going < 0 {
            if even < edge { edge = even } else if even - edge >= Self.least { self.turn = edge; edge = even; going = 1 }
        } else if abs(even - turn) >= Self.least { going = even > turn ? 1 : -1; edge = even }
    }
}

/// Three taps before something ends, one for each second.
struct LastSeconds {
    private var said = 4

    /// Answers true once as each of the last three seconds begins.
    mutating func look(_ left: TimeInterval?) -> Bool {
        guard let left, left > 0 else { said = 4; return false }
        let n = left > 3 ? 4 : Int(left.rounded(.up))
        defer { said = n }
        return n < said
    }
}
