import Foundation
import Testing
@testable import ChalkCore

@Suite struct LibraryTests {
    func empty() -> Library { Library(FileManager.default.temporaryDirectory.appending(path: "chalk-\(UUID().uuidString)")) }

    @Test func aRunComesBackTheSame() throws {
        let lib = empty(); defer { try? FileManager.default.removeItem(at: lib.root) }
        let fixes = Made.run([(3, 900)]), beats = (0..<900).map { Beat(time: fixes[0].time + Double($0), rate: 150) }
        let run = Run(name: "Test", start: Date(timeIntervalSince1970: fixes[0].time), source: .phone, pauses: [Span(1e6, 1e6 + 2)])
        try lib.save(run, fixes: fixes, beats: beats)
        #expect(lib.runs() == [run])
        #expect(lib.beats(run.id) == beats)
        #expect(abs(lib.track(run).distance - Track(fixes).distance) < 1)
        let d = lib.digest(run)
        #expect(d == lib.digest(run) && d.averageRate == 150 && d.highestRate == 150)
        #expect(d.path.count > 50 && d.path.count < 400 && d.bests.contains { $0.mark == .mile })
    }

    @Test func aHalfWrittenLineCostsOneReading() throws {
        let lib = empty(); defer { try? FileManager.default.removeItem(at: lib.root) }
        let fixes = Made.run([(3, 60)]), run = Run(name: "Cut", start: .now, source: .phone)
        try lib.save(run, fixes: fixes, beats: [])
        let file = lib.folder(run.id).appending(path: "track.csv")
        try Data(contentsOf: file).dropLast(20).write(to: file)
        #expect(lib.fixes(run.id).count == fixes.count - 1)
    }

    @Test func deletedThingsCanComeBack() throws {
        let lib = empty(); defer { try? FileManager.default.removeItem(at: lib.root) }
        let run = Run(name: "Oops", start: .now, source: .phone), gym = GymSession(name: "Legs", start: Date(timeIntervalSince1970: 5))
        try lib.save(run, fixes: [], beats: []); try lib.save(gym)
        try lib.delete(run: run.id); try lib.delete(session: gym.id)
        #expect(lib.runs().isEmpty && lib.sessions().isEmpty)
        lib.emptyOldBin()
        try lib.restore(run: run.id); try lib.restore(session: gym.id)
        #expect(lib.runs().count == 1 && lib.sessions() == [gym])
        try lib.delete(run: run.id)
        lib.emptyOldBin(now: .now.addingTimeInterval(40 * 86400))
        #expect(throws: (any Error).self) { try lib.restore(run: run.id) }
    }

    @Test func oldFilesStillOpen() throws {
        let json = #"{"id":"6B29FC40-CA47-1067-B31D-00DD010662DA","name":"Old","start":0}"#
        let run = try JSONDecoder().decode(Run.self, from: Data(json.utf8))
        #expect(run.countsForRecords && run.pauses.isEmpty && run.source == .file)
    }

    @Test func ratesGiveTheSameLoadAsReadings() throws {
        let beats = (0..<2400).map { Beat(time: Double($0), rate: 120 + Double($0 / 60)) }, body = Body()
        let d = Digest(Run(name: "", start: .now, source: .file), track: Track([]), beats: beats)
        #expect(abs(try #require(Load.fromRates(d.rates, lasting: 2400, body: body)) - (try #require(Load.fromHeart(beats, lasting: 2400, body: body)))) < 0.1)
    }

    @Test func aRunWithOnlyTotalsStillCounts() {
        let run = Run(name: "Treadmill", start: .now, source: .strava, isIndoor: true, told: .init(distance: 5000, moving: 1500, elapsed: 1600, averageRate: 150))
        let d = Digest(run, track: Track([]), beats: [])
        #expect(d.distance == 5000 && d.averageRate == 150 && d.bests.isEmpty)
        let load = Load.of(run, d, body: Body(), threshold: 5000 / 1500)
        #expect(load.basis == .pace && abs(load.load - 41.67) < 0.1)
    }

    @Test func anHourAtThresholdPaceIsOneHundredToo() {
        let v = Race.threshold(50)
        #expect(abs(Load.fromPace(flat: v * 3600, moving: 3600, threshold: v) - 100) < 0.001)
    }
}

@Suite struct RouteTests {
    func loop(_ size: Double, noise: Double = 0, reversed: Bool = false, seed: UInt64 = 1) -> [Place] {
        var dice = SplitMix(state: seed)
        let p = (0...200).map { i in let a = Double(i) / 200 * 2 * .pi; return Place(43.6 + (sin(a) * size + dice.bell() * noise) / 111_195, -79.4 + ((1 - cos(a)) * size + dice.bell() * noise) / 80_500) }
        return reversed ? p.reversed() : p
    }

    @Test func theSameLoopIsFound() {
        #expect(Routes.same(loop(800, noise: 6), loop(800, noise: 6, seed: 2), (5026, 5060)))
    }
    @Test func theOtherWayRoundIsAnotherRoute() { #expect(!Routes.same(loop(800), loop(800, reversed: true), (5026, 5026))) }
    @Test func aBiggerLoopIsAnotherRoute() { #expect(!Routes.same(loop(800), loop(1000), (5026, 6283))) }

    @Test func groups() {
        let ids = (0..<5).map { _ in UUID() }
        let g = Routes.group([(ids[0], loop(800, noise: 5), 5026), (ids[1], loop(400), 2513), (ids[2], loop(800, noise: 5, seed: 9), 5040), (ids[3], loop(800, reversed: true), 5026), (ids[4], [], 0)])
        #expect(g.count == 1 && g[0].runs == [ids[0], ids[2]])
    }
}

@Suite struct WorkoutTests {
    @Test func theCoachFollowsAlong() {
        let w = Workout(name: "", sets: [.init(1, [Step(.warmUp, .time(60))]), .init(2, [Step(.work, .distance(400)), Step(.rest, .time(30))]), .init(1, [Step(.coolDown, .open)])])
        var c = Coach(w)
        #expect(c.steps.count == 6)
        var kinds: [Step.Kind] = [], distance = 0.0
        for t in 0...600 {
            if c.update(distance: distance, time: Double(t)), let s = c.step { kinds.append(s.kind) }
            distance += 4
        }
        #expect(kinds == [.work, .rest, .work, .rest, .coolDown])
        #expect(!c.isOver)
        c.skip(distance: distance, time: 601)
        #expect(c.isOver && c.left(distance: distance, time: 602) == nil)
    }

    @Test func pacesGetFasterAndMatchTheTables() {
        let p = Effortful.allCases.map { $0.pace(50) }
        for (a, b) in zip(p, p.dropFirst()) { #expect(b.upperBound < a.lowerBound) }
        // For a score of 50 the tables say about 4:15 a kilometer at threshold, 3:55 for intervals and 5:07 to 5:41 easy.
        #expect((248...262).contains(p[2].lowerBound * 1000) && (228...242).contains(p[3].lowerBound * 1000))
        #expect((295...320).contains(p[0].lowerBound * 1000) && (330...355).contains(p[0].upperBound * 1000))
    }
}

@Suite struct PlannerTests {
    @Test(arguments: 1...6, 0...4) func everyWeekKeepsItsRules(_ runs: Int, _ lifts: Int) {
        for longDay in 1...7 {
            for number in 0..<8 {
                let w = Planner.week(Habits(runs: runs, lifts: lifts, longDay: longDay), recent: 30_000, score: 45, number: number)
                #expect(w.filter(\.isRun).count == runs && w.filter(\.isLift).count == lifts)
                let hard = Set(w.filter(\.isHard).map(\.weekday))
                for d in hard { #expect(!hard.contains(d % 7 + 1)) }
                for l in w where l.kind == .legs || l.kind == .fullBody { #expect(!hard.contains(l.weekday % 7 + 1), "legs the day before a hard run: \(runs) runs, \(lifts) lifts, week \(number)") }
                #expect(Set(w.filter(\.isRun).map(\.weekday)).count == runs && Set(w.filter(\.isLift).map(\.weekday)).count == lifts)
            }
        }
    }

    @Test func distanceGrowsGently() {
        let weeks = (0..<8).map { Planner.distance(30_000, runs: 4, number: $0, weeksToRace: nil) }
        let full = weeks.enumerated().filter { $0.offset % 4 != 3 }.map(\.element)
        for (a, b) in zip(full, full.dropFirst()) { #expect(b >= a && b <= a * 1.1) }
        #expect(weeks[3] < weeks[2] && weeks[7] < weeks[6])
        #expect(Planner.distance(30_000, runs: 4, number: 9, weeksToRace: 0) == 12_000)
        // However long the plan runs, the fourth week stays the easy one.
        for n in stride(from: 3, to: 60, by: 4) { #expect(Planner.distance(30_000, runs: 4, number: n, weeksToRace: nil) < Planner.distance(30_000, runs: 4, number: n - 1, weeksToRace: nil)) }
    }

    @Test func raceWeekHasTheRaceAndNoHeavyLegs() {
        let race = Date(timeIntervalSince1970: 1_800_000_000), w = Planner.week(Habits(runs: 4, lifts: 3, race: race, raceDistance: 10_000), recent: 30_000, score: 45, number: 9, weeksToRace: 0)
        #expect(w.filter { $0.kind == .race }.count == 1 && !w.contains { $0.kind == .legs || $0.kind == .intervals || $0.kind == .long })
    }

    @Test func everyRoutineUsesRealExercises() {
        let ids = Set(Exercise.known.map(\.id))
        #expect(ids.count == Exercise.known.count)
        for i in Routine.starters.flatMap(\.items) { #expect(ids.contains(i.exercise)) }
    }
}

@Suite struct StoryTests {
    func past(_ day: Double, _ time: TimeInterval) -> Story.Past {
        var d = Digest(); d.distance = 5000; d.moving = time; d.elapsed = time; d.flat = 5000; d.bests = [.init(mark: .k5, time: time, from: 0)]
        return .init(run: Run(name: "", start: Date(timeIntervalSince1970: day * 86400), source: .file), digest: d, load: 40)
    }

    @Test func aRecordIsOnlyARecordAgainstEarlierRuns() {
        let runs = [past(1, 1500), past(2, 1480), past(4, 1300)], this = past(3, 1450)
        let r = Story.remarks(this, others: runs, highest: 190) { "\(Int($0 * 1000)) seconds" }
        #expect(r.first?.text == "Your fastest 5 km yet, by 30\u{00A0}seconds.")
        var bad = this; bad.run.countsForRecords = false
        #expect(!Story.remarks(bad, others: runs, highest: 190) { _ in "" }.contains { $0.kind == .record })
    }

    @Test func sameRouteIsComparedWithUsual() {
        let runs = [past(1, 1500), past(2, 1500), past(3, 1500)]
        let r = Story.remarks(past(4, 1450), others: runs, route: Set(runs.map(\.run.id)), highest: 190) { "\(Int(($0 * 1000).rounded())) seconds" }
        #expect(r.contains { $0.text == "10 seconds faster than you usually run this route." })
    }
    /// The app keeps its newest runs first, and it's those that say what's usual.
    @Test func usualMeansLatelyNotLastYear() {
        let old = (1...30).map { past(Double($0), 1800) }, new = (31...45).map { past(Double($0), 1500) }, all = Array((old + new).reversed())
        let r = Story.remarks(past(50, 1450), others: all, route: Set(all.map(\.run.id)), highest: 190) { "\(Int(($0 * 1000).rounded())) seconds" }
        #expect(r.contains { $0.text == "10 seconds faster than you usually run this route." })
    }
}
