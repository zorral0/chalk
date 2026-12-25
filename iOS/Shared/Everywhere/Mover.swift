import ChalkCore
import SwiftUI

// A jointed figure that does an exercise. Every movement is two poses in centimeters, and everything between them is worked out,
// so arms and legs keep their length. It faces right, stands on y = 0, and y goes up.

struct MovePoint: Hashable {
    var x, y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    static func + (a: MovePoint, b: MovePoint) -> MovePoint { MovePoint(a.x + b.x, a.y + b.y) }
    static func - (a: MovePoint, b: MovePoint) -> MovePoint { MovePoint(a.x - b.x, a.y - b.y) }
    static func * (a: MovePoint, k: Double) -> MovePoint { MovePoint(a.x * k, a.y * k) }
    var length: Double { hypot(x, y) }
    func to(_ b: MovePoint, _ t: Double) -> MovePoint { self + (b - self) * t }
    /// Which way, in degrees from straight down: 90 is forward, 180 is up and 270 is back.
    static func way(_ degrees: Double) -> MovePoint { let r = degrees * .pi / 180; return MovePoint(sin(r), -cos(r)) }
}

struct Pose {
    /// How an arm or a leg gets where it is.
    struct Limb {
        enum How { case to, near, body, turn, through }
        var how: How, a: Double, b: Double, c = 0.0, d = 0.0
        /// The hand or ankle goes to a place.
        static func to(_ x: Double, _ y: Double) -> Limb { .init(how: .to, a: x, b: y) }
        /// The same, counted from the shoulder or hip.
        static func near(_ x: Double, _ y: Double) -> Limb { .init(how: .near, a: x, b: y) }
        /// Counted from the hip, along the back and forward of it, so it moves with the torso.
        static func body(_ forward: Double, _ up: Double) -> Limb { .init(how: .body, a: forward, b: up) }
        /// Which way the upper and the lower half point.
        static func turn(_ upper: Double, _ lower: Double) -> Limb { .init(how: .turn, a: upper, b: lower) }
        /// The elbow or knee and the end, counted from the shoulder or hip. For limbs that point toward you and look shorter.
        static func through(_ x: Double, _ y: Double, _ endX: Double, _ endY: Double) -> Limb { .init(how: .through, a: x, b: y, c: endX, d: endY) }
        func to(_ o: Limb, _ t: Double) -> Limb { .init(how: how, a: a + (o.a - a) * t, b: b + (o.b - b) * t, c: c + (o.c - c) * t, d: d + (o.d - d) * t) }
        var mirrored: Limb { switch how { case .turn: .turn(-a, -b); case .through: .through(-a, b, -c, d); default: .init(how: how, a: -a, b: b) } }
    }

    var hip: MovePoint
    /// Degrees the back leans forward. −90 is lying on your back, 90 is face down.
    var lean: Double
    var leg, arm: Limb
    /// The far side, or the left one from the front. The same as the near one unless it's given.
    var leg2, arm2: Limb?
    var foot = 90.0
    var foot2: Double?
    /// How much the back rounds.
    var round = 0.0
    var head = 0.0
    /// The back looks shorter when it points at you.
    var back = 1.0

    init(_ x: Double, _ y: Double, lean: Double, leg: Limb, arm: Limb, leg2: Limb? = nil, arm2: Limb? = nil, foot: Double = 90, foot2: Double? = nil, round: Double = 0, head: Double = 0, back: Double = 1) {
        hip = MovePoint(x, y); self.lean = lean; self.leg = leg; self.arm = arm; self.leg2 = leg2; self.arm2 = arm2; self.foot = foot; self.foot2 = foot2; self.round = round; self.head = head; self.back = back
    }

    func to(_ o: Pose, _ t: Double) -> Pose {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        var p = self
        p.hip = hip.to(o.hip, t); p.lean = mix(lean, o.lean); p.leg = leg.to(o.leg, t); p.arm = arm.to(o.arm, t)
        p.leg2 = leg2 == nil && o.leg2 == nil ? nil : (leg2 ?? leg).to(o.leg2 ?? o.leg, t)
        p.arm2 = arm2 == nil && o.arm2 == nil ? nil : (arm2 ?? arm).to(o.arm2 ?? o.arm, t)
        p.foot = mix(foot, o.foot); p.foot2 = foot2 == nil && o.foot2 == nil ? nil : mix(foot2 ?? foot, o.foot2 ?? o.foot)
        p.round = mix(round, o.round); p.head = mix(head, o.head); p.back = mix(back, o.back)
        return p
    }
}

/// Where every joint is.
struct Joints {
    struct Limb { var top, mid, end: MovePoint }
    static let shin = 43.0, thigh = 42.0, torso = 50.0, upper = 28.0, fore = 26.0
    var hip, shoulder, head: MovePoint
    var arm, arm2, leg, leg2: Limb
    var foot, foot2: Double
    var up: MovePoint
    var round: Double
    /// Forward of the torso.
    var front: MovePoint { MovePoint(up.y, -up.x) }

    init(_ p: Pose, facing: Bool) {
        let up = MovePoint.way(180 - p.lean), long = Self.torso * p.back, front = MovePoint(up.y, -up.x), hip = p.hip, shoulder = hip + up * long
        func solve(_ l: Pose.Limb, _ from: MovePoint, _ a: Double, _ b: Double, _ side: Double) -> Limb {
            switch l.how {
            case .turn: let m = from + MovePoint.way(l.a) * a; return Limb(top: from, mid: m, end: m + MovePoint.way(l.b) * b)
            case .through: return Limb(top: from, mid: from + MovePoint(l.a, l.b), end: from + MovePoint(l.c, l.d))
            case .to, .near, .body:
                let goal = l.how == .to ? MovePoint(l.a, l.b) : l.how == .near ? from + MovePoint(l.a, l.b) : hip + front * l.a + up * l.b
                let d = goal - from, far = min(a + b - 0.05, max(abs(a - b) + 0.05, d.length)), u = d.length > 0.01 ? d * (1 / d.length) : MovePoint(0, -1)
                let along = (a * a - b * b + far * far) / (2 * far), out = max(0, a * a - along * along).squareRoot()
                return Limb(top: from, mid: from + u * along + MovePoint(-u.y, u.x) * (out * side), end: from + u * far)
            }
        }
        self.hip = hip; self.shoulder = shoulder; self.up = up; round = p.round
        foot = p.foot
        if facing {
            // From the front, the left side is the right one mirrored unless it says otherwise.
            let across = MovePoint(up.y, -up.x), sr = shoulder + across * 17, sl = shoulder - across * 17, hr = hip + across * 8.5, hl = hip - across * 8.5
            arm = solve(p.arm, sr, Self.upper, Self.fore, 1); arm2 = solve(p.arm2 ?? p.arm.mirrored, sl, Self.upper, Self.fore, -1)
            leg = solve(p.leg, hr, Self.thigh, Self.shin, 1); leg2 = solve(p.leg2 ?? p.leg.mirrored, hl, Self.thigh, Self.shin, -1)
            foot2 = p.foot2 ?? -p.foot
        } else {
            arm = solve(p.arm, shoulder, Self.upper, Self.fore, -1); arm2 = solve(p.arm2 ?? p.arm, shoulder, Self.upper, Self.fore, -1)
            leg = solve(p.leg, hip, Self.thigh, Self.shin, 1); leg2 = solve(p.leg2 ?? p.leg, hip, Self.thigh, Self.shin, 1)
            foot2 = p.foot2 ?? p.foot
        }
        head = shoulder + MovePoint.way(180 - p.lean - p.head) * 21.5
    }
}

/// What a movement looks like, and what stands around it.
struct MoveScene {
    enum View { case side, front, back }
    enum Prop {
        /// Something padded to sit or lie on.
        case pad(MovePoint, MovePoint)
        case post(MovePoint, MovePoint)
        case box(Double, Double, Double)
        case wall(Double)
    }
    /// What the weight hangs on.
    enum Load { case hand, onBack, rack, hips, knee, ankle, shoulders, sole, ball, none }

    var view = View.side
    var start, end: Pose
    var props: [Prop] = []
    var load = Load.hand
    /// Where the cable comes from, when there is one.
    var pulley: MovePoint?
    /// The pose for a small picture, from 0 to 1.
    var still = 1.0
    /// Held in a vertical grip, such as a goblet squat.
    var upright = false
    /// Held still, so it only breathes.
    var holds = false

    init(_ start: Pose, _ end: Pose, _ view: View = .side, load: Load = .hand, props: [Prop] = [], pulley: MovePoint? = nil, still: Double = 1, upright: Bool = false, holds: Bool = false) {
        self.start = start; self.end = end; self.view = view; self.load = load; self.props = props; self.pulley = pulley; self.still = still; self.upright = upright; self.holds = holds
    }
}

extension Move {
    var scene: MoveScene {
        typealias P = Pose
        let S = MovePoint.init
        // Standing, with the arms where they're wanted.
        func stand(_ arm: P.Limb, lean: Double = 2, arm2: P.Limb? = nil) -> P { P(-1, 92, lean: lean, leg: .to(0, 8), arm: arm, arm2: arm2) }
        func front(_ arm: P.Limb, arm2: P.Limb? = nil) -> P { P(0, 92, lean: 0, leg: .to(13, 8), arm: arm, arm2: arm2, foot: 35) }
        /// Sitting with a back rest, feet on the floor.
        func sit(_ arm: P.Limb, lean: Double = -6) -> P { P(-18, 50, lean: lean, leg: .to(24, 8), arm: arm) }
        func seat(_ lean: Double) -> [MoveScene.Prop] { let up = MovePoint.way(180 - lean), out = MovePoint(up.y, -up.x) * -15.5, h = S(-18, 50); return [.pad(S(-28, 36), S(10, 36)), .pad(h + out + up * 6, h + out + up * 54), .post(S(-10, 34), S(-10, 0))] }
        let bench: [MoveScene.Prop] = [.pad(S(-68, 39), S(22, 39)), .post(S(-56, 37), S(-56, 0)), .post(S(10, 37), S(10, 0))]
        func lie(_ arm: P.Limb) -> P { P(10, 52, lean: -88, leg: .to(42, 8), arm: arm) }
        func incline(_ arm: P.Limb) -> P { P(4, 48, lean: -52, leg: .to(42, 8), arm: arm) }
        let slope: [MoveScene.Prop] = [.pad(S(-4, 33), S(22, 37)), .pad(S(-12, 41), S(-58, 78)), .post(S(6, 32), S(6, 0)), .post(S(-44, 64), S(-44, 0))]
        /// On the floor, on your back.
        func floor(_ arm: P.Limb, leg: P.Limb = .to(40, 8), leg2: P.Limb? = nil, arm2: P.Limb? = nil, lean: Double = -90, foot: Double = 90, foot2: Double? = nil, round: Double = 0, head: Double = 0) -> P { P(4, 12, lean: lean, leg: leg, arm: arm, leg2: leg2, arm2: arm2, foot: foot, foot2: foot2, round: round, head: head) }
        let bar = S(8, 200)
        func hang(_ leg: P.Limb, lean: Double = 2, foot: Double = 40, round: Double = 0) -> P { P(5 - 50 * sin(lean * .pi / 180), 97, lean: lean, leg: leg, arm: .to(bar.x, bar.y), foot: foot, round: round) }
        let rig: [MoveScene.Prop] = [.post(S(8, 200), S(-34, 200)), .post(S(-34, 202), S(-34, 0))]
        let bent = P(-24, 84, lean: 66, leg: .to(0, 8), arm: .to(19, 52))

        switch self {
        // Knees
        case .squat: return MoveScene(P(-2, 91, lean: 5, leg: .to(0, 8), arm: .body(3, 47)), P(-28, 50, lean: 36, leg: .to(0, 8), arm: .body(3, 47)), load: .onBack)
        case .frontSquat: return MoveScene(P(-2, 91, lean: 2, leg: .to(0, 8), arm: .body(13, 53)), P(-23, 46, lean: 15, leg: .to(0, 8), arm: .body(13, 53)), load: .rack)
        case .gobletSquat: return MoveScene(P(-2, 91, lean: 2, leg: .to(0, 8), arm: .body(17, 38)), P(-23, 45, lean: 19, leg: .to(0, 8), arm: .body(17, 38)), upright: true)
        case .sissySquat: return MoveScene(P(-1, 92, lean: 0, leg: .to(0, 8), arm: .to(37, 113)), P(11, 73, lean: -34, leg: .to(-2, 17), arm: .to(37, 113), foot: 55), load: .none, props: [.post(S(38, 130), S(38, 0))])
        case .legPress: return MoveScene(P(-34, 40, lean: -48, leg: .to(30, 90), arm: .near(8, -44), foot: 218), P(-34, 40, lean: -48, leg: .to(0, 62), arm: .near(8, -44), foot: 218), load: .sole, props: [.pad(S(-46, 27), S(-18, 27)), .pad(S(-52, 34), S(-84, 66)), .post(S(-34, 25), S(-34, 0))])
        case .hackSquat: return MoveScene(P(-6, 90, lean: -18, leg: .to(20, 15), arm: .body(12, 42), foot: 100), P(7, 52, lean: -18, leg: .to(20, 15), arm: .body(12, 42), foot: 100), load: .shoulders, props: [.post(S(4, 0), S(-52, 172)), .post(S(4, 2), S(46, 9))])
        case .splitSquat: return MoveScene(P(-2, 86, lean: 6, leg: .to(24, 8), arm: .turn(0, 0), leg2: .to(-44, 47), foot2: -60), P(-8, 54, lean: 14, leg: .to(24, 8), arm: .turn(0, 0), leg2: .to(-44, 47), foot2: -60), props: [.pad(S(-66, 38), S(-36, 38)), .post(S(-51, 36), S(-51, 0))])
        case .barLunge: return MoveScene(P(-2, 84, lean: 3, leg: .to(30, 8), arm: .body(3, 47), leg2: .to(-36, 14), foot2: 35), P(-3, 50, lean: 5, leg: .to(30, 8), arm: .body(3, 47), leg2: .to(-40, 15), foot2: 25), load: .onBack)
        case .lunge: return MoveScene(P(-2, 84, lean: 3, leg: .to(30, 8), arm: .turn(0, 0), leg2: .to(-36, 14), foot2: 35), P(-3, 50, lean: 5, leg: .to(30, 8), arm: .turn(0, 0), leg2: .to(-40, 15), foot2: 25))
        case .sideLunge: return MoveScene(P(0, 84, lean: 0, leg: .to(41, 8), arm: .turn(4, 0), leg2: .to(-40, 8), arm2: .turn(-4, 0), foot: 40), P(24, 52, lean: 6, leg: .to(42, 8), arm: .turn(-6, -12), leg2: .to(-40, 8), arm2: .turn(-2, 4), foot: 40), .front)
        case .stepUp: return MoveScene(P(-6, 88, lean: 14, leg: .to(26, 44), arm: .turn(0, 0), leg2: .to(-14, 10), foot2: 70), P(24, 128, lean: 2, leg: .to(26, 44), arm: .turn(0, 0), leg2: .to(8, 58), foot2: 50), props: [.box(8, 48, 36)], still: 0)
        case .pistol: return MoveScene(P(-1, 92, lean: 2, leg: .to(0, 8), arm: .turn(80, 86), leg2: .to(34, 18), foot2: 110), P(-25, 45, lean: 34, leg: .to(0, 8), arm: .turn(80, 86), leg2: .to(56, 30), foot2: 120))
        case .legExtension: return MoveScene(P(-20, 54, lean: -10, leg: .turn(88, 2), arm: .near(8, -46)), P(-20, 54, lean: -10, leg: .turn(88, 84), arm: .near(8, -46), foot: 172), load: .ankle, props: [.pad(S(-30, 40), S(14, 40)), .pad(S(-38, 52), S(-46, 98)), .post(S(-8, 38), S(-8, 0))])
        case .wallSit: return MoveScene(P(-20, 51, lean: 0, leg: .to(22, 8), arm: .turn(4, 10)), P(-20, 50.4, lean: 0, leg: .to(22, 8), arm: .turn(4, 10), back: 1.012), load: .none, props: [.wall(-34)], holds: true)
        case .jump: return MoveScene(P(-24, 60, lean: 38, leg: .to(0, 8), arm: .turn(-38, -34)), P(0, 116, lean: 0, leg: .to(-3, 32), arm: .turn(168, 176), foot: 35), load: .none, still: 0)
        case .sled: return MoveScene(P(-14, 74, lean: 52, leg: .to(-62, 17), arm: .to(76, 92), leg2: .to(2, 8), foot: 45, foot2: 90), P(-14, 74, lean: 52, leg: .to(2, 8), arm: .to(76, 92), leg2: .to(-62, 17), foot: 90, foot2: 45), load: .none, props: [.post(S(77, 104), S(77, 8)), .post(S(60, 6), S(118, 6)), .pad(S(92, 14), S(112, 14)), .pad(S(92, 24), S(112, 24))], still: 0)
        // Hips
        case .deadlift: return MoveScene(P(-33, 53, lean: 57, leg: .to(0, 8), arm: .to(8, 26)), P(-1, 92, lean: 0, leg: .to(0, 8), arm: .to(8, 89)), still: 0)
        case .trapDeadlift: return MoveScene(P(-29, 50, lean: 46, leg: .to(0, 8), arm: .to(5, 31)), P(-1, 92, lean: 0, leg: .to(0, 8), arm: .to(1, 88)), still: 0)
        case .hinge, .dumbbellHinge: return MoveScene(stand(.to(9, 89), lean: 0), P(-27, 85, lean: 75, leg: .to(0, 8), arm: .to(11, 44)))
        case .singleHinge: return MoveScene(P(-1, 92, lean: 2, leg: .to(0, 8), arm: .to(9, 89), leg2: .to(-10, 13), foot2: 60), P(-9, 90, lean: 80, leg: .to(0, 8), arm: .to(34, 45), leg2: .to(-91, 102), foot2: 10))
        case .goodMorning: return MoveScene(P(-2, 91, lean: 5, leg: .to(0, 8), arm: .body(3, 47)), P(-26, 85, lean: 72, leg: .to(0, 8), arm: .body(3, 47)), load: .onBack)
        case .hipThrust: return MoveScene(P(6, 21, lean: -61, leg: .to(48, 8), arm: .near(38, -18), head: 26), P(12, 47, lean: -90, leg: .to(48, 8), arm: .near(40, 12), head: 24), load: .hips, props: [.pad(S(-74, 32), S(-36, 32)), .post(S(-64, 30), S(-64, 0)), .post(S(-44, 30), S(-44, 0))])
        case .gluteBridge: return MoveScene(floor(.near(53.5, -4), leg: .to(42, 8)), P(0, 39, lean: -123, leg: .to(42, 8), arm: .near(53.5, -4), head: 32), load: .none)
        case .kickback: return MoveScene(P(-2, 92, lean: 24, leg: .turn(14, 2), arm: .to(48, 112), leg2: .to(0, 8), foot2: 90), P(-2, 92, lean: 28, leg: .turn(-42, -48), arm: .to(48, 112), leg2: .to(0, 8), foot: 30, foot2: 90), load: .ankle, props: [.post(S(49, 130), S(49, 0))], pulley: S(49, 10))
        case .pullThrough: return MoveScene(P(-26, 83, lean: 74, leg: .to(0, 8), arm: .to(-8, 56)), stand(.to(9, 88), lean: 0), pulley: S(-92, 16), still: 0)
        case .swing: return MoveScene(P(-26, 74, lean: 60, leg: .to(0, 8), arm: .turn(-36, -40)), stand(.turn(78, 82), lean: -2))
        case .lyingCurl: return MoveScene(P(-2, 54, lean: 92, leg: .turn(-90, -88), arm: .near(16, -34), foot: 0, head: -14), P(-2, 54, lean: 92, leg: .turn(-90, -196), arm: .near(16, -34), foot: -106, head: -14), load: .ankle, props: [.pad(S(-34, 40), S(58, 40)), .post(S(-20, 38), S(-20, 0)), .post(S(42, 38), S(42, 0))])
        case .seatedCurl: return MoveScene(P(-20, 54, lean: -14, leg: .turn(88, 82), arm: .near(8, -46), foot: 170), P(-20, 54, lean: -14, leg: .turn(88, -14), arm: .near(8, -46), foot: 76), load: .ankle, props: [.pad(S(-30, 40), S(12, 40)), .pad(S(-38, 50), S(-50, 96)), .post(S(-8, 38), S(-8, 0))])
        case .nordic: return MoveScene(P(0, 49, lean: 0, leg: .turn(0, -90), arm: .turn(12, 78), foot: 0), P(33, 33, lean: 52, leg: .turn(-52, -90), arm: .turn(22, 62), foot: 0), load: .none, props: [.pad(S(-46, 19), S(-38, 19)), .post(S(-52, 19), S(-52, 0)), .post(S(-52, 19), S(-46, 19))])
        case .backExtension: return MoveScene(P(0, 78, lean: 128, leg: .turn(-34, -34), arm: .body(14, 32), foot: 56), P(0, 78, lean: 36, leg: .turn(-34, -34), arm: .body(14, 32), foot: 56), props: [.pad(S(-2, 50), S(18, 64)), .post(S(6, 54), S(6, 0)), .pad(S(-60, 16), S(-50, 24)), .post(S(-54, 16), S(-54, 0))])
        case .abduction, .adduction:
            let shut = P(0, 46, lean: 0, leg: .through(2, -2, 3, -38), arm: .near(8, -45), foot: 30), wide = P(0, 46, lean: 0, leg: .through(27, -2, 33, -38), arm: .near(8, -45), foot: 40)
            return MoveScene(self == .abduction ? shut : wide, self == .abduction ? wide : shut, .front, load: .knee, props: [.pad(S(-20, 34), S(20, 34)), .pad(S(0, 56), S(0, 106)), .post(S(0, 32), S(0, 0))], still: self == .abduction ? 1 : 0)
        case .sidePlank:
            let p = P(-6, 31, lean: 66, leg: .to(-86, 4), arm: .through(1, -28, 14, -30), leg2: .to(-89, 11), arm2: .near(-34, -22), foot: -100, foot2: -100)
            var q = p; q.hip.y = 32; q.back = 1.01
            return MoveScene(p, q, .front, load: .none, holds: true)
        // Calves
        case .calfRaise: return MoveScene(P(0, 95, lean: 1, leg: .to(0.5, 10.4), arm: .turn(2, 4), foot: 105), P(3.5, 108, lean: 1, leg: .to(4, 24), arm: .turn(2, 4), foot: 45), load: .shoulders, props: [.box(6, 34, 11)])
        case .seatedCalf: return MoveScene(P(-22, 53, lean: 4, leg: .to(15, 9), arm: .to(12, 66), foot: 105), P(-22, 53, lean: 4, leg: .to(18, 22), arm: .to(14, 76), foot: 45), load: .knee, props: [.pad(S(-36, 39), S(-8, 39)), .post(S(-22, 37), S(-22, 0)), .box(20, 44, 10)])
        // Chest
        case .benchPress, .dumbbellPress: return MoveScene(lie(.to(-37, 107)), lie(.to(-27, 68)), props: bench)
        case .inclinePress, .inclineDumbbell: return MoveScene(incline(.to(-28, 131)), incline(.to(-18, 96)), props: slope)
        case .floorPress: return MoveScene(floor(.to(-43, 65)), floor(.to(-30, 40)))
        case .machinePress: return MoveScene(sit(.near(15, -14)), sit(.near(53, -7)), props: seat(-6))
        case .pecDeck: return MoveScene(P(0, 50, lean: 0, leg: .through(9, -4, 11, -42), arm: .through(28, -3, 38, 20), foot: 35), P(0, 50, lean: 0, leg: .through(9, -4, 11, -42), arm: .through(7, -7, -12, 4), foot: 35), .front, props: [.pad(S(0, 56), S(0, 118)), .pad(S(-18, 37), S(18, 37)), .post(S(0, 35), S(0, 0))], still: 0)
        case .cableFly: return MoveScene(front(.through(26, -5, 50, -2)), front(.through(8, -22, -14, -38)), .front, pulley: S(92, 172), still: 0)
        case .fly: return MoveScene(P(0, 50, lean: 0, leg: .through(9, -4, 11, -42), arm: .through(27, -4, 51, 3), foot: 35), P(0, 50, lean: 0, leg: .through(9, -4, 11, -42), arm: .through(10, -5, -11, -2), foot: 35), .front, props: [.pad(S(0, 56), S(0, 118)), .pad(S(-12, 37), S(12, 37)), .post(S(0, 35), S(0, 0))], still: 0)
        case .pushUp: return MoveScene(P(-3, 40.3, lean: 70.5, leg: .to(-82, 13), arm: .to(44, 5), foot: 25, head: -8), P(2, 20, lean: 84.5, leg: .to(-82, 13), arm: .to(44, 5), foot: 25, head: -10), load: .none)
        case .dip: return MoveScene(P(-7, 96, lean: 8, leg: .turn(4, -70), arm: .to(6, 92), foot: 10), P(-12, 70, lean: 32, leg: .turn(-2, -76), arm: .to(6, 92), foot: 5), load: .none, props: [.post(S(-22, 89), S(38, 89)), .post(S(-16, 89), S(-16, 0)), .post(S(32, 89), S(32, 0))])
        // Shoulders
        case .frontRaise: return MoveScene(stand(.turn(8, 10)), stand(.turn(88, 92)))
        case .overheadPress: return MoveScene(stand(.near(13, 3), lean: 0), stand(.near(4, 53), lean: 0))
        case .seatedPress, .seatedDumbbell: return MoveScene(sit(.near(13, 5), lean: -5), sit(.near(5, 53), lean: -5), props: seat(-5))
        case .landmine: return MoveScene(P(-2, 88, lean: 8, leg: .to(16, 8), arm: .near(16, -4), leg2: .to(-24, 14), foot2: 45), P(2, 90, lean: 16, leg: .to(16, 8), arm: .near(34, 40), leg2: .to(-24, 14), foot2: 45), pulley: S(104, 5))
        case .handstand: return MoveScene(P(0, 108, lean: 180, leg: .turn(180, 180), arm: .to(0, 5), foot: 200), P(0, 88, lean: 180, leg: .turn(180, 180), arm: .to(-2, 5), foot: 200, head: -14), load: .none, props: [.wall(16)])
        case .lateralRaise: return MoveScene(front(.turn(8, 6)), front(.turn(84, 90)), .front, pulley: S(-70, 10))
        case .rearFly: return MoveScene(P(0, 90, lean: 0, leg: .to(15, 8), arm: .through(-1, -27, -5, -52), foot: 35, head: 180, back: 0.36), P(0, 90, lean: 0, leg: .to(15, 8), arm: .through(27, 1, 52, 4), foot: 35, head: 180, back: 0.36), .front)
        case .reversePecDeck: return MoveScene(P(0, 50, lean: 0, leg: .through(9, -4, 11, -42), arm: .through(8, -7, -9, -3), foot: 35), P(0, 50, lean: 0, leg: .through(9, -4, 11, -42), arm: .through(27, -1, 52, 3), foot: 35), .back, props: [.pad(S(-18, 37), S(18, 37)), .post(S(0, 35), S(0, 0))])
        case .facePull: return MoveScene(stand(.through(28, 1, 54, 3), lean: -2), stand(.through(-12, 3, 12, 14), lean: -6), pulley: S(104, 162))
        case .uprightRow: return MoveScene(front(.through(2, -28, -8, -52)), front(.through(27, 7, 4, -5)), .front)
        case .externalRotation: return MoveScene(front(.through(3, -28, -20, -25), arm2: .turn(-5, -3)), front(.through(3, -28, 28, -25), arm2: .turn(-5, -3)), .front, pulley: S(-70, 114))
        // Back
        case .pullUp: return MoveScene(hang(.turn(6, -34)), P(5, 139, lean: -13, leg: .turn(4, -46), arm: .to(bar.x, bar.y), foot: 30), load: .none, props: rig)
        case .pulldown: return MoveScene(P(-18, 50, lean: -4, leg: .to(20, 8), arm: .near(16, 51)), P(-18, 50, lean: -17, leg: .to(20, 8), arm: .near(19, 1)), props: [.pad(S(-32, 36), S(0, 36)), .post(S(-16, 34), S(-16, 0)), .pad(S(6, 66), S(14, 66))], pulley: S(4, 196), still: 0)
        case .straightArm: return MoveScene(stand(.turn(124, 122), lean: 16), stand(.turn(16, 12), lean: 8), pulley: S(98, 192), still: 0)
        case .pullover: return MoveScene(lie(.turn(178, 184)), lie(.turn(236, 252)), props: bench, upright: true)
        case .bentRow: return MoveScene(bent, P(-24, 84, lean: 62, leg: .to(0, 8), arm: .to(1, 79)))
        case .oneArmRow: return MoveScene(P(-22, 78, lean: 80, leg: .to(-34, 8), arm: .to(30, 34), leg2: .turn(2, -90), arm2: .to(36, 41), foot2: 0), P(-22, 78, lean: 78, leg: .to(-34, 8), arm: .to(1, 68), leg2: .turn(2, -90), arm2: .to(36, 41), foot2: 0), props: [.pad(S(-70, 32), S(48, 32)), .post(S(-56, 30), S(-56, 0)), .post(S(36, 30), S(36, 0))])
        case .chestRow: return MoveScene(P(-16, 58, lean: 52, leg: .to(-66, 13), arm: .turn(4, 2), foot: 40), P(-16, 58, lean: 52, leg: .to(-66, 13), arm: .turn(-66, 8), foot: 40), props: [.pad(S(-8, 44), S(36, 78)), .post(S(16, 60), S(16, 0)), .post(S(-10, 40), S(-10, 0))])
        case .seatedRow: return MoveScene(P(-34, 38, lean: 14, leg: .to(42, 24), arm: .to(28, 74), foot: 160), P(-34, 38, lean: -5, leg: .to(42, 24), arm: .to(-14, 62), foot: 160), props: [.pad(S(-52, 24), S(-12, 24)), .post(S(-32, 22), S(-32, 0)), .post(S(54, 44), S(46, 0))], pulley: S(100, 62))
        case .invertedRow: return MoveScene(P(12, 27, lean: -79, leg: .to(95, 9), arm: .to(-20, 86), foot: 165), P(20, 47, lean: -62, leg: .to(95, 9), arm: .to(-20, 86), foot: 165), load: .none, props: [.post(S(-20, 86), S(-72, 86)), .post(S(-72, 88), S(-72, 0))])
        case .shrug, .dumbbellShrug: return MoveScene(stand(.turn(6, 5), lean: 0), P(-1, 92, lean: 0, leg: .to(0, 8), arm: .turn(6, 5), back: 1.17))
        // Arms
        case .curl, .dumbbellCurl: return MoveScene(stand(.turn(0, 12)), stand(.turn(10, 146)))
        case .inclineCurl: return MoveScene(incline(.turn(-4, 4)), incline(.turn(4, 146)), props: slope)
        case .preacher: return MoveScene(P(-22, 50, lean: 14, leg: .to(18, 8), arm: .turn(52, 60)), P(-22, 50, lean: 14, leg: .to(18, 8), arm: .turn(52, 168)), props: [.pad(S(0, 86), S(24, 66)), .post(S(16, 70), S(16, 0)), .pad(S(-36, 36), S(-8, 36)), .post(S(-22, 34), S(-22, 0))])
        case .cableCurl: return MoveScene(stand(.turn(0, 16)), stand(.turn(10, 146)), pulley: S(82, 8))
        case .wristCurl: return MoveScene(P(-22, 51, lean: 30, leg: .to(20, 8), arm: .to(35, 57)), P(-22, 51, lean: 30, leg: .to(20, 8), arm: .to(33, 66)), props: [.pad(S(-38, 37), S(-6, 37)), .post(S(-22, 35), S(-22, 0))])
        case .pushdown: return MoveScene(stand(.turn(2, 122), lean: 7), stand(.turn(-2, 10), lean: 7), pulley: S(36, 196))
        case .skullCrusher: return MoveScene(lie(.turn(184, 180)), lie(.turn(188, 292)), props: bench)
        case .overheadExtension: return MoveScene(stand(.turn(176, 180), lean: 0), stand(.turn(170, 318), lean: 0), pulley: S(-80, 60), upright: true)
        case .armKickback: return MoveScene(P(-22, 85, lean: 62, leg: .to(0, 8), arm: .turn(-74, 8)), P(-22, 85, lean: 62, leg: .to(0, 8), arm: .turn(-74, -78)))
        case .benchDip: return MoveScene(P(4, 48, lean: -12, leg: .to(80, 9), arm: .to(-16, 45), foot: 150), P(8, 25, lean: -12, leg: .to(80, 9), arm: .to(-16, 45), foot: 150), load: .none, props: [.pad(S(-58, 38), S(-14, 38)), .post(S(-48, 36), S(-48, 0)), .post(S(-24, 36), S(-24, 0))])
        // Core
        case .plank:
            let p = P(-2, 26, lean: 80.6, leg: .to(-86, 13), arm: .through(1, -28, 27, -29), foot: 25, head: -6)
            var q = p; q.hip.y = 26.8; q.back = 1.01
            return MoveScene(p, q, load: .none, holds: true)
        case .hollow:
            let p = P(0, 10.5, lean: -76, leg: .turn(101, 100), arm: .turn(246, 252), foot: 120, round: -3), q = P(0, 10.5, lean: -74.5, leg: .turn(102.5, 101.5), arm: .turn(245, 251), foot: 120, round: -3)
            return MoveScene(p, q, load: .none, holds: true)
        case .hang: return MoveScene(hang(.turn(4, -20)), hang(.turn(3, -21), lean: 1.4), load: .none, props: rig, holds: true)
        case .hangingRaise: return MoveScene(hang(.turn(2, -14)), hang(.turn(98, 88), lean: -12, foot: 170, round: -4), load: .none, props: rig)
        case .legRaise: return MoveScene(floor(.near(53.5, -4), leg: .turn(94, 93), foot: 172), floor(.near(53.5, -4), leg: .turn(172, 174), foot: 245), load: .none)
        case .crunch: return MoveScene(floor(.body(8, 62)), floor(.body(10, 60), lean: -52, round: -7, head: 14), load: .none)
        case .deadBug: return MoveScene(floor(.turn(180, 180), leg: .turn(176, 90), foot: 170), floor(.turn(180, 180), leg: .turn(110, 98), leg2: .turn(176, 90), arm2: .turn(244, 252), foot: 170, foot2: 170), load: .none)
        case .cableCrunch: return MoveScene(P(-14, 44, lean: 22, leg: .turn(20, -88), arm: .body(12, 60), foot: -10), P(-16, 43, lean: 82, leg: .turn(23, -88), arm: .body(12, 62), foot: -10, round: -8, head: 14), pulley: S(38, 196))
        case .abWheel: return MoveScene(P(-4, 48, lean: 75, leg: .turn(6, -90), arm: .to(48, 10), foot: 0, round: -4), P(33, 32, lean: 84, leg: .turn(-52, -90), arm: .to(125, 10), foot: 0), still: 1)
        case .birdDog: return MoveScene(P(-10, 49, lean: 82, leg: .turn(0, -88), arm: .turn(4, -4), leg2: .turn(0, -88), arm2: .turn(4, -4), foot: 0, foot2: 0, head: -8), P(-10, 49, lean: 82, leg: .turn(0, -88), arm: .turn(94, 96), leg2: .turn(-90, -92), arm2: .turn(4, -4), foot: 0, foot2: 0, head: -8), load: .none)
        case .twist: return MoveScene(P(0, 26, lean: -7, leg: .through(12, 14, 8, -14), arm: .through(-14, -22, -41, -34), leg2: .through(-12, 14, -8, -14), arm2: .through(-20, -16, -8, -36), foot: 20), P(0, 26, lean: 7, leg: .through(12, 14, 8, -14), arm: .through(20, -16, 8, -36), leg2: .through(-12, 14, -8, -14), arm2: .through(14, -22, 41, -34), foot: 20), .front, still: 0)
        case .pallof: return MoveScene(stand(.near(14, -15)), stand(.near(52, -13)))
        case .mountainClimber: return MoveScene(P(-3, 41, lean: 70, leg: .to(-82, 13), arm: .to(44, 5), leg2: .to(-12, 14), foot: 25, foot2: 20, head: -8), P(-3, 41, lean: 70, leg: .to(-12, 14), arm: .to(44, 5), leg2: .to(-82, 13), foot: 20, foot2: 25, head: -8), load: .none)
        // Whole body
        case .carry: return MoveScene(P(0, 90, lean: 3, leg: .to(26, 9), arm: .turn(3, 2), leg2: .to(-28, 16), foot: 100, foot2: 45), P(0, 90, lean: 3, leg: .to(-28, 16), arm: .turn(3, 2), leg2: .to(26, 9), foot: 45, foot2: 100))
        case .clean: return MoveScene(P(-33, 53, lean: 57, leg: .to(0, 8), arm: .near(-1, -53.5)), P(-6, 82, lean: 3, leg: .to(0, 8), arm: .near(14, 3)), still: 0.99)
        case .thruster: return MoveScene(P(-23, 46, lean: 15, leg: .to(0, 8), arm: .near(13, 3)), P(-1, 92, lean: 0, leg: .to(0, 8), arm: .near(4, 53)))
        }
    }
}

extension MoveScene {
    /// Exercises that need a picture of their own, because the usual one for their movement would show something else.
    static let own: [Exercise.ID: MoveScene] = {
        typealias P = Pose
        let S = MovePoint.init
        func stand(_ arm: P.Limb, lean: Double = 2, foot: Double = 90) -> P { P(-1, 92, lean: lean, leg: .to(0, 8), arm: arm, foot: foot) }
        func lying(_ arm: P.Limb, lean: Double = -90, leg: P.Limb = .to(40, 8), leg2: P.Limb? = nil, arm2: P.Limb? = nil, foot: Double = 90, foot2: Double? = nil, round: Double = 0, head: Double = 0) -> P { P(4, 12, lean: lean, leg: leg, arm: arm, leg2: leg2, arm2: arm2, foot: foot, foot2: foot2, round: round, head: head) }
        func hang(_ leg: P.Limb, lean: Double = 2, foot: Double = 40, round: Double = 0) -> P { P(5 - 50 * sin(lean * .pi / 180), 97, lean: lean, leg: leg, arm: .to(8, 200), foot: foot, round: round) }
        let rig: [Prop] = [.post(S(8, 200), S(-34, 200)), .post(S(-34, 202), S(-34, 0))]
        let pulled = P(-33, 53, lean: 57, leg: .to(0, 8), arm: .near(-1, -53.5)), back = P.Limb.body(3, 47)
        return [
            "tibialis-raise": MoveScene(P(-10, 91, lean: 0, leg: .to(12, 8), arm: .turn(4, 6)), P(-10, 91, lean: 0, leg: .to(12, 8), arm: .turn(4, 6), foot: 128), load: .none, props: [.wall(-25)]),
            "leg-press-calf": MoveScene(P(-34, 40, lean: -48, leg: .to(29, 89), arm: .near(8, -44), foot: 236), P(-34, 40, lean: -48, leg: .to(32, 93), arm: .near(8, -44), foot: 196), load: .none, props: [.pad(S(-46, 27), S(-18, 27)), .pad(S(-52, 34), S(-84, 66)), .post(S(-34, 25), S(-34, 0)), .post(S(14, 126), S(56, 72))]),
            "burpee": MoveScene(P(-24, 44, lean: 68, leg: .to(0, 10), arm: .turn(24, 6), foot: 80), P(0, 114, lean: 0, leg: .to(-3, 31), arm: .turn(168, 176), foot: 35), load: .none, still: 0),
            "medicine-ball-slam": MoveScene(stand(.turn(170, 178), lean: -4), P(-26, 72, lean: 54, leg: .to(0, 8), arm: .turn(22, 14)), still: 0),
            "battle-ropes": MoveScene(P(-18, 74, lean: 24, leg: .to(0, 8), arm: .turn(28, 62), arm2: .turn(66, 112)), P(-18, 74, lean: 24, leg: .to(0, 8), arm: .turn(66, 112), arm2: .turn(28, 62)), load: .none, pulley: S(116, 2)),
            "turkish-get-up": MoveScene(lying(.turn(180, 180), leg: .to(40, 8), leg2: .to(88, 6), arm2: .to(-52, 4), foot2: 150), lying(.turn(180, 180), lean: -40, leg: .to(40, 8), leg2: .to(88, 6), arm2: .to(-52, 4), foot2: 150)),
            "reverse-hyper": MoveScene(P(8, 88, lean: 92, leg: .turn(4, 0), arm: .near(18, -40), foot: 40, head: -14), P(8, 88, lean: 92, leg: .turn(-88, -90), arm: .near(18, -40), foot: 0, head: -14), load: .none, props: [.pad(S(4, 73), S(64, 73)), .post(S(12, 71), S(12, 0)), .post(S(58, 71), S(58, 0))]),
            "band-walk": MoveScene(P(-6, 84, lean: 0, leg: .to(12, 8), arm: .near(-8, -46), leg2: .to(-24, 8), arm2: .near(8, -46), foot: 35), P(6, 82, lean: 0, leg: .to(38, 8), arm: .near(-8, -46), leg2: .to(-24, 8), arm2: .near(8, -46), foot: 35), .front, load: .none),
            "sled-pull": MoveScene(P(-14, 72, lean: -20, leg: .to(14, 9), arm: .turn(74, 78), leg2: .to(-46, 14), foot: 105, foot2: 60), P(-14, 72, lean: -20, leg: .to(-46, 14), arm: .turn(74, 78), leg2: .to(14, 9), foot: 60, foot2: 105), load: .none, props: [.post(S(66, 6), S(118, 6)), .post(S(68, 6), S(68, 22)), .pad(S(84, 14), S(108, 14)), .pad(S(84, 24), S(108, 24))], pulley: S(68, 20), still: 0),
            "svend-press": MoveScene(stand(.near(15, -15)), stand(.near(53, -9))),
            "pike-push-up": MoveScene(P(0, 87, lean: 140, leg: .to(-39, 13), arm: .to(44, 5), foot: 40), P(10, 80, lean: 143, leg: .to(-39, 13), arm: .to(50, 5), foot: 40, head: -10), load: .none),
            "handstand-push-up": Move.handstand.scene,
            "l-sit": MoveScene(P(-2, 48, lean: -3, leg: .turn(92, 90), arm: .to(4, 45), foot: 130), P(-2, 48.6, lean: -3, leg: .turn(93, 91), arm: .to(4, 45), foot: 130), load: .none, props: [.post(S(-22, 42), S(30, 42)), .post(S(-16, 42), S(-16, 0)), .post(S(24, 42), S(24, 0))], holds: true),
            "bicycle-crunch": MoveScene(lying(.body(10, 60), lean: -60, leg: .turn(158, 84), leg2: .turn(108, 102), foot: 150, foot2: 140, round: -6, head: 12), lying(.body(10, 60), lean: -60, leg: .turn(108, 102), leg2: .turn(158, 84), foot: 140, foot2: 150, round: -6, head: 12), load: .none),
            "ball-leg-curl": MoveScene(P(0, 31, lean: -114, leg: .to(78, 37), arm: .near(53.5, -4), foot: 160, head: 24), P(0, 43, lean: -128, leg: .to(48, 37), arm: .near(53.5, -4), foot: 130, head: 34), load: .ball),
            "copenhagen-plank": MoveScene(P(-6, 38, lean: 61, leg: .to(-86.5, 20), arm: .through(2, -28, 14, -30), leg2: .to(-93, 39), arm2: .near(-34, -22), foot: -100, foot2: -100), P(-6, 38.8, lean: 61, leg: .to(-86.5, 20), arm: .through(2, -28.4, 14, -30.4), leg2: .to(-93, 39), arm2: .near(-34, -22), foot: -100, foot2: -100), .front, load: .none, props: [.pad(S(-108, 31), S(-76, 31)), .post(S(-98, 29), S(-98, 0)), .post(S(-84, 29), S(-84, 0))], holds: true),
            "wood-chop": MoveScene(P(0, 92, lean: -5, leg: .to(20, 8), arm: .through(-25, 7, -46, 20), leg2: .to(-20, 8), arm2: .through(-19, 0, -13, 20), foot: 35), P(0, 86, lean: 8, leg: .to(22, 8), arm: .through(17, -20, 13, -45), leg2: .to(-20, 8), arm2: .through(20, -18, 43, -43), foot: 35), .front, pulley: S(-72, 178)),
            "incline-push-up": MoveScene(P(-2, 66, lean: 54, leg: .to(-66, 13), arm: .to(46, 47), foot: 40, head: -8), P(8, 48, lean: 62, leg: .to(-66, 13), arm: .to(46, 47), foot: 40, head: -8), load: .none, props: [.pad(S(36, 38), S(66, 38)), .post(S(42, 36), S(42, 0)), .post(S(60, 36), S(60, 0))]),
            "decline-push-up": MoveScene(P(-2, 57, lean: 92, leg: .to(-86, 50), arm: .to(48, 5), foot: 20, head: -8), P(0, 40, lean: 106, leg: .to(-84, 50), arm: .to(48, 5), foot: 20, head: -10), load: .none, props: [.pad(S(-104, 36), S(-76, 36)), .post(S(-98, 34), S(-98, 0)), .post(S(-82, 34), S(-82, 0))]),
            "hanging-knee-raise": MoveScene(hang(.turn(2, -14)), hang(.turn(118, 4), lean: -8, foot: 80, round: -4), load: .none, props: rig),
            "captains-chair": MoveScene(P(0, 92, lean: 0, leg: .turn(2, -6), arm: .turn(4, 88), foot: 50), P(0, 92, lean: -3, leg: .turn(112, 4), arm: .turn(4, 88), foot: 80, round: -3), load: .none, props: [.pad(S(-16, 96), S(-16, 144)), .pad(S(-6, 105), S(28, 105)), .post(S(-24, 160), S(-24, 0)), .post(S(-24, 101), S(26, 101))]),
            "box-squat": MoveScene(P(-2, 91, lean: 5, leg: .to(0, 8), arm: back), P(-32, 48, lean: 38, leg: .to(0, 8), arm: back), load: .onBack, props: [.box(-54, -18, 36)]),
            "box-jump": MoveScene(P(-44, 62, lean: 38, leg: .to(-20, 8), arm: .turn(-38, -34)), P(26, 96, lean: 34, leg: .to(48, 48), arm: .turn(66, 80)), load: .none, props: [.box(28, 82, 40)]),
            "sit-up": MoveScene(lying(.body(10, 58)), lying(.body(12, 56), lean: -14, round: -6, head: 10), load: .none),
            "v-up": MoveScene(lying(.turn(268, 270), leg: .turn(94, 93), foot: 150), lying(.turn(112, 114), lean: -44, leg: .turn(138, 140), foot: 200, round: -6), load: .none),
            "bodyweight-squat": MoveScene(stand(.turn(8, 14)), P(-26, 46, lean: 30, leg: .to(0, 8), arm: .turn(84, 90)), load: .none),
            "single-leg-bridge": MoveScene(P(4, 12, lean: -90, leg: .to(42, 8), arm: .near(53.5, -4), leg2: .turn(118, 116), foot2: 200), P(0, 39, lean: -123, leg: .to(42, 8), arm: .near(53.5, -4), leg2: .turn(116, 114), foot2: 200, head: 32), load: .none),
            "single-leg-calf-raise": MoveScene(P(0, 95, lean: 1, leg: .to(0.5, 10.4), arm: .turn(2, 4), leg2: .turn(8, -70), foot: 105, foot2: 10), P(3.5, 108, lean: 1, leg: .to(4, 24), arm: .turn(2, 4), leg2: .turn(8, -70), foot: 45, foot2: 10), load: .none, props: [.box(6, 34, 11)]),
            "clean-and-jerk": MoveScene(pulled, P(-1, 92, lean: 0, leg: .to(0, 8), arm: .near(4, 53))), "snatch": MoveScene(pulled, P(-22, 48, lean: 18, leg: .to(0, 8), arm: .near(-3, 53))),
            "hang-clean": MoveScene(P(-20, 84, lean: 46, leg: .to(0, 8), arm: .near(-6, -53)), P(-6, 82, lean: 3, leg: .to(0, 8), arm: .near(14, 3))),
            "rack-pull": MoveScene(P(-24, 76, lean: 50, leg: .to(0, 8), arm: .to(8, 56)), stand(.to(8, 89), lean: 0), props: [.box(-6, 24, 34)], still: 0),
            "deficit-deadlift": MoveScene(P(-34, 58, lean: 64, leg: .to(0, 18), arm: .to(8, 27)), P(-1, 102, lean: 0, leg: .to(0, 18), arm: .to(8, 99)), props: [.box(-20, 24, 10)], still: 0),
            "decline-bench": MoveScene(P(12, 60, lean: -104, leg: .to(56, 34), arm: .to(-37, 102)), P(12, 60, lean: -104, leg: .to(56, 34), arm: .to(-22, 66)), props: [.pad(S(-68, 30), S(24, 50)), .post(S(-54, 30), S(-54, 0)), .post(S(14, 46), S(14, 0)), .pad(S(44, 32), S(52, 28)), .post(S(48, 28), S(48, 0))]),
            "crunch-machine": MoveScene(P(-18, 50, lean: -6, leg: .to(24, 8), arm: .body(14, 56)), P(-18, 50, lean: 42, leg: .to(24, 8), arm: .body(14, 56), round: -7, head: 10), props: [.pad(S(-28, 36), S(10, 36)), .pad(S(-36, 54), S(-40, 96)), .post(S(-10, 34), S(-10, 0))]),
            "triceps-machine": MoveScene(P(-18, 50, lean: 6, leg: .to(24, 8), arm: .near(8, -18)), P(-18, 50, lean: 6, leg: .to(24, 8), arm: .near(6, -53)), props: [.pad(S(-28, 36), S(10, 36)), .pad(S(-38, 54), S(-38, 100)), .post(S(-10, 34), S(-10, 0))]),
            "inverted-row": Move.invertedRow.scene,
            "low-cable-fly": MoveScene(P(0, 92, lean: 0, leg: .to(13, 8), arm: .through(16, -23, 34, -42), foot: 35), P(0, 92, lean: 0, leg: .to(13, 8), arm: .through(9, -10, -12, 8), foot: 35), .front, pulley: S(92, 10), still: 1),
        ]
    }()
}

/// Draws one moment of a movement.
struct Mover {
    var scene: MoveScene
    var gear: Gear
    var main: Set<Muscle>, helpers: Set<Muscle>
    /// How much of the way through the rep.
    var t: Double

    init?(_ e: Exercise, t: Double? = nil) {
        guard let scene = MoveScene.own[e.id] ?? e.move?.scene else { return nil }
        self.scene = scene
        gear = e.equipment
        main = Set(e.main); helpers = Set(e.helpers)
        self.t = t ?? scene.still
    }

    private static let near = Color(0xAEBBB4, 0x7C8C84), trunk = Color(0xBBC7C1, 0x6C7B73), far = Color(0xD3DCD7, 0x3F4B45)
    private static let iron = Color(0x37433D, 0xD5DFDA), soft = Color(0x8D9B94, 0x4F5C55), rail = Color(0xB9C5BF, 0x414D47), ground = Color(0xD3DCD7, 0x333D38)

    /// Everything both poses touch, so the picture doesn't jump about.
    private func bounds(_ tight: Bool) -> CGRect {
        var xs: [Double] = [], ys: [Double] = [0]
        for p in tight ? [scene.start.to(scene.end, t)] : [scene.start, scene.end] {
            let j = Joints(p, facing: scene.view != .side)
            for s in [j.hip, j.shoulder, j.head + MovePoint(0, 12), j.head + MovePoint(9, 0), j.head - MovePoint(9, 0), j.arm.mid, j.arm.end, j.arm2.end, j.leg.mid, j.leg.end, j.leg2.mid, j.leg2.end, j.hip + j.front * 11, j.hip - j.front * 11] { xs += [s.x - 7, s.x + 7]; ys.append(s.y + 7) }
            if let s = held(j) { let r = reach; xs += [s.x - r, s.x + r]; ys.append(s.y + r) }
        }
        for p in scene.props {
            switch p {
            case .pad(let a, let b): xs += [a.x - 5, b.x - 5, a.x + 5, b.x + 5]; ys += [a.y + 5, b.y + 5]
            case .post(let a, let b): if !tight { xs += [a.x, b.x]; ys += [a.y, b.y] }
            case .box(let a, let b, let h): xs += [a, b]; ys.append(h)
            case .wall(let x): xs.append(x - 4); xs.append(x + 4)
            }
        }
        if !tight, let s = rope { xs += [s.x, s.x + 3]; ys.append(s.y); if scene.view == .front, scene.pulley!.x > 0 { xs.append(-s.x) } }
        return CGRect(x: xs.min()!, y: 0, width: xs.max()! - xs.min()!, height: ys.max()!)
    }

    private var rope: MovePoint? { gear == .cable || gear == .band || ((gear == .sled || gear == .other) && scene.pulley != nil) || (gear == .barbell && isLandmine) ? scene.pulley : nil }
    private var isLandmine: Bool { scene.pulley?.y == 5 }
    /// How far the weight sticks out.
    private var reach: Double { switch gear { case .barbell, .smith: isLandmine ? 6 : 20; case .trapBar: 20; case .ezBar, .plate: 12; case .dumbbell: 12; case .kettlebell: 16; default: 6 } }

    private func held(_ j: Joints) -> MovePoint? {
        switch scene.load {
        case .hand: gear == .none || gear == .pullUpBar || gear == .bars || gear == .bench ? nil : j.arm.end
        case .onBack: j.shoulder - j.front * 8 + j.up * 1
        case .rack: j.shoulder + j.front * 11 + j.up * 3
        case .hips: gear == .none ? nil : j.hip + j.front * 13
        case .knee: gear == .none ? nil : j.leg.mid
        case .ankle: gear == .none ? nil : j.leg.end
        case .shoulders: gear == .dumbbell ? j.arm.end : gear == .none ? nil : j.shoulder
        case .sole: j.leg.end
        case .ball: j.leg.end + MovePoint(4, -20)
        case .none: nil
        }
    }

    /// - Parameter tight: fills a small picture with this one pose, and lets posts and cables run off the edge.
    func draw(in outer: GraphicsContext, size: CGSize, inset: Double = 0, tight: Bool = false) {
        let box = bounds(tight), k = min((size.width - inset * 2) / max(box.width, tight ? 105 : 120), (size.height - inset * 2 - (tight ? 0 : 2)) / max(box.height + 3, tight ? 105 : 150))
        guard k > 0 else { return }
        var c = outer
        // Feet at the bottom, whatever the size.
        let high = (box.height + 3) * k
        c.translateBy(x: size.width / 2, y: (size.height + min(high, size.height - inset * 2)) / 2 - 2 * k)
        c.scaleBy(x: k, y: -k)
        c.translateBy(x: -box.midX, y: 0)
        let j = Joints(scene.start.to(scene.end, t), facing: scene.view != .side), wide = max(box.width, 120) / 2 + (tight ? 60 : 0)
        line(c, MovePoint(box.midX - wide, -1), MovePoint(box.midX + wide, -1), 1.6, Self.ground)
        for p in scene.props { prop(c, p) }
        if gear == .smith, let s = held(j) { line(c, MovePoint(s.x, 0), MovePoint(s.x, max(box.height - 4, 160)), 2.4, Self.rail) }
        if scene.view == .side { side(c, j) } else { face(c, j) }
    }

    // MARK: From the side

    private func side(_ c: GraphicsContext, _ j: Joints) {
        rope(c, j)
        limb(c, j.arm2, [5.6, 4.6, 3.6], Self.far)
        leg(c, j.leg2, j.foot2, Self.far)
        weight(c, j, behind: true)
        neck(c, j)
        let mid = j.hip.to(j.shoulder, 0.42) + j.front * j.round, chest = j.hip.to(j.shoulder, 0.8) + j.front * (1 + j.round * 0.4)
        var trunk = hull(j.hip, 10.5, mid, 9); trunk.addPath(hull(mid, 9, chest, 11.5)); trunk.addPath(hull(chest, 11.5, j.shoulder - j.up * 2, 8.5))
        shaded(c, trunk, Self.trunk) { c in
            blob(c, j.hip, j.shoulder, 0.62, 0.86, 8, 6, .chest); blob(c, j.hip, j.shoulder, 0.1, 0.5, 8.5 + j.round, 5, .abs)
            blob(c, j.hip, j.shoulder, 0.34, 0.68, -8, 5.5, .lats); blob(c, j.hip, j.shoulder, 0.74, 1, -9, 6, .upperBack); blob(c, j.hip, j.shoulder, 0.08, 0.3, -8, 4.5, .lowerBack)
        }
        head(c, j)
        leg(c, j.leg, j.foot, Self.near, muscles: true)
        // The seat of the figure belongs to the back and the leg both, so it goes on top.
        if let a = shade(.glutes) { var g = c; g.clip(to: hull(j.hip, 10.5, j.leg.mid, 6.4)); let back = across(j.leg.top, j.leg.mid) * -8; g.fill(Path(ellipseIn: box(j.hip + back - j.up * 1, 7.5)), with: .color(a)) }
        if let a = shade(.hips) { c.fill(Path(ellipseIn: box(j.hip + j.up * 2, 5)), with: .color(a)) }
        weight(c, j, behind: false)
        limb(c, j.arm, [6.2, 4.9, 3.8], Self.near) { c in
            blob(c, j.arm.top, j.arm.mid, 0.3, 0.85, 3.4, 3.4, .biceps); blob(c, j.arm.top, j.arm.mid, 0.3, 0.9, -3.4, 3.4, .triceps)
            if let a = shade(.shoulders) { c.fill(Path(ellipseIn: box(j.arm.top, 8)), with: .color(a)) }
            blob(c, j.arm.mid, j.arm.end, 0.08, 0.7, 0, 5, .forearms)
        }
        c.fill(Path(ellipseIn: box(j.arm.end, 4)), with: .color(Self.near))
    }

    // MARK: From the front or the back

    private func face(_ c: GraphicsContext, _ j: Joints) {
        let isBack = scene.view == .back, a = j.front
        for (l, f) in [(j.leg2, j.foot2), (j.leg, j.foot)] {
            leg(c, l, f, Self.near, front: true) { c in
                if isBack { blob(c, l.top, l.mid, 0.25, 0.9, 0, 5.5, .hamstrings) } else { blob(c, l.top, l.mid, 0.2, 0.88, 0, 5.8, .quads); blob(c, l.top, l.mid, 0.05, 0.3, 0, 8, .hips) }
                blob(c, l.mid, l.end, 0.08, 0.55, 0, 4.6, .calves)
            }
        }
        if scene.start.back < 0.6 { neck(c, j) }
        let waist = j.hip.to(j.shoulder, 0.42), ribs = j.hip.to(j.shoulder, 0.86)
        var trunk = Path()
        trunk.addPath(hull(j.hip - a * 6, 8.5, j.hip + a * 6, 8.5)); trunk.addPath(quad(j.hip, 14.5, waist, 12)); trunk.addPath(quad(waist, 12, ribs, 17)); trunk.addPath(hull(ribs - a * 11, 7.5, ribs + a * 11, 7.5)); trunk.addPath(hull(j.shoulder - a * 13, 6, j.shoulder + a * 13, 6))
        shaded(c, trunk, Self.trunk) { c in
            for s in [-1.0, 1] {
                if isBack || scene.start.back < 0.6 {
                    spot(c, j.hip.to(j.shoulder, 0.62) + a * (s * 10), 8.5, .lats); spot(c, j.hip.to(j.shoulder, 0.9) + a * (s * 7), 8, .upperBack)
                } else { spot(c, j.hip.to(j.shoulder, 0.76) + a * (s * 7.6), 7.6, .chest) }
            }
            if !isBack, let color = shade(.abs) { c.fill(hull(j.hip.to(j.shoulder, 0.12), 6.5, j.hip.to(j.shoulder, 0.5), 6), with: .color(color)) }
        }
        if scene.start.back >= 0.6 { neck(c, j) }
        head(c, j)
        rope(c, j)
        weight(c, j, behind: true)
        for l in [j.arm2, j.arm] {
            limb(c, l, [6.2, 4.8, 3.7], Self.near) { c in
                blob(c, l.top, l.mid, 0.35, 0.9, 0, 4, isBack ? .triceps : .biceps)
                if let color = shade(.shoulders) { c.fill(Path(ellipseIn: box(l.top, 8.5)), with: .color(color)) }
                blob(c, l.mid, l.end, 0.08, 0.7, 0, 5, .forearms)
            }
            c.fill(Path(ellipseIn: box(l.end, 4)), with: .color(Self.near))
        }
        weight(c, j, behind: false)
    }

    // MARK: Weights and what's around

    private func weight(_ c: GraphicsContext, _ j: Joints, behind: Bool) {
        guard let s = held(j) else { return }
        let isFront = scene.view != .side
        switch scene.load {
        case .sole where !behind:
            let d = MovePoint.way(j.foot), out = across(MovePoint(0, 0), d) * -1
            line(c, s + d * -12 + out * 11, s + d * 26 + out * 11, 6, Self.iron)
            return
        case .ball:
            if behind { c.fill(Path(ellipseIn: box(s, 16)), with: .color(Self.soft)) }
            return
        case .ankle where gear == .machine && !behind:
            let out = across(j.leg.mid, j.leg.end) * (scene.end.leg.b > scene.start.leg.b ? 8.5 : -8.5)
            c.fill(Path(ellipseIn: box(s.to(j.leg.mid, 0.1) + out, 5)), with: .color(Self.soft))
            return
        case .knee where !behind:
            if isFront { for (l, d) in [(j.leg, 1.0), (j.leg2, -1)] { let way = scene.still == 1 ? d : -d; line(c, l.mid + MovePoint(way * 9, -8), l.mid + MovePoint(way * 9, 8), 6, Self.soft) } } else { line(c, s + MovePoint(-14, 8), s + MovePoint(2, 8), 7, Self.soft) }
            return
        case .shoulders where gear != .dumbbell && !behind:
            line(c, s + j.up * 8 - j.front * 8, s + j.up * 8 + j.front * 7, 7, Self.soft)
            return
        case .sole, .knee: return
        case .shoulders where gear != .dumbbell: return
        case .ankle where gear != .cable: return
        case .ankle: if !behind { line(c, s - MovePoint(4, 0), s + MovePoint(4, 0), 4, Self.iron) }; return
        default: break
        }
        let hands = isFront ? (gear == .plate ? [j.arm.end.to(j.arm2.end, 0.5)] : [j.arm.end, j.arm2.end]) : [s]
        // From the front, a bar held in both hands runs across.
        if isFront, gear.isBar { if !behind { let a = j.arm.end, b = j.arm2.end; line(c, b - MovePoint(26, 0), a + MovePoint(26, 0), 2.6, Self.iron); for x in [b.x - 26, a.x + 26] { line(c, MovePoint(x, a.y - 12), MovePoint(x, a.y + 12), 5, Self.iron) } }; return }
        for s in hands {
            switch gear {
            case .barbell where isLandmine: if !behind { c.fill(Path(ellipseIn: box(s, 3)), with: .color(Self.iron)) }
            case .barbell, .smith, .trapBar, .ezBar:
                let r = reach
                // The big plate stays behind, so it never hides what the figure does.
                if behind { c.fill(Path(ellipseIn: box(s, r)), with: .color(Self.iron.opacity(0.9))); c.stroke(Path(ellipseIn: box(s, r * 0.72)), with: .color(Color.card.opacity(0.35)), lineWidth: 1.4) } else { c.fill(Path(ellipseIn: box(s, 3.4)), with: .color(Self.iron)); c.stroke(Path(ellipseIn: box(s, 3.4)), with: .color(Color.card), lineWidth: 1) }
            case .plate: if behind { c.fill(Path(ellipseIn: box(s, 12)), with: .color(Self.iron)); c.fill(Path(ellipseIn: box(s, 3)), with: .color(.card)) }
            case .dumbbell:
                guard !behind else { continue }
                // From the front you look at its end.
                if isFront { c.stroke(Path(ellipseIn: box(s, 7.5)), with: .color(.card), lineWidth: 1.6); c.fill(Path(ellipseIn: box(s, 7.5)), with: .color(Self.iron)); c.fill(Path(ellipseIn: box(s, 2.4)), with: .color(.card)); continue }
                let d = scene.upright ? MovePoint(0, 1) : across(j.arm.mid, j.arm.end)
                line(c, s - d * 8, s + d * 8, 3, Self.iron)
                for e in [-1.0, 1] { let p = s + d * (e * 8.5), o = MovePoint(d.y, d.x) * 5; line(c, p - o, p + o, 6, Self.iron) }
            case .kettlebell:
                guard behind else { continue }
                // It hangs from a straight arm and rests on a bent one.
                let away = j.arm.end - j.arm.mid, d = scene.upright ? MovePoint(0, -1) : away * (1 / max(1, away.length))
                c.stroke(Path(ellipseIn: box(s + d * 2, 4.5)), with: .color(Self.iron), lineWidth: 2.6); c.fill(Path(ellipseIn: box(s + d * 11, 7.5)), with: .color(Self.iron))
            case .machine, .cable, .band: if !behind { let a = across(j.arm.mid, j.arm.end) * 5; line(c, s - a, s + a, 3.4, Self.iron) }
            case .other: if !behind { c.fill(Path(ellipseIn: box(s, 9)), with: .color(Self.iron)); c.fill(Path(ellipseIn: box(s, 2.5)), with: .color(.card)) }
            default: break
            }
        }
    }

    private func rope(_ c: GraphicsContext, _ j: Joints) {
        guard let from = rope else { return }
        let to = scene.load == .ankle ? j.leg.end : j.arm.end
        if isLandmine { line(c, from, to + (to - from) * (6 / (to - from).length), 3, Self.iron); c.fill(Path(ellipseIn: box(from.to(to, 0.9), 11)), with: .color(Self.iron.opacity(0.9))); return }
        if gear == .sled { line(c, from, to, 1.8, Self.iron.opacity(0.8)); return }
        if gear == .other {
            // Two heavy ropes, each with a wave running down it.
            for (n, l) in [j.arm2, j.arm].enumerated() {
                let h = l.end, d = from - h, high = (h.y - 60) * 0.7
                c.stroke(Path { p in
                    p.move(to: CGPoint(x: h.x, y: h.y))
                    p.addCurve(to: CGPoint(x: from.x, y: from.y), control1: CGPoint(x: h.x + d.x * 0.35, y: h.y + high + 6), control2: CGPoint(x: h.x + d.x * 0.6, y: max(-6, 18 - high)))
                }, with: .color(n == 0 ? Self.soft : Self.iron), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
            }
            return
        }
        func one(_ from: MovePoint, _ to: MovePoint) { line(c, from, to, 1.3, Self.iron.opacity(0.75)); c.fill(Path(ellipseIn: box(from, 4.5)), with: .color(Self.soft)) }
        let high = max(from.y + 8, 120)
        line(c, MovePoint(from.x + (from.x > 0 ? 6 : -6), high), MovePoint(from.x + (from.x > 0 ? 6 : -6), 0), 3.2, Self.rail)
        one(from, to)
        if scene.view == .front, scene.start.arm2 == nil {
            let other = MovePoint(-from.x, from.y)
            line(c, MovePoint(other.x + (other.x > 0 ? 6 : -6), high), MovePoint(other.x + (other.x > 0 ? 6 : -6), 0), 3.2, Self.rail)
            one(other, j.arm2.end)
        }
    }

    private func prop(_ c: GraphicsContext, _ p: MoveScene.Prop) {
        switch p {
        case .pad(let a, let b): line(c, a, b, 8.5, Self.soft)
        case .post(let a, let b): line(c, a, b, 3.2, Self.rail)
        case .box(let a, let b, let h): c.fill(Path(roundedRect: CGRect(x: a, y: 0, width: b - a, height: h), cornerRadius: 3), with: .color(Self.rail))
        case .wall(let x): line(c, MovePoint(x, 0), MovePoint(x, 150), 3.2, Self.rail)
        }
    }

    // MARK: Parts of the body

    private func neck(_ c: GraphicsContext, _ j: Joints) { c.fill(hull(j.shoulder, 5.4, j.head, 5), with: .color(Self.trunk)) }
    private func head(_ c: GraphicsContext, _ j: Joints) {
        let up = (j.head - j.shoulder) * (1 / 21.5), f = scene.view == .side ? MovePoint(up.y, -up.x) : MovePoint(0, 0)
        // A skull and a jaw a little ahead of it, which is enough to see which way it looks.
        var p = hull(j.head + up * 1.5, 9.6, j.head - up * 3 + f * 2.4, 7)
        if scene.view != .side { p = hull(j.head + up * 1.5, 9.2, j.head - up * 3.5, 6.8) }
        c.stroke(p, with: .color(.card), lineWidth: 1.6)
        c.fill(p, with: .color(Self.near))
    }

    private func leg(_ c: GraphicsContext, _ l: Joints.Limb, _ foot: Double, _ color: Color, muscles: Bool = false, front: Bool = false, _ inside: ((GraphicsContext) -> Void)? = nil) {
        let d = MovePoint.way(foot), sole = across(MovePoint(0, 0), d) * -1, heel = front ? l.end : l.end + sole * 3.2 - d * 4, toe = front ? l.end + d * 6.5 : l.end + sole * 4.6 + d * 14
        let shoe = hull(heel, 4.4, toe, front ? 3.8 : 3)
        c.stroke(shoe, with: .color(.card), lineWidth: 1.4)
        c.fill(shoe, with: .color(color))
        limb(c, l, [9.4, 6.2, 4], color) { c in
            if muscles {
                blob(c, l.top, l.mid, 0.2, 0.9, 5, 4.6, .quads); blob(c, l.top, l.mid, 0.25, 0.92, -4.6, 4.2, .hamstrings)
                blob(c, l.mid, l.end, 0.06, 0.52, -3.4, 3.6, .calves)
            }
            inside?(c)
        }
    }

    private func limb(_ c: GraphicsContext, _ l: Joints.Limb, _ r: [Double], _ color: Color, _ inside: ((GraphicsContext) -> Void)? = nil) {
        var p = hull(l.top, r[0], l.mid, r[1]); p.addPath(hull(l.mid, r[1], l.end, r[2]))
        shaded(c, p, color, inside)
    }

    /// Filled, with a thin gap around it and the muscles that work lit up inside.
    private func shaded(_ c: GraphicsContext, _ p: Path, _ color: Color, _ inside: ((GraphicsContext) -> Void)? = nil) {
        c.stroke(p, with: .color(.card), lineWidth: 1.8)
        c.fill(p, with: .color(color))
        if let inside { var i = c; i.clip(to: p); inside(i) }
    }

    private func shade(_ m: Muscle) -> Color? { main.contains(m) ? .lifting : helpers.contains(m) ? .lifting.opacity(0.42) : nil }
    /// A muscle along a bone, from one share of it to another, off to one side.
    private func blob(_ c: GraphicsContext, _ a: MovePoint, _ b: MovePoint, _ from: Double, _ to: Double, _ off: Double, _ r: Double, _ m: Muscle) {
        guard let color = shade(m), (b - a).length > 1 else { return }
        // On the back, forward is to the right of the way up. On a hanging limb it's to the left of the way down.
        let isTrunk = [.chest, .abs, .lats, .upperBack, .lowerBack].contains(m), o = across(a, b) * (isTrunk ? -off : off)
        c.fill(hull(a.to(b, from) + o, r, a.to(b, to) + o, r), with: .color(color))
    }
    private func spot(_ c: GraphicsContext, _ s: MovePoint, _ r: Double, _ m: Muscle) { if let color = shade(m) { c.fill(Path(ellipseIn: box(s, r)), with: .color(color)) } }

    // MARK: Shapes

    /// To the left of the way from one to the other, one long.
    private func across(_ a: MovePoint, _ b: MovePoint) -> MovePoint { let d = b - a, n = max(0.001, d.length); return MovePoint(-d.y / n, d.x / n) }
    private func box(_ s: MovePoint, _ r: Double) -> CGRect { CGRect(x: s.x - r, y: s.y - r, width: r * 2, height: r * 2) }
    private func line(_ c: GraphicsContext, _ a: MovePoint, _ b: MovePoint, _ wide: Double, _ color: Color) {
        c.stroke(Path { $0.move(to: CGPoint(x: a.x, y: a.y)); $0.addLine(to: CGPoint(x: b.x, y: b.y)) }, with: .color(color), style: StrokeStyle(lineWidth: wide, lineCap: .round))
    }
    private func quad(_ a: MovePoint, _ ra: Double, _ b: MovePoint, _ rb: Double) -> Path {
        let n = across(a, b), p = [a - n * ra, b - n * rb, b + n * rb, a + n * ra].map { CGPoint(x: $0.x, y: $0.y) }
        return Path { $0.addLines(p); $0.closeSubpath() }
    }
    /// Two circles and everything between them, as one outline.
    private func hull(_ a: MovePoint, _ ra: Double, _ b: MovePoint, _ rb: Double) -> Path {
        let d = b - a, n = d.length
        guard n > abs(ra - rb) + 0.01 else { return Path(ellipseIn: ra > rb ? box(a, ra) : box(b, rb)) }
        let way = atan2(d.y, d.x), lean = acos((ra - rb) / n)
        return Path { p in
            p.addArc(center: CGPoint(x: a.x, y: a.y), radius: ra, startAngle: .radians(way + lean), endAngle: .radians(way - lean + 2 * .pi), clockwise: false)
            p.addArc(center: CGPoint(x: b.x, y: b.y), radius: rb, startAngle: .radians(way - lean), endAngle: .radians(way + lean), clockwise: false)
            p.closeSubpath()
        }
    }
}

/// A small still picture of an exercise.
struct MoveIcon: View {
    var exercise: Exercise
    var size: CGFloat = 52
    var fill = Color.well

    var body: some View {
        Group {
            if let m = Mover(exercise) { Canvas { c, s in m.draw(in: c, size: s, inset: size * 0.11, tight: true) } } else { Image(systemName: "dumbbell.fill").font(.system(size: size * 0.34)).foregroundStyle(.secondary) }
        }
        .frame(width: size, height: size).background(fill).clipShape(.rect(cornerRadius: size * 0.25)).accessibilityHidden(true)
    }
}

/// The exercise, done over and over.
struct MovePlayer: View {
    var exercise: Exercise
    var inset = 10.0
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var begun = Date.now

    var body: some View {
        if let m = Mover(exercise) {
            TimelineView(.animation(minimumInterval: Self.often, paused: still)) { t in
                Canvas { c, size in var m = m; if !still { m.t = Self.place(t.date.timeIntervalSince(begun), m.scene.holds) }; m.draw(in: c, size: size, inset: inset) }
            }
            .accessibilityElement().accessibilityLabel("How \(exercise.name.lowercased()) looks")
        }
    }

    #if os(watchOS)
    private static let often = 1 / 30.0
    #else
    private static let often = 1 / 60.0
    #endif

    /// A second and a bit each way, with a short stop at both ends, the way a good rep goes.
    static func place(_ s: TimeInterval, _ holds: Bool) -> Double {
        if holds { return (1 - cos(s * 2 * .pi / 3.6)) / 2 }
        let go = 1.15, stop = 0.28, t = s.truncatingRemainder(dividingBy: 2 * (go + stop))
        func ease(_ x: Double) -> Double { x * x * x * (x * (6 * x - 15) + 10) }
        return t < stop ? 0 : t < stop + go ? ease((t - stop) / go) : t < 2 * stop + go ? 1 : 1 - ease((t - 2 * stop - go) / go)
    }
}

#if DEBUG
extension MoveScene {
    /// What's wrong with a drawing: a limb that changes how it's described halfway, a hand that can't reach, or something under the floor.
    var faults: [String] {
        let s = self, facing = s.view != .side
        var out: [String] = []
        for (n, a, b) in [("leg", s.start.leg, s.end.leg), ("arm", s.start.arm, s.end.arm), ("leg2", s.start.leg2 ?? s.start.leg, s.end.leg2 ?? s.end.leg), ("arm2", s.start.arm2 ?? s.start.arm, s.end.arm2 ?? s.end.arm)] where a.how != b.how { out.append("\(n) mixes \(a.how) and \(b.how)") }
        for (n, p) in [("start", s.start), ("end", s.end)] {
            let j = Joints(p, facing: facing)
            for (m, l, from, long) in [("leg", p.leg, j.leg, 85.0), ("arm", p.arm, j.arm, 54), ("leg2", p.leg2 ?? p.leg, j.leg2, 85), ("arm2", p.arm2 ?? p.arm, j.arm2, 54)] {
                let far = switch l.how { case .to: facing && ((m == "leg2" && p.leg2 == nil) || (m == "arm2" && p.arm2 == nil)) ? 0 : (MovePoint(l.a, l.b) - from.top).length; case .near: MovePoint(l.a, l.b).length; default: 0.0 }
                if far > long + 1.5 { out.append("\(n) \(m) reaches \(Int(far)) of \(Int(long))") }
                if min(from.mid.y, from.end.y) < 0 { out.append("\(n) \(m) under the floor") }
            }
        }
        return out
    }
}
#endif
