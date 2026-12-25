import Foundation
import Testing
@testable import ChalkCore

private let day = 1_790_000_000.0
private func stamp(_ t: TimeInterval) -> String {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: -5 * 3600); f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
    return f.string(from: Date(timeIntervalSince1970: t))
}
private func workout(_ kind: String, _ from: TimeInterval, _ minutes: Double, source: String = "Watch", _ inside: String = "") -> String {
    """
     <Workout workoutActivityType="HKWorkoutActivityType\(kind)" duration="\(minutes)" durationUnit="min" sourceName="\(source)" device="&lt;&lt;HKDevice&gt;, name:Watch&gt;" startDate="\(stamp(from))" endDate="\(stamp(from + minutes * 60))">
    \(inside)
     </Workout>

    """
}
private func beat(_ t: TimeInterval, _ rate: Double) -> String { " <Record type=\"HKQuantityTypeIdentifierHeartRate\" sourceName=\"Watch\" unit=\"count/min\" startDate=\"\(stamp(t))\" endDate=\"\(stamp(t))\" value=\"\(rate)\"/>\n" }
private func file(_ body: String) -> Data { Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE HealthData [\n<!ELEMENT HealthData (Record|Workout)*>\n]>\n<HealthData locale=\"en_CA\">\n \(body)</HealthData>\n".utf8) }
private func meters(_ km: Double) -> String { "  <WorkoutStatistics type=\"HKQuantityTypeIdentifierDistanceWalkingRunning\" sum=\"\(km)\" unit=\"km\"/>\n" }
private let heart = "  <WorkoutStatistics type=\"HKQuantityTypeIdentifierHeartRate\" average=\"140\" maximum=\"160\" unit=\"count/min\"/>\n"

private func bring(_ url: URL) async throws -> (items: [Import.Item], batch: Batch) {
    guard case .batch(let batch) = try Import.open(url) else { throw Import.Problem.unknown }
    var items: [Import.Item] = []
    for await s in batch.steps() { if case .brought(let i) = s.outcome { items.append(i) } }
    return (items, batch)
}

@Suite struct AppleExportTests {
    @Test func aRunComesWithItsRouteHeartRateAndRating() async throws {
        let fixes = Make.fixes(1800, from: day)
        let gpx = String(decoding: Make.gpx(fixes, type: nil), as: UTF8.self)
        let run = workout("Running", day, 32, """
          <MetadataEntry key="HKTimeZone" value="America/Vancouver"/>
          <MetadataEntry key="HKElevationAscended" value="1937 cm"/>
          <WorkoutEvent type="HKWorkoutEventTypeLap" date="\(stamp(day))" duration="10" durationUnit="min"/>
          <WorkoutEvent type="HKWorkoutEventTypePause" date="\(stamp(day + 1800))"/>
        \(meters(5.4))\(heart)  <WorkoutActivity uuid="A" duration="32" durationUnit="min">
           <WorkoutStatistics type="HKQuantityTypeIdentifierDistanceWalkingRunning" sum="99" unit="km"/>
          </WorkoutActivity>
          <WorkoutRoute sourceName="Watch"><FileReference path="/workout-routes/a.gpx"/></WorkoutRoute>
          <Record type="HKQuantityTypeIdentifierWorkoutEffortScore" unit="appleEffortScore" value="6"/>
          <Record type="HKQuantityTypeIdentifierEstimatedWorkoutEffortScore" unit="appleEffortScore" value="9"/>
        """)
        let beats = stride(from: -600.0, to: 2400, by: 10).map { beat(day + $0, $0 < 0 ? 60 : 140) }.joined()
        let url = try Make.zip([("apple_health_export/export_cda.xml", Data("<ClinicalDocument/>".utf8)), ("apple_health_export/exportación.xml", file(beats + run)), ("apple_health_export/workout-routes/a.gpx", Data(gpx.utf8))])
        let (items, batch) = try await bring(url)
        #expect(batch.isHealth && !batch.isStrava)
        guard case .run(let b)? = items.first else { Issue.record("no run"); return }
        #expect(b.run.source == .health && b.run.zone == "America/Vancouver" && b.run.effort == 6)
        #expect(b.run.start == Date(timeIntervalSince1970: day))
        #expect(b.fixes.count == fixes.count && b.beats.count == 193 && b.beats.allSatisfy { $0.rate == 140 })
        // It was paused and never went on, so the rest of it isn't running. The lap was pressed ten minutes in.
        #expect(b.run.pauses == [Span(day + 1800, day + 1920)] && b.run.laps == [day + 600])
    }

    @Test func gymSessionsAndOtherSports() async throws {
        let all = workout("TraditionalStrengthTraining", day, 45, heart + "  <Record type=\"HKQuantityTypeIdentifierWorkoutEffortScore\" value=\"7\"/>") + workout("DownhillSkiing", day + 90_000, 90)
            + workout("Running", day + 180_000, 60, "  <MetadataEntry key=\"HKIndoorWorkout\" value=\"1\"/>\n" + meters(11.5))
        let (items, batch) = try await bring(Make.zip([("apple_health_export/export.xml", file(all))]))
        #expect(batch.count.runs == 1 && batch.count.sessions == 1 && batch.count.others == ["Downhill Skiing": 1])
        guard case .gym(let g)? = items.first, case .run(let r)? = items.last else { Issue.record("missing"); return }
        #expect(g.session.effort == 7 && g.session.length == 2700 && g.note == "From Watch")
        #expect(r.run.isIndoor && r.run.told?.distance == 11_500 && r.run.told?.moving == 3600)
    }

    /// One long run from an app on the phone, and the same hour and a half as three from the watch.
    @Test func theSameRunTwice() async throws {
        let all = workout("Running", day, 87, source: "Phone app", meters(13.3)) + workout("Running", day + 1, 57, meters(8.9) + heart) + workout("Running", day + 3500, 6, meters(0.8) + heart) + workout("Running", day + 3900, 21, meters(3.4) + heart)
        let (items, batch) = try await bring(Make.zip([("apple_health_export/export.xml", file(all))]))
        #expect(items.count == 3 && batch.count.doubles == 1)
        #expect(items.compactMap { if case .run(let r) = $0 { r.run.told?.distance } else { nil } }.reduce(0, +) == 13_100)
    }

    /// Strava saves its routes with the same time on every point, and two saved in the same minute get one file name between them.
    @Test func aRouteThatIsOnlyALine() async throws {
        let fixes = Make.fixes(1800, from: day).map { var f = $0; f.time = day + 90_000; return f }, track = Track(Make.fixes(1800, from: day))
        let gpx = Make.gpx(fixes, type: nil), route = "  <WorkoutRoute sourceName=\"Strava\"><FileReference path=\"/workout-routes/a.gpx\"/></WorkoutRoute>\n"
        let all = workout("Running", day, 30, source: "Strava", meters(track.distance / 1000) + route) + workout("Running", day + 86_400, 5, source: "Strava", meters(0.8) + route)
        let url = try Make.zip([("apple_health_export/export.xml", file(all)), ("apple_health_export/workout-routes/a.gpx", gpx)])
        let (items, _) = try await bring(url)
        guard case .run(let a)? = items.first, case .run(let b)? = items.last else { Issue.record("missing"); return }
        let d = Digest(a.run, track: Track(a.fixes, pauses: []), beats: [])
        #expect(a.run.isLine && d.path.count > 10 && abs(d.distance - track.distance) < 1 && d.moving == 1800)
        // The other one's line isn't in the file, so it keeps its numbers and gets no route, but it wasn't indoors.
        #expect(!b.run.isLine && b.fixes.isEmpty && !b.run.isIndoor && b.run.told?.distance == 800)
        let written = String(decoding: try GPX.write(a.run, fixes: a.fixes, beats: []), as: UTF8.self)
        #expect(written.components(separatedBy: "<trkpt").count > 100 && written.components(separatedBy: "<time>").count == 2)
    }

    /// Apple's own climb is far less than the heights along the route add up to, so the hills count for less.
    @Test func heightsThatDrifted() {
        let fixes = Make.fixes(1800, from: day).enumerated().map { i, f in var f = f; f.altitude = 100 + 20 * sin(Double(i) / 60); return f }
        let track = Track(fixes), up = track.climb().up, flat = track.flatDistance() - track.distance
        #expect(up > 100 && flat > 5)
        #expect(abs(track.trusting(climb: up / 4).flatDistance() - track.distance - flat / 4) < 0.01)
        #expect(track.trusting(climb: nil).flatDistance() == track.flatDistance() && track.trusting(climb: up * 3).flatDistance() == track.flatDistance())
        let run = Run(name: "Run", start: Date(timeIntervalSince1970: day), source: .health, told: .init(distance: track.distance, moving: 1800, elapsed: 1800, climb: 0))
        #expect(Digest(run, track: track, beats: []).up == 0 && Digest(run, track: track, beats: []).flat == track.distance)
    }

    /// The watch said 5.00 km in just under 25 minutes, and the line between the places came out a few meters short. It's still a 5 km.
    @Test func aRecordIsntLostToAFewMeters() {
        let fixes = Make.fixes(1800, from: day), gps = Track(fixes).distance
        func run(_ told: Double?) -> Run { Run(name: "Run", start: Date(timeIntervalSince1970: day), source: .health, told: told.map { .init(distance: $0, moving: 1800, elapsed: 1800) }) }
        let short = Double(Int(gps / 1000)) * 1000
        let scale = (short - 12) / gps, near = fixes.map { var f = $0; f.latitude = fixes[0].latitude + (f.latitude - fixes[0].latitude) * scale; f.longitude = fixes[0].longitude + (f.longitude - fixes[0].longitude) * scale; return f }
        let track = Track(near), mark = Mark(rawValue: short)
        #expect(abs(track.distance - (short - 12)) < 3)
        if let mark {
            #expect(!Digest(run(nil), track: track, beats: []).bests.contains { $0.mark == mark })
            #expect(Digest(run(short + 2), track: track, beats: []).bests.contains { $0.mark == mark })
        }
        let d = Digest(run(short + 2), track: track, beats: [])
        #expect(d.distance == short + 2 || abs(d.distance - short - 2) < 0.001)
        // Far apart, the watch missed something or the GPS did, so the route decides.
        #expect(abs(Digest(run(gps * 1.4), track: track, beats: []).distance - track.distance) < 0.001)
        // Doing it twice changes nothing.
        #expect(abs(track.matching(run(short + 2).told).matching(run(short + 2).told).distance - short - 2) < 0.001)
    }

    /// A shoelace stops the clock, a rest between hard bits doesn't.
    @Test func shortPausesAreLeftOutOfRecords() {
        func best(_ rest: Double) -> Effort? {
            let fixes = Make.fixes(1800, from: day).map { var f = $0; if f.time > day + 900 { f.time += rest }; return f }
            return Track(fixes, pauses: [Span(day + 900, day + 900 + rest)]).best(5000)
        }
        let whole = Track(Make.fixes(1800, from: day)).best(5000)!.time
        let short = best(13)!, long = best(120)!
        #expect(abs(short.time - whole) < 2.5 && short.paused == 13)
        #expect(long.time > whole + 115 && long.paused == 0)
    }

    @Test func aLineHasToFitTheRun() {
        let fixes = Make.fixes(600, from: day), real = Track(fixes).distance
        #expect(fixes.asLine(from: 0, lasting: 600, covering: real) == nil)
        let flat = fixes.map { var f = $0; f.time = day; return f }
        #expect(flat.asLine(from: 0, lasting: 600, covering: real * 1.4)?.isEmpty == true)
        // In Apple Health itself they're a hair apart.
        let hair = fixes.enumerated().map { i, f in var f = f; f.time = day + Double(i) / 100_000; return f }
        #expect(hair.asLine(from: 1000, lasting: 600, covering: real)?.last?.time == 1600)
        let line = flat.asLine(from: 1000, lasting: 600, covering: real)
        #expect(line?.first?.time == 1000 && line?.last?.time == 1600)
    }

    @Test func aSessionWithNothingWrittenDownStillCounts() {
        let start = Date(timeIntervalSince1970: day)
        #expect(GymSession(name: "Gym", start: start, end: start + 2880).load == Load.fromFeel(5, lasting: 2880))
        #expect(GymSession(name: "Gym", start: start, end: start + 2880, effort: 8).load == Load.fromFeel(8, lasting: 2880))
        // One that was left running all day.
        #expect(GymSession(name: "Gym", start: start, end: start + 40_000).load < 100)
    }

    @Test func notWhatItSays() throws {
        #expect(throws: Import.Problem.unknown) { try Import.open(Make.zip([("export.xml", Data("<something/>\n".utf8))])) }
    }

    @Test func whichOfTwoIsKept() {
        func c(_ a: Double, _ b: Double, _ worth: Int) -> Import.Claim { .init(start: a * 60, end: b * 60, worth: worth) }
        #expect(Import.doubles([c(0, 30, 1), c(40, 70, 1)]).isEmpty)
        #expect(Import.doubles([c(0, 30, 1), c(1, 30, 3)]) == [0])
        #expect(Import.doubles([c(0, 30, 3), c(1, 30, 3)]) == [1])
        // The better one covers only the end, so leaving out the long one would lose most of the run.
        #expect(Import.doubles([c(0, 60, 1), c(50, 60, 3)]) == [1])
        // One run ending as the next begins is two runs.
        #expect(Import.doubles([c(0, 30, 1), c(29, 60, 3)]).isEmpty)
    }

    @Test func aRunThatIsAlreadyHereInPieces() {
        func o(_ from: Double, _ minutes: Double, _ km: Double) -> Import.Outline { .init(start: Date(timeIntervalSince1970: day + from * 60), elapsed: minutes * 60, distance: km * 1000) }
        #expect(Import.isHere(o(0, 87, 13.3), among: [o(0, 57, 8.9), o(63, 6, 0.8), o(69, 19, 3.4)]))
        #expect(Import.isHere(o(63, 6, 0.8), among: [o(0, 87, 13.3)]))
        #expect(!Import.isHere(o(0, 60, 10), among: [o(50, 10, 1.7)]))
        #expect(!Import.isHere(o(0, 60, 10), among: []))
    }
}

@Suite struct TrustedBeatTests {
    private func beats(_ rate: (Double) -> Double) -> [Beat] { stride(from: 0.0, to: 1800, by: 5).map { Beat(time: day + $0, rate: rate($0)) } }

    @Test func stepsMistakenForAPulse() {
        let good = Beat.trusted(beats { $0 < 65 ? 205 : min(140, 100 + ($0 - 65) / 3) })
        #expect(good.map(\.rate).max() == 140 && good.first?.time == day + 65)
    }
    @Test func hardRunsKeepTheirPeaks() {
        // Intervals after a warm-up, and a race that starts hard and stays hard.
        let intervals = beats { $0 < 300 ? 90 + $0 / 6 : Int($0 / 120) % 2 == 0 ? 178 : 140 }, race = beats { min(182, 95 + $0 / 1.5) }
        #expect(Beat.trusted(intervals) == intervals && Beat.trusted(race) == race)
    }
    @Test func aShortRecordingIsLeftAlone() { let b = beats { _ in 190 }.prefix(40).map { $0 }; #expect(Beat.trusted(b) == b) }
}
