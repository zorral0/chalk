import ChalkCore
import SwiftUI

/// Something worth a look while you run, shown over everything for a few seconds.
struct RunFlash: Equatable {
    enum What: Equatable {
        case split(Int, every: Double, time: TimeInterval, before: TimeInterval?), step(Step), lap(Board.Lap, before: Board.Lap?), workoutDone
        case alert(Watchdog.Bark), goal(lead: Double?)
        case stretch(Stretch, best: TimeInterval?), stretchDone(String, time: TimeInterval, best: TimeInterval?)
    }
    var what: What
    var until: Date
}

/// Everything the pages show, at one moment.
struct RunFace: Equatable {
    var board = Board()
    /// Seconds on the clock right now.
    var time: TimeInterval = 0
    var date = Date.now
    var isPaused = false
    var highest = 190.0
    /// How long each finished split took, and how far each one is.
    var splits: [TimeInterval] = []
    var splitEvery = Show.unit
    /// Meters and seconds into the split you're in.
    var hereDistance = 0.0, hereTime: TimeInterval = 0
    var chase: Chase?
    /// Meters to run in all, when there's an end to it.
    var goal: Double?
    /// Straight back to the start, in meters.
    var home: Double?
    /// From 0 to 1.
    var battery: Double?

    var distance: Double { board.now.distance }
    var pace: Double? { isPaused ? nil : board.now.pace }
    var rate: Double? { board.now.rate }
    /// The lap you're in, with its clock running on between readings.
    var lap: Board.Lap { var l = board.lapNow; l.time += max(0, min(3, time - board.now.clock)); return l }
    /// Against one of your own runs, standing still counts for neither of you.
    var chaseTime: TimeInterval { chase?.isEven == false ? board.now.moving : time }
    var lead: (seconds: Double, meters: Double)? { chase.map { $0.lead(distance: distance, time: chaseTime) } }

    /// A field's number and unit. Nil when it isn't known yet.
    func figure(_ f: Field) -> (value: String, unit: String)? {
        func paced(_ p: Double?) -> (String, String)? { p.map { (Show.paceOnly($0), "/" + Show.unitName) } }
        func whole(_ x: Double?, _ unit: String) -> (String, String)? { x.map { ("\(Int($0.rounded()))", unit) } }
        func far(_ m: Double) -> (String, String) { m < 1000 && Show.metric ? ("\(Int(m.rounded()))", "m") : (Show.number(m / Show.unit, 2), Show.unitName) }
        func high(_ m: Double) -> (String, String) { let p = Show.height(m).split(separator: " "); return (String(p.first ?? "0"), String(p.last ?? "")) }
        let b = board, lap = self.lap
        switch f {
        case .distance: return (Show.number(distance / Show.unit, 2), Show.unitName)
        case .time: return (Show.clock(time.rounded(.down)), "")
        case .movingTime: return (Show.clock(b.now.moving.rounded(.down)), "")
        case .dayTime: return (Show.time(date), "")
        case .battery: return whole(battery.map { $0 * 100 }, "%")
        case .pace: return paced(pace)
        case .averagePace: return paced(b.averagePace)
        case .rollingPace: return paced(b.pace(last: Show.unit))
        case .flatPace: return isPaused ? nil : paced(b.flatPace)
        case .averageFlatPace: return paced(b.averageFlatPace)
        case .rate: return whole(b.now.rate, "bpm")
        case .averageRate: return whole(b.averageRate, "bpm")
        case .highestRate: return whole(b.highestRate, "bpm")
        case .zone: return b.zone.map { ($0.name, "") }
        case .zoneTime: return b.zone.map { (Show.clock(b.zones[$0.rawValue]), "") }
        case .share: return whole(b.now.rate.map { $0 / highest * 100 }, "%")
        case .lapPace: return paced(lap.pace)
        case .lapTime: return (Show.clock(lap.time.rounded(.down)), "")
        case .lapDistance: return (Show.number(lap.distance / Show.unit, 2), Show.unitName)
        case .lapRate: return whole(lap.rate, "bpm")
        case .lapBefore: return paced(b.lapBefore?.pace)
        case .splitPace: return hereDistance > 30 ? paced(hereTime / hereDistance) : nil
        case .splitTime: return (Show.clock(hereTime.rounded(.down)), "")
        case .cadence: return whole(b.now.cadence, "spm")
        case .averageCadence: return whole(b.averageCadence, "spm")
        case .stride: return b.now.stride.map { Show.metric ? (Show.number($0, 2), "m") : (Show.number($0 * 3.28084, 1), "ft") }
        case .power: return whole(b.now.power, "w")
        case .averagePower: return whole(b.averagePower, "w")
        case .contact: return whole(b.now.contact, "ms")
        case .bounce: return b.now.bounce.map { Show.metric ? (Show.number($0, 1), "cm") : (Show.number($0 / 2.54, 1), "in") }
        case .climb: return high(b.now.climb)
        case .height: return b.now.altitude.map(high)
        case .slope: return b.slope.map { (Show.signless($0 * 100), "%") }
        case .climbRate: return b.climbRate.map { let h = high($0); return (h.0, h.1 + "/h") }
        case .energy: return whole(b.now.energy, "cal")
        case .load: return whole(b.load, "")
        case .lead: return lead.map { (Self.signed($0.seconds), "") }
        case .left: return goal.map { far(max(0, $0 - distance)) }
        case .finish: return goal.flatMap { b.finish(at: $0) }.map { (Show.clock($0), "") }
        case .home: return home.map(far)
        }
    }

    /// "+0:12" when you're ahead and "−0:08" when you're behind.
    static func signed(_ seconds: Double) -> String { (seconds.rounded() < 0 ? "−" : "+") + Show.clock(abs(seconds)) }
}
