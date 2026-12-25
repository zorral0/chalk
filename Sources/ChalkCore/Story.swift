import Foundation

/// Something worth saying about a run, from fixed rules. It only says what the numbers show.
public struct Remark: Hashable, Sendable {
    public enum Kind: String, Sendable { case record, route, pacing, hills, easy, hard, heat, long }
    public var kind: Kind
    public var text: String
}

public enum Story {
    public struct Past: Sendable {
        public var run: Run
        public var digest: Digest
        public var load: Double
        public init(run: Run, digest: Digest, load: Double) { self.run = run; self.digest = digest; self.load = load }
    }

    /// - Parameters:
    ///   - others: every other run, in any order. Only the ones before this count.
    ///   - route: the runs on the same route, this one left out.
    ///   - pace: writes a pace difference in your units, such as "8 seconds a kilometer".
    public static func remarks(_ this: Past, others: [Past], route: Set<UUID> = [], highest: Double, splits: [Split] = [], pace: (Double) -> String) -> [Remark] {
        let before = others.filter { $0.run.start < this.run.start }
        var out: [Remark] = []

        if this.run.countsForRecords {
            // Only the longest record is worth the first line. A fast 5 km usually takes the shorter ones with it.
            for best in this.digest.bests.reversed() where best.mark.rawValue >= 1000 {
                let past = before.filter(\.run.countsForRecords).compactMap { p in p.digest.bests.first { $0.mark == best.mark }?.time }
                guard past.count >= 2 else { continue }
                let quicker = past.filter { $0 < best.time }.count
                if quicker == 0, let old = past.min() { out.append(.init(kind: .record, text: "Your fastest \(best.mark.name) yet, by \(words(old - best.time)).")); break }
                if quicker < 3, past.count >= 6 { out.append(.init(kind: .record, text: "Your \(quicker == 1 ? "second" : "third") fastest \(best.mark.name).")); break }
            }
        }

        let same = before.filter { route.contains($0.run.id) && $0.digest.distance > 0 }
        if same.count >= 2 {
            // Against lately, not against a year ago.
            let usual = middle(same.sorted { $0.run.start < $1.run.start }.suffix(10).map { $0.digest.pace() }), gap = usual - this.digest.pace()
            if abs(gap) * 1000 < 3 { out.append(.init(kind: .route, text: "About your usual pace on this route.")) } else {
                out.append(.init(kind: .route, text: "\(pace(abs(gap))) \(gap > 0 ? "faster" : "slower") than you usually run this route."))
            }
        }

        let whole = splits.filter { $0.distance > 800 }
        if whole.count >= 4 {
            let half = whole.count / 2, a = mean(whole.prefix(half).map(\.pace)), b = mean(whole.suffix(half).map(\.pace)), change = a - b
            if change * 1000 > 5 { out.append(.init(kind: .pacing, text: "You sped up: the second half was \(pace(change)) faster.")) }
            else if change * 1000 < -12 { out.append(.init(kind: .pacing, text: "You faded: the second half was \(pace(-change)) slower.")) }
            else { out.append(.init(kind: .pacing, text: "Evenly paced from start to finish.")) }
        }

        if this.digest.distance > 0, this.digest.flat / this.digest.distance > 1.025 {
            out.append(.init(kind: .hills, text: "The hills cost you about \(pace(this.digest.pace() - this.digest.flatPace)). On the flat this was a quicker run."))
        }

        let zones = Zone.times(this.digest.rates, highest: highest), total = zones.values.reduce(0, +)
        if total > 600 {
            let easy = ((zones[.light] ?? 0) + (zones[.easy] ?? 0) + (zones[.steady] ?? 0)) / total, hard = ((zones[.hard] ?? 0) + (zones[.allOut] ?? 0)) / total
            if easy > 0.85 { out.append(.init(kind: .easy, text: "Easy throughout, which is what builds endurance.")) }
            else if hard > 0.5 { out.append(.init(kind: .hard, text: "Hard work: \(Int((hard * 100).rounded()))% of it above 80% of your highest heart rate.")) }
        }

        let month = before.filter { this.run.start.timeIntervalSince($0.run.start) < 60 * 86400 }
        if month.count >= 5, let far = month.map(\.digest.distance).max(), this.digest.distance > far * 1.02 { out.append(.init(kind: .long, text: "Your longest run in two months.")) }
        return Array(out.prefix(4))
    }

    static func words(_ seconds: TimeInterval) -> String {
        let s = max(1, Int(seconds.rounded()))
        return s < 60 ? "\(s)\u{00A0}second\(s == 1 ? "" : "s")" : s % 60 == 0 ? "\(s / 60)\u{00A0}min" : "\(s / 60)\u{00A0}min\u{00A0}\(s % 60)\u{00A0}s"
    }
    static func middle(_ x: [Double]) -> Double { let s = x.sorted(); return s.isEmpty ? 0 : s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2 }
    static func mean(_ x: [Double]) -> Double { x.isEmpty ? 0 : x.reduce(0, +) / Double(x.count) }
}
