import Foundation
import Testing
@testable import ChalkCore

@Suite struct LoadTests {
    let body = Body(resting: 60, highest: 190)
    func beats(_ rate: Double, _ seconds: Int, every: Int = 5) -> [Beat] { stride(from: 0, through: seconds, by: every).map { Beat(time: Double($0), rate: rate) } }

    @Test(arguments: Body.Curve.allCases) func anHourAtThresholdIsOneHundred(_ curve: Body.Curve) throws {
        var b = body; b.curve = curve
        let load = try #require(Load.fromHeart(beats(60 + 130 * 0.85, 3600), lasting: 3600, body: b))
        #expect(abs(load - 100) < 0.01)
    }

    @Test func banistersOwnNumbers() {
        // 0.7 x 0.64 x e^(1.92 x 0.7) = 1.7178 a minute.
        #expect(abs(Load.impulse(0.7, .men) - 1.7178) < 0.001)
    }

    @Test func easyIsLessThanHard() throws {
        let easy = try #require(Load.fromHeart(beats(130, 3600), lasting: 3600, body: body)), hard = try #require(Load.fromHeart(beats(170, 1800), lasting: 1800, body: body))
        #expect(easy < 60 && hard > 40)
    }

    @Test func aStrapThatDroppedOutIsFilledInOrRefused() throws {
        let whole = try #require(Load.fromHeart(beats(150, 3600), lasting: 3600, body: body))
        let most = try #require(Load.fromHeart(beats(150, 2400), lasting: 3600, body: body))
        #expect(abs(whole - most) < 0.5)
        #expect(Load.fromHeart(beats(150, 900), lasting: 3600, body: body) == nil)
        #expect(Load.fromHeart([], lasting: 3600, body: body) == nil)
    }

    @Test func feelIsOnTheSameScale() {
        #expect(abs(Load.fromFeel(8, lasting: 3600) - 100) < 0.01)
        #expect(abs(Load.fromFeel(6, lasting: 2700) - 56.25) < 0.01)
    }

    @Test func zonesAddUp() {
        let z = Zone.times(beats(100, 600) + beats(175, 300).map { Beat(time: $0.time + 605, rate: $0.rate) }, highest: 190)
        #expect(z[.light] == 605 && z[.allOut] == 300)
    }
}

@Suite struct TrendTests {
    @Test func steadyTrainingSettlesOnItsOwnLoad() throws {
        let last = try #require(Trend.standings(Array(repeating: 50, count: 400)).last)
        #expect(abs(last.fitness - 50) < 0.1 && abs(last.fatigue - 50) < 0.1 && abs(last.form) < 0.1)
    }

    @Test func oneSlowTimeSpanGetsMostOfTheWay() {
        let s = Trend.standings(Array(repeating: 100, count: 42))
        #expect(abs(s[41].fitness - 63.2) < 0.1)
    }

    @Test func restMakesYouFresh() throws {
        let s = Trend.standings(Array(repeating: 60, count: 60) + Array(repeating: 0, count: 10))
        #expect(s[59].form < 0 && s[69].form > 15 && s[69].fitness < s[59].fitness)
    }

    @Test func mendingABadDayMendsEverythingAfter() {
        var loads = Array(repeating: 40.0, count: 90)
        let clean = Trend.standings(loads)
        loads[30] = 900
        #expect(Trend.standings(loads)[89].fitness > clean[89].fitness + 3)
        loads[30] = 40
        #expect(Trend.standings(loads) == clean)
    }
}

@Suite struct HillTests {
    static func hill(_ slope: Double, meters: Double = 3000) -> Track {
        Track(Made.run([(3, Int(meters / 3))]).map { var f = $0; f.altitude = 100 + f.time * 3 * slope; return f })
    }

    @Test func minettisNumbers() {
        #expect(Hill.cost(0) == 3.6)
        #expect(abs(Hill.cost(0.1) - 5.9683) < 0.001)
        #expect(abs(Hill.cost(-0.1) - 2.1517) < 0.001)
        #expect(Hill.cost(0.9) == Hill.cost(0.45))
    }

    @Test func flatStaysFlat() { #expect(abs(Self.hill(0).flatDistance() - 3000) < 1) }

    @Test func upIsWorthMoreAndDownLess() {
        #expect(abs(Self.hill(0.05).flatDistance() / 3000 - Hill.worth(0.05)) < 0.01)
        #expect(Self.hill(-0.05).flatDistance() < 2800)
        #expect(Hill.worth(-0.1) == 0.88)
    }

    @Test func aShakySensorOnTheFlatAddsUnderOnePercent() {
        var dice = SplitMix(state: 11)
        let t = Track(Made.run([(3, 3333)]).map { var f = $0; f.altitude = 100 + dice.bell(); return f })
        #expect(abs(t.flatDistance() / t.distance - 1) < 0.006)
    }

    @Test func climbing() {
        let c = Self.hill(0.05).climb()
        #expect(abs(c.up - 150) < 4 && c.down == 0)
    }

    @Test func aShakySensorClimbsNothing() {
        var dice = SplitMix(state: 3)
        let t = Track(Made.run([(3, 1200)]).map { var f = $0; f.altitude = 100 + dice.bell() * 0.8; return f }).climb()
        #expect(t.up < 3 && t.down < 3)
    }

    @Test func noHeightsNoTrouble() {
        let t = Track(Made.run([(3, 500)]))
        #expect(t.climb().up == 0 && abs(t.flatDistance() - t.distance) < 0.01)
    }
}

@Suite struct RaceTests {
    @Test func danielsTables() {
        // A 20:00 5K is 49.8 in the published tables, and a 3:10:49 marathon is 50.
        #expect(abs(Race.score(1200, over: 5000) - 49.8) < 0.1)
        #expect(abs(Race.score(11449, over: 42195) - 50) < 0.15)
    }

    @Test func thereAndBack() {
        for d in [1609.344, 5000, 10000, 21097.5, 42195] { #expect(abs(Race.score(Race.time(47, over: d), over: d) - 47) < 0.001) }
    }

    @Test func riegel() { #expect(abs(Race.riegel(1200, over: 5000, to: 10000) - 2501.9) < 0.2) }

    @Test func predictionsAgreeWithEachOther() throws {
        // The demo we watched showed a 16:42 5K beside a 3:32 marathon, which can't both be true.
        let p = [Race.Proof(distance: 5000, time: 1002, daysAgo: 3)]
        let marathon = try #require(Race.guess(42195, from: p))
        #expect(marathon.likely < 3 * 3600)
        #expect(marathon.quick < marathon.likely && marathon.likely < marathon.slow)
    }

    @Test func fartherAheadIsLessSure() throws {
        let p = [Race.Proof(distance: 5000, time: 1500, daysAgo: 3)]
        let ten = try #require(Race.guess(10000, from: p)), full = try #require(Race.guess(42195, from: p))
        #expect((full.slow - full.quick) / full.likely > (ten.slow - ten.quick) / ten.likely)
    }

    @Test func impossibleTimesAreIgnored() throws {
        let real = Race.Proof(distance: 5000, time: 1500, daysAgo: 10), glitch = Race.Proof(distance: 5000, time: 600, daysAgo: 1)
        #expect(try #require(Race.guess(10000, from: [real, glitch])).from == real)
        #expect(Race.guess(10000, from: [glitch]) == nil)
        #expect(Race.guess(10000, from: []) == nil)
    }
}

@Suite struct GymTests {
    let squat = Exercise(id: "squat", name: "Squat", main: [.quads], helpers: [.glutes, .hamstrings])
    let curl = Exercise(id: "curl", name: "Curl", kind: .eachHand, main: [.biceps], helpers: [.forearms])
    func set(_ kg: Double, _ reps: Int, _ kind: Lift.Kind = .working) -> Lift { Lift(kind: kind, kilograms: kg, reps: reps, done: .now) }

    @Test func oneRepMax() throws {
        #expect(abs(try #require(set(225, 5).best) - 253.1) < 0.1)
        #expect(set(100, 1).best == 100)
        #expect(set(60, 11).best == nil && set(60, 37).best == nil && set(60, 5, .warmUp).best == nil)
    }

    @Test func warmUpsAndUnfinishedSetsDontCount() {
        let b = Block(exercise: squat, lifts: [set(60, 5, .warmUp), set(100, 5), set(100, 5), Lift(kilograms: 100, reps: 5)])
        #expect(b.volume == 1000 && b.working.count == 2)
    }

    @Test func bothHandsCount() { #expect(Block(exercise: curl, lifts: [set(12, 10)]).volume == 240) }

    @Test func helpersGetHalf() {
        let s = GymSession(name: "Legs", start: .now, blocks: [Block(exercise: squat, lifts: [set(100, 5), set(100, 5), set(100, 5)])])
        let m = Gym.sets([s])
        #expect(m[.quads] == 3 && m[.glutes] == 1.5 && m[.chest] == nil)
    }

    @Test func whatToTryNext() throws {
        let up = try #require(Gym.next(after: [set(80, 10), set(80, 10)])), more = try #require(Gym.next(after: [set(80, 9), set(80, 7)]))
        #expect(up == (82.5, 6))
        #expect(more == (80, 8))
        #expect(try #require(Gym.next(after: [set(80, 3)])) == (77.5, 6))
        #expect(Gym.next(after: []) == nil)
    }

    @Test func lastTimeIsTheNewestWithRealSets() {
        let old = GymSession(name: "A", start: Date(timeIntervalSince1970: 0), blocks: [Block(exercise: squat, lifts: [set(90, 5)])])
        let empty = GymSession(name: "B", start: Date(timeIntervalSince1970: 9e5), blocks: [Block(exercise: squat, lifts: [Lift(kilograms: 95, reps: 5)])])
        #expect(Gym.lastTime("squat", in: [old, empty])?.first?.kilograms == 90)
        #expect(Gym.lastTime("curl", in: [old]) == nil)
    }

    @Test func platesOnTheBar() {
        #expect(Gym.plates(for: 100).each == [25, 15])
        #expect(Gym.plates(for: 62.5).each == [20, 1.25])
        #expect(abs(Gym.plates(for: 61).short - 1) < 0.001)
        #expect(Gym.plates(for: 15).each.isEmpty)
    }

    @Test func liftingCountsTowardFitness() {
        let s = GymSession(name: "Push", start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 3600), effort: 6)
        #expect(s.load == 75)
    }
}
