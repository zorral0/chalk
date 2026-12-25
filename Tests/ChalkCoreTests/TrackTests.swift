import Foundation
import Testing
@testable import ChalkCore

/// Runs made up reading by reading, so the right answer is known.
enum Made {
    static let perDegree = 6_371_008.8 * Double.pi / 180

    /// Straight north from the equator, one reading a second. Each leg is a speed in m/s and how many seconds it lasts.
    static func run(_ legs: [(speed: Double, seconds: Int)], wobble: Double = 0) -> [Fix] {
        var out = [Fix(time: 0, latitude: 0, longitude: 0)], north = 0.0, t = 0.0, dice = SplitMix(state: 7)
        for leg in legs {
            for _ in 0..<leg.seconds {
                north += leg.speed
                t += 1
                out.append(Fix(time: t, latitude: (north + dice.bell() * wobble) / perDegree, longitude: dice.bell() * wobble / perDegree))
            }
        }
        return out
    }
}

/// The same dice every time.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func bell() -> Double {
        let a = Double.random(in: 1e-9..<1, using: &self), b = Double.random(in: 0..<1, using: &self)
        return (-2 * log(a)).squareRoot() * cos(2 * .pi * b)
    }
}

@Suite struct TrackTests {
    @Test func steadyRun() {
        let t = Track(Made.run([(3, 1000)]))
        #expect(abs(t.distance - 3000) < 1)
        #expect(abs(t.moving - 1000) < 1)
        #expect(t.elapsed == 1000)
    }

    @Test func standingAtALightIsNotMoving() {
        let t = Track(Made.run([(3, 300), (0, 60), (3, 300)]))
        #expect(abs(t.distance - 1800) < 6)
        #expect(abs(t.moving - 600) < 8)
        #expect(t.elapsed == 660)
    }

    @Test func standingWithAShakySignalAddsLittle() {
        let still = Track(Made.run([(0, 600)], wobble: 0.3))
        #expect(still.distance < 25)
    }

    @Test func wobbleAddsLittleDistance() {
        let t = Track(Made.run([(3, 1800)], wobble: 0.8))
        #expect(abs(t.distance - 5400) / 5400 < 0.03)
    }

    @Test func aJumpIsThrownOut() {
        var fixes = Made.run([(3, 600)])
        fixes[300].longitude = 0.02
        #expect(abs(Track(fixes).distance - 1800) < 2)
    }

    @Test func poorReadingsAreIgnored() {
        var fixes = Made.run([(3, 600)])
        for i in 200..<210 { fixes[i].longitude = 0.0005; fixes[i].accuracy = 80 }
        #expect(abs(Track(fixes).distance - 1800) < 2)
    }

    @Test func aPauseCountsForNothing() {
        // Walked 200 m to a fountain and back on during the pause.
        let all = Made.run([(3, 300), (2, 100), (3, 300)])
        let t = Track(all, pauses: [Span(300, 400)])
        #expect(abs(t.distance - 1800) < 8)
        #expect(abs(t.moving - 600) < 4)
    }

    @Test func aTunnelIsAStraightLine() {
        let fixes = Made.run([(3, 600)]).filter { !(200...260).contains($0.time) }
        let t = Track(fixes)
        #expect(abs(t.distance - 1800) < 2)
        #expect(abs(t.moving - 600) < 2)
    }

    @Test func nothingFromNothing() {
        #expect(Track([]).distance == 0)
        #expect(Track([]).splits().isEmpty)
        #expect(Track([Fix(time: 0, latitude: 1, longitude: 1)]).best(400) == nil)
    }
}

@Suite struct SplitTests {
    @Test func evenSplits() {
        let s = Track(Made.run([(4, 625)])).splits()
        #expect(s.count == 3)
        #expect(abs(s[0].moving - 250) < 1 && abs(s[1].moving - 250) < 1)
        #expect(abs(s[2].distance - 500) < 2)
    }

    @Test func aFewMetersLeftOverJoinTheLastSplit() {
        let s = Track(Made.run([(4, 501)])).splits()
        #expect(s.count == 2)
        #expect(abs(s[1].distance - 1004) < 2)
    }

    @Test func splitsAddUp() {
        let t = Track(Made.run([(3, 700), (0, 40), (3.6, 900)])), s = t.splits(every: 1609.344)
        #expect(abs(s.map(\.distance).reduce(0, +) - t.distance) < 0.01)
        #expect(abs(s.map(\.moving).reduce(0, +) - t.moving) < 0.01)
    }
}

@Suite struct EffortTests {
    @Test func findsTheFastPart() throws {
        // 1000 m at 5 m/s hidden in an easy run.
        let t = Track(Made.run([(3, 400), (5, 200), (3, 400)]))
        let k = try #require(t.best(1000))
        #expect(abs(k.time - 200) < 1.5)
        #expect(abs(k.from - 1200) < 8)
        let q = try #require(t.best(400))
        #expect(abs(q.time - 80) < 0.5)
    }

    @Test func landsBetweenReadings() throws {
        let e = try #require(Track(Made.run([(3, 1000)])).best(400))
        #expect(abs(e.time - 400.0 / 3) < 0.2)
    }

    @Test func aStopInTheMiddleCounts() throws {
        let t = Track(Made.run([(4, 200), (0, 30), (4, 200)]))
        let e = try #require(t.best(1500))
        #expect(abs(e.time - (375 + 30)) < 4)
    }

    @Test func aStopBeforehandDoesNot() throws {
        // Slow, a rest, then a fast 400 m from standing.
        let t = Track(Made.run([(2.5, 200), (0, 90), (5, 80)]))
        let e = try #require(t.best(395))
        #expect(e.time < 82)
    }

    @Test func tooShortForARecord() {
        let b = Track(Made.run([(3, 400)])).bests()
        #expect(b[.k1] != nil && b[.mile] == nil && b[.k5] == nil)
    }
}
