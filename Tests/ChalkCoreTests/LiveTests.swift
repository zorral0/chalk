import Foundation
import Testing
@testable import ChalkCore

@Suite struct LiveTests {
    /// A run at one speed, second by second.
    private func board(_ seconds: Int, speed: Double = 3, rate: Double? = 150, slope: Double = 0) -> Board {
        var b = Board(body: Body(resting: 50, highest: 200))
        for s in 0...seconds { b.add(moment(Double(s), speed: speed, rate: rate, slope: slope)) }
        return b
    }
    private func moment(_ s: Double, speed: Double = 3, rate: Double? = 150, slope: Double = 0) -> Moment {
        var m = Moment()
        (m.clock, m.moving, m.distance, m.rate, m.pace, m.altitude, m.cadence) = (s, s, s * speed, rate, 1 / speed, 100 + s * speed * slope, 170)
        return m
    }
    private func close(_ a: Double?, _ b: Double, _ by: Double) -> Bool { a.map { abs($0 - b) <= by } ?? false }

    @Test func averagesAndZones() {
        let b = board(1200)
        #expect(close(b.averagePace, 1 / 3, 0.001) && close(b.averageRate, 150, 0.01) && close(b.averageCadence, 170, 0.01))
        #expect(b.zones[Zone.steady.rawValue] == 1200 && b.zones.reduce(0, +) == 1200)
        // The same number the log gives the finished run.
        let beats = (0...1200).map { Beat(time: Double($0), rate: 150) }
        #expect(close(b.load, Load.fromHeart(beats, lasting: 1200, body: Body(resting: 50, highest: 200))!, 0.2))
        #expect(b.pulse.count <= 161 && b.heights.count <= 161)
    }

    @Test func lapsStartOver() {
        var b = board(300)
        let first = b.lap()
        #expect(first.number == 1 && close(first.distance, 900, 0.1) && first.time == 300)
        for s in 301...500 { b.add(moment(900 / 3 + Double(s - 300), rate: 170)) }
        #expect(b.lapNow.number == 2 && close(b.lapNow.distance, 600, 0.1) && close(b.lapNow.rate, 170, 0.1) && close(b.lapNow.pace, 1 / 3, 0.001))
        #expect(b.lapBefore == first && b.now.distance == 1500)
    }

    @Test func rollingPaceForgetsTheStart() {
        var b = Board()
        var d = 0.0
        for s in 0...1500 { d += s < 700 ? 2 : 4; var m = Moment(); (m.clock, m.moving, m.distance) = (Double(s), Double(s), d); b.add(m) }
        #expect(close(b.pace(last: 1000), 0.25, 0.003) && b.averagePace! > 0.3)
        // Half of it done at 4 m/s, so the finish leans on that.
        let finish = b.finish(at: d + 1000)
        #expect(finish! > 1500 + 250 && finish! < 1500 + 300)
        #expect(b.finish(at: d - 1) == nil)
    }

    @Test func hillsCountForMore() {
        let up = board(600, slope: 0.06), level = board(600)
        #expect(close(up.slope, 0.06, 0.002) && close(level.slope, 0, 0.001))
        #expect(up.flat > level.flat * 1.2 && up.flatPace! < up.now.pace!)
        #expect(close(up.climbRate, 0.06 * 3 * 3600, 25))
    }

    @Test func aGapDoesntCount() {
        var b = board(60)
        var m = moment(660); m.rate = 190
        b.add(m)
        #expect(b.zones[Zone.allOut.rawValue] == 15)
    }

    @Test func boardsAreKeptWhole() throws {
        var b = board(400); b.lap()
        #expect(try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(b)) == b)
    }

    // MARK: Chasing

    @Test func evenPaceChase() {
        let c = Chase(name: "25:00", distance: 5000, time: 1500)
        #expect(c.time(at: 2500) == 750 && c.distance(at: 750) == 2500)
        let l = c.lead(distance: 2600, time: 750)
        #expect(close(l.seconds, 30, 0.001) && close(l.meters, 100, 0.001))
        // Past the end it keeps going.
        #expect(close(c.time(at: 6000), 1800, 0.001) && close(c.distance(at: 1800), 6000, 0.001))
    }

    @Test func chasingYourself() throws {
        // Slow for the first half, quick for the second.
        let track = Make.track([(1000, 400), (1000, 200)])
        let c = try #require(Chase(name: "Best", track: track))
        #expect(close(c.time(at: 1000), 400, 12) && close(c.time, 600, 6))
        #expect(c.lead(distance: 500, time: 200).seconds < 15 && c.lead(distance: 500, time: 150).seconds > 35)
    }

    // MARK: Stretches

    @Test func findsEveryPass() throws {
        let once = Make.track([(3000, 900)])
        let stretch = try #require(Stretch(name: "Canal", track: once, from: 1000, to: 1800))
        let found = stretch.passes(once)
        #expect(found.count == 1 && close(found.first?.time, 240, 1.5))
        // Readings far apart still give the time to a second or so.
        let sparse = Track(Make.track([(3000, 900)]).points.enumerated().filter { $0.offset % 7 == 3 }.map { Fix(time: $0.element.time, latitude: $0.element.latitude, longitude: $0.element.longitude, altitude: 50) })
        #expect(close(stretch.passes(sparse).first?.time, 240, 3))
        // The other way isn't the same thing.
        #expect(stretch.passes(Make.track([(3000, 900)], backward: true)).isEmpty)
        // A quicker run over the same ground.
        #expect(close(stretch.passes(Make.track([(3000, 600)])).first?.time, 160, 1.5))
        // Somewhere else.
        #expect(stretch.passes(Make.track([(3000, 900)], north: 300)).isEmpty)
        // Turning off halfway doesn't count.
        #expect(stretch.passes(Make.track([(1400, 420)])).isEmpty)
    }

    @Test func saysHowYoureDoing() throws {
        let slow = Make.track([(3000, 900)]), quick = Make.track([(3000, 750)])
        let stretch = try #require(Stretch(name: "Canal", track: slow, from: 1000, to: 1800))
        var f = Follower(stretch, best: stretch.passes(slow).first)
        var leads: [Double] = [], ended: Stretch.Pass?, began = 0
        for p in quick.points {
            switch f.move(to: Place(p.latitude, p.longitude), distance: p.distance, time: p.time) {
            case .began: began += 1
            case .finished(let pass): ended = pass
            default: break
            }
            if let l = f.lead { leads.append(l) }
        }
        #expect(began == 1 && close(ended?.time, 200, 1.5) && close(leads.last, 40, 10))
        #expect(leads[leads.count / 2] > 8 && leads[leads.count / 2] < 32)
    }

    // MARK: Stopping

    @Test func stopsAndGoes() {
        var s = Still(), here = Place(45, -75), changes: [Still.Change] = []
        for t in 0..<60 {
            let speed = t < 20 || t >= 40 ? 3.0 : 0.2
            here.latitude += speed / 111_195
            if let c = s.look(speed: speed, place: here, time: Double(t)) { changes.append(c) }
        }
        #expect(changes == [.stopped(20), .moving])
    }

    @Test func oneOddReadingChangesNothing() {
        var s = Still()
        for t in 0..<30 { #expect(s.look(speed: t == 10 ? 0.1 : 3, place: Place(45, -75), time: Double(t)) == nil) }
        for t in 30..<60 { _ = s.look(speed: t == 50 ? 2 : 0, place: Place(45, -75), time: Double(t)) }
        #expect(s.isStill)
    }

    // MARK: Alerts

    @Test func alertsDontNag() {
        var a = Alerts(); a.rate = 120...160; a.reminder = .distance(1000)
        var dog = Watchdog(), said: [(Int, Watchdog.Bark)] = []
        for t in 0..<200 { if let b = dog.look(a, clock: Double(t), distance: Double(t) * 4, rate: t < 100 ? 150 : 170, pace: nil) { said.append((t, b)) } }
        #expect(said.map(\.0) == [110, 155])
        #expect(dog.look(a, clock: 260, distance: 1010, rate: 150, pace: nil) == .reminder("Drink"))
        #expect(dog.look(a, clock: 261, distance: 1014, rate: 150, pace: nil) == nil)
    }

    @Test func setupsAreKept() throws {
        var s = Setup(); s.alerts.pace = 0.25...0.3; s.screens.append(Screen(.numbers, [.power])); s.changed = Date(timeIntervalSince1970: 5)
        #expect(try JSONDecoder().decode(Setup.self, from: JSONEncoder().encode(s)) == s)
        #expect(Screen.usual.allSatisfy { $0.fields.count <= Screen.most && ($0.kind == .numbers) != $0.fields.isEmpty })
    }
}

extension Make {
    /// Runs straight east, in legs of meters and seconds.
    static func track(_ legs: [(Double, Double)], backward: Bool = false, north: Double = 0) -> Track {
        let across = 111_195 * cos(45 * Double.pi / 180), total = legs.reduce(0) { $0 + $1.0 }
        var fixes: [Fix] = [], t = 0.0, d = 0.0
        for (far, long) in legs { for _ in 0..<Int(long) { let x = backward ? total - d : d; fixes.append(Fix(time: 1_000_000 + t, latitude: 45 + north / 111_195, longitude: -75 + x / across, altitude: 50)); t += 1; d += far / long } }
        return Track(fixes)
    }
}

@Suite struct PackedTests {
    private struct Box: Codable, Equatable { @Packed var path: [Place] }

    @Test func pathsStaySmallAndRight() throws {
        let path = (0..<300).map { Place(-45.123456 + Double($0) * 0.0001, 179.9 - Double($0) * 0.001) }
        let data = try PropertyListEncoder().encode(Box(path: path)), back = try PropertyListDecoder().decode(Box.self, from: data).path
        #expect(back.count == 300 && zip(path, back).allSatisfy { $0.meters(to: $1) < 0.2 })
        let binary = PropertyListEncoder(); binary.outputFormat = .binary
        #expect(try binary.encode(Box(path: path)).count < 2600)
        // A list written the plain way still opens.
        #expect(try JSONDecoder().decode(Box.self, from: Data(#"{"path":[{"latitude":45,"longitude":-75}]}"#.utf8)).path == [Place(45, -75)])
    }

    @Test func findsTheBiggestClimb() throws {
        // Flat, up 30 m between 1 and 1.6 km, down again, then a bump of 10 m.
        func height(_ d: Double) -> Double { d < 1000 ? 50 : d < 1600 ? 50 + (d - 1000) / 20 : d < 2200 ? 80 - (d - 1600) / 20 : d < 2500 ? 50 + (d - 2200) / 30 : 60 }
        let across = 111_195 * cos(45 * Double.pi / 180)
        let track = Track((0..<1000).map { Fix(time: 1e6 + Double($0), latitude: 45, longitude: -75 + Double($0) * 3 / across, altitude: height(Double($0) * 3)) })
        let hill = try #require(track.steepest)
        #expect(abs(hill.lowerBound - 1000) < 120 && abs(hill.upperBound - 1600) < 120)
        #expect(Make.track([(3000, 900)]).steepest == nil)
    }
}

@Suite struct FeatTests {
    private func set(_ kg: Double, _ reps: Int, seconds: Double? = nil) -> Lift { Lift(kilograms: kg, reps: reps, seconds: seconds, done: .now) }
    private func session(_ id: String, _ lifts: [Lift]) -> GymSession { GymSession(name: "x", start: .now, blocks: [Block(exercise: Exercise.known.first { $0.id == id }!, lifts: lifts)]) }

    @Test func onlyRealRecordsCount() throws {
        let days = [session("bench-press", [set(80, 8), set(80, 7)]), session("bench-press", [set(82.5, 6)]), session("bench-press", [set(80, 10)])]
        let few = try #require(Gym.tops(Array(days.prefix(2)))["bench-press"]), top = try #require(Gym.tops(days)["bench-press"])
        #expect(Gym.feat(set(100, 5), .weight, over: few) == nil)
        #expect(top.heaviest == 82.5 && top.times == 3)
        #expect(Gym.feat(set(85, 1), .weight, over: top) == .heaviest(85))
        #expect(Gym.feat(set(82.5, 6), .weight, over: top) == nil)
        if case .strongest(let x)? = Gym.feat(set(82.5, 10), .weight, over: top) { #expect(abs(x - 110) < 0.5) } else { Issue.record("82.5 × 10 should be the strongest yet") }
        // Not done, or only a warm-up.
        #expect(Gym.feat(Lift(kilograms: 120, reps: 5), .weight, over: top) == nil)
        #expect(Gym.feat(Lift(kind: .warmUp, kilograms: 120, reps: 5, done: .now), .weight, over: top) == nil)
    }

    @Test func bodyweightAndTimeCountToo() throws {
        let ups = try #require(Gym.tops([8, 9, 10].map { session("bench-press", [set(0, $0)]) })["bench-press"])
        #expect(Gym.feat(set(0, 11), .bodyweight, over: ups) == .mostReps(11))
        #expect(Gym.feat(set(0, 10), .bodyweight, over: ups) == nil)
        #expect(Gym.feat(set(5, 3), .bodyweight, over: ups) == .heaviest(5))
        let holds = try #require(Gym.tops([40, 45, 50].map { session("bench-press", [set(0, 1, seconds: $0)]) })["bench-press"])
        #expect(Gym.feat(set(0, 1, seconds: 55), .time, over: holds) == .longest(55))
    }

    @Test func heartStaysWithTheSession() throws {
        var s = session("bench-press", [set(80, 8)])
        let old = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(GymSession.self, from: old).pulse == nil)
        s.pulse = Pulse(average: 121, highest: 158, zones: [600, 900, 300, 60, 0], energy: 312)
        #expect(try JSONDecoder().decode(GymSession.self, from: JSONEncoder().encode(s)) == s)
    }
}
