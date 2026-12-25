import Foundation
import Testing
@testable import ChalkCore

/// Goes through a real export and holds it against what Apple says about the same runs. It only runs when asked to: REAL=<path to the zip> ./test.sh --filter RealExport
@Suite(.enabled(if: ProcessInfo.processInfo.environment["REAL"] != nil)) struct RealExportTests {
    @Test func againstApplesOwnNumbers() async throws {
        let clock = ContinuousClock(), from = clock.now
        guard case .batch(let batch) = try Import.open(URL(filePath: ProcessInfo.processInfo.environment["REAL"]!)), let all = batch.health else { Issue.record("not an Apple export"); return }
        print("read in \(clock.now - from):", batch.count)
        var off: [Double] = []
        for await step in batch.steps() {
            switch step.outcome {
            case .brought(.run(let b)):
                let w = all.workouts.first { $0.key == b.run.key }!, track = Track(b.fixes, pauses: b.run.pauses), d = Digest(b.run, track: track, beats: b.beats)
                let apple = w.about.distance ?? 0, raw = b.beats.map(\.rate).max() ?? 0
                func f(_ x: Double?, _ n: Int = 0) -> String { x.map { String(format: "%.\(n)f", $0) } ?? "-" }
                print(b.run.start.formatted(.iso8601.year().month().day()), b.run.name, w.key.split(separator: ":").last!.prefix(6), "| km", f(d.distance / 1000, 2), "apple", f(apple / 1000, 2), "| min", f(d.moving / 60, 1), "apple", f((w.about.moving ?? 0) / 60, 1),
                      "| up", f(d.up), "apple", f(w.about.climb), "| hr", f(d.averageRate), "apple", f(w.about.averageRate), "top", f(d.highestRate), "raw", f(raw), "| felt", f(b.run.effort), b.run.isIndoor ? "indoor" : "", b.run.isLine ? "line" : "", "path", d.path.count, "5k", d.bests.first { $0.mark == .k5 }.map { "\(Int($0.time) / 60):\(String(format: "%02d", Int($0.time) % 60))" } ?? "-", "laps", b.run.laps.count, b.run.zone, b.problem.map { "\($0)" } ?? "")
                if track.distance > 0, apple > 0 { off.append(track.distance / apple - 1) }
            case .brought(.gym(let g)): print(g.session.start.formatted(.iso8601.year().month().day()), g.session.name, Int(g.session.length / 60), "min felt", g.session.effort ?? -1, "load", Int(g.session.load), g.beats.count)
            case .failed(let n, let p): Issue.record("\(n): \(p)")
            default: break
            }
        }
        off.sort()
        print("distance off by", off.map { String(format: "%+.1f%%", $0 * 100) }.joined(separator: " "))
    }
}

extension RealExportTests {
    /// Runs every real run through what the watch does while you run, one reading at a time, and compares that with the numbers worked out afterwards.
    @Test func liveAgainstAfterwards() async throws {
        guard case .batch(let batch) = try Import.open(URL(filePath: ProcessInfo.processInfo.environment["REAL"]!)) else { return }
        var runs: [(Run, Track, Digest, [Beat])] = []
        for await step in batch.steps() { if case .brought(.run(let b)) = step.outcome, !b.run.isIndoor, !b.run.isLine { let t = Track(b.fixes, pauses: b.run.pauses); runs.append((b.run, t, Digest(b.run, track: t, beats: b.beats), b.beats)) } }
        func f(_ x: Double?, _ n: Int = 0) -> String { x.map { String(format: "%.\(n)f", $0) } ?? "-" }
        var ways: [Way] = []
        struct Way { var stretch: Stretch; var from: Int }
        for (i, r) in runs.enumerated() where r.1.distance > 2500 && ways.count < 6 && i % 4 == 0 { if let s = Stretch(name: r.0.name, track: r.1, from: 800, to: 1800) { ways.append(Way(stretch: s, from: i)) } }
        var starts = 0, ends = 0
        for (i, (run, track, d, beats)) in runs.enumerated() {
            guard let first = track.points.first else { continue }
            var board = Board(body: Body(resting: 55, highest: 195)), still = Still(), stops = 0, b = 0, followers = ways.map { Follower($0.stretch) }, live: [Int: Double] = [:], last: Track.Point?
            for p in track.points {
                var m = Moment()
                (m.clock, m.moving, m.distance, m.altitude, m.climb) = (p.time - first.time, p.moving, p.distance, p.altitude, 0)
                while b < beats.count, beats[b].time <= p.time { b += 1 }
                m.rate = b > 0 && p.time - beats[b - 1].time < 30 ? beats[b - 1].rate : nil
                board.add(m); 
                let speed = last.map { p.time > $0.time ? (p.distance - $0.distance) / (p.time - $0.time) : 0 } ?? 3
                if case .stopped? = still.look(speed: speed, place: Place(p.latitude, p.longitude), time: p.time) { stops += 1 }
                last = p
                for n in followers.indices { if case .finished(let pass)? = followers[n].move(to: Place(p.latitude, p.longitude), distance: p.distance, time: p.time) { live[n] = pass.time } }
            }
            print(run.start.formatted(.iso8601.year().month().day()), "km", f(d.distance / 1000, 2), "| hr", f(board.averageRate), "after", f(d.averageRate), "| flat pace", f(board.averageFlatPace.map { $0 * 1000 }), "| slope", f(board.slope.map { $0 * 100 }, 1), "| stops", stops,
                  "| stretches", ways.enumerated().compactMap { n, w in let after = w.stretch.passes(track); return after.isEmpty && live[n] == nil ? nil : "\(n)\(w.from == i ? "*" : ""): live \(f(live[n])) after \(after.map { f($0.time) }.joined(separator: ","))" }.joined(separator: "; "))
            if ways.contains(where: { $0.from == i }) { starts += 1; if live[ways.firstIndex { $0.from == i }!] != nil { ends += 1 } }
        }
        // A stretch cut from a run has to be found in that same run.
        #expect(starts > 0 && ends == starts)
    }
}
