import ChalkCore
import SwiftUI

// What the Mac doesn't have.

enum RunRecorder { enum Signal { case finding, good, lost, off } }

/// Runs somebody never ran, for the pictures.
enum Fake {
    static var body: ChalkCore.Body { .init(resting: 50, highest: 195) }
    static func moment(_ s: Double, _ d: Double, _ rate: Double?) -> Moment {
        var m = Moment()
        (m.clock, m.moving, m.distance, m.rate) = (s, s, d, rate)
        (m.pace, m.altitude, m.climb) = (0.31 + 0.02 * sin(s / 40), 62 + 14 * sin(d / 700) + 5 * sin(d / 190), d * 0.0085)
        (m.cadence, m.power, m.stride, m.contact, m.bounce, m.energy) = (171 + 3 * sin(s / 25), 262 + 14 * sin(s / 31), 1.12, 243, 8.6, s * 0.2)
        return m
    }
    static func face(_ seconds: Int, laps: [Int] = [], chase: Chase? = nil, goal: Double? = nil, beats: Bool = true, long: Bool = false) -> RunFace {
        var b = Board(body: body), d = 0.0, splits = SplitClock(unit: Show.unit)
        for s in 0...seconds {
            let p = 0.312 + 0.018 * sin(Double(s) / 160) - 0.012 * Double(s) / Double(max(1, seconds))
            if s > 0 { d += 1 / p }
            b.add(moment(Double(s), d, beats ? min(188, 96 + 60 * (1 - exp(-Double(s) / 180)) + 14 * sin(Double(s) / 140) + 22 * Double(s) / Double(seconds + 1)) : nil))
            _ = splits.move(distance: d, moving: Double(s))
            if laps.contains(s) { b.lap() }
        }
        let now = splits.now(distance: d, moving: Double(seconds))
        return RunFace(board: b, time: Double(seconds) + 0.4, highest: 195, splits: splits.done, hereDistance: now.distance, hereTime: now.time, chase: chase, goal: goal ?? chase?.distance, home: 742, battery: 0.71)
    }
    static let loop: [Place] = (0...80).map { n in let a = Double(n) / 80 * 2 * .pi; return Place(45.42 + 0.006 * sin(a) + 0.0012 * sin(3 * a), -75.69 + 0.009 * cos(a) - 0.0015 * cos(4 * a)) }
}
