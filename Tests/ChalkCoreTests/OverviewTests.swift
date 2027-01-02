import Foundation
import Testing
@testable import ChalkCore

@Suite struct OverviewTests {
    static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; c.firstWeekday = 2; return c }()
    /// A Monday.
    static let monday = Date(timeIntervalSince1970: 1_798_416_000 - 7 * 86400 * 10)
    static func at(_ day: Double, _ hour: Double = 8) -> Date { monday.addingTimeInterval(day * 86400 + hour * 3600) }

    static func run(_ day: Double, meters: Double = 5000, seconds: Double = 1500, rate: Int? = nil, effort: Double? = nil) -> (Run, Digest) {
        var d = Digest(); d.distance = meters; d.flat = meters; d.moving = seconds; d.elapsed = seconds
        if let rate { d.rates = [rate: seconds] }
        if meters >= 5000 { d.bests = [.init(mark: .k5, time: seconds * 5000 / meters, from: 0)] }
        return (Run(name: "", start: at(day), source: .file, effort: effort), d)
    }
    static func gym(_ day: Double, effort: Double? = 7) -> GymSession {
        GymSession(name: "Gym", start: at(day, 18), end: at(day, 19), blocks: [Block(exercise: Exercise.known[0], lifts: (0..<3).map { Lift(kilograms: 80 + Double($0) * 5, reps: 5, done: at(day, 18)) })], effort: effort)
    }
    static func over(_ r: [(Run, Digest)], _ g: [GymSession] = [], now: Double) -> Overview {
        Overview(runs: r.map(\.0), digests: Dictionary(uniqueKeysWithValues: r.map { ($0.0.id, $0.1) }), sessions: g, body: Body(), calendar: calendar, now: at(now, 20))
    }

    @Test func weeksAddUp() {
        let o = Self.over([Self.run(0), Self.run(2), Self.run(9)], [Self.gym(1), Self.gym(20)], now: 22)
        #expect(o.weeks.count == 4 && o.weeks.map(\.runs) == [2, 1, 0, 0] && o.weeks.map(\.lifts) == [1, 0, 1, 0])
        #expect(o.weeks[0].distance == 10000 && o.weeks[0].sets == 3 && o.weeks[0].days[1] > 0 && o.weeks[0].days[3] == 0)
        #expect(o.standings.count == 23)
        let weekLoad = o.weeks.map(\.load).reduce(0.0, +)
        let scoreLoad = o.scores.values.map(\.load).reduce(0.0, +)
        let standingLoad = o.standings.map(\.load).reduce(0.0, +)
        #expect(abs(weekLoad - standingLoad) < 1e-6)
        #expect(abs(scoreLoad - standingLoad) < 1e-6)
    }

    @Test func liftingIsPartOfFitness() throws {
        let o = Self.over([Self.run(0)], [Self.gym(1), Self.gym(3)], now: 5)
        let all = try #require(o.standings.last).fitness, lifting = try #require(o.liftFitness.last)
        #expect(lifting > 0 && lifting < all)
    }

    @Test func deletingABadRunMendsRecordsAndGuesses() throws {
        let good = Self.run(0, seconds: 1500), bad = Self.run(3, seconds: 820)
        let with = Self.over([good, bad], now: 4), without = Self.over([good], now: 4)
        #expect(with.records[.k5]?.first?.run == bad.0.id && without.records[.k5]?.first?.run == good.0.id)
        #expect(try #require(with.score) > (try #require(without.score)) + 5)
        var marked = bad; marked.0.countsForRecords = false
        let o = Self.over([good, marked], now: 4)
        #expect(o.score == without.score && o.records[.k5]?.count == 1 && o.weeks[0].runs == 2)
    }

    @Test func peopleWhoRateLowAreEvenedOut() throws {
        // Hard by heart rate, but always rated 3.
        let runs = (0..<6).map { Self.run(Double($0), seconds: 2400, rate: 170, effort: 3) }, blind = Self.run(7, seconds: 2400, effort: 3)
        let alone = try #require(Self.over([blind], now: 8).scores[blind.0.id]), among = try #require(Self.over(runs + [blind], now: 8).scores[blind.0.id])
        #expect(among.basis == .feel && abs(among.load / alone.load - 1.6) < 0.001)
    }

    @Test func usualWaitsForThreeWeeksAndSkipsTheOnesYouSay() throws {
        let runs = [0, 7, 14, 21].map { Self.run(Double($0)) } + [Self.run(15), Self.run(16)], o = Self.over(runs, now: 28)
        let now = try #require(o.weeks.last).start
        let u = try #require(o.usual(before: now, day: 0)), skipped = try #require(o.usual(before: now, day: 0, skipping: [o.weeks[2].start]))
        #expect(skipped.range.upperBound < u.range.upperBound && u.byNow > 0)
        #expect(o.usual(before: o.weeks[1].start, day: 0) == nil)
    }

    @Test func nothingAtAllIsFine() {
        let o = Self.over([], now: 0)
        #expect(o.weeks.isEmpty && o.score == nil && o.guess(5000) == nil)
    }

    @Test func liftsKeepTheirHistory() throws {
        let o = Self.over([], [Self.gym(0), Self.gym(3)], now: 5), squat = try #require(o.lifts["squat"])
        #expect(squat.count == 2 && squat[0].heaviest == 90 && squat[0].sets == 3 && squat[0].date < squat[1].date)
    }
}
