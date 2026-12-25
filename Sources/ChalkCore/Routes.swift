import Foundation

/// The same way round, more than once.
public struct Route: Hashable, Identifiable, Sendable {
    /// The first run on it.
    public var id: UUID
    public var runs: [UUID]
    public var distance: Double
    public var path: [Place]
}

public enum Routes {
    /// Whether two paths are the same route in the same direction. Each is walked in 48 equal steps, and the steps have to stay close.
    public static func same(_ a: [Place], _ b: [Place], _ lengths: (Double, Double)) -> Bool {
        guard a.count > 3, b.count > 3, let a0 = a.first, let b0 = b.first else { return false }
        let long = max(lengths.0, lengths.1), short = min(lengths.0, lengths.1)
        guard short > 400, short / long > 0.92, a0.meters(to: b0) < 250 else { return false }
        let gaps = zip(even(a), even(b)).map { $0.meters(to: $1) }.sorted()
        // A closed street or the other sidewalk is fine. A different way home isn't.
        return gaps[gaps.count / 2] < 45 && gaps[gaps.count * 9 / 10] < 140
    }

    /// - Parameter runs: each run's path and length, oldest first.
    public static func group(_ runs: [(id: UUID, path: [Place], distance: Double)]) -> [Route] {
        var out: [Route] = []
        for r in runs where r.path.count > 3 {
            if let i = out.firstIndex(where: { same($0.path, r.path, ($0.distance, r.distance)) }) { out[i].runs.append(r.id) } else { out.append(Route(id: r.id, runs: [r.id], distance: r.distance, path: r.path)) }
        }
        return out.filter { $0.runs.count > 1 }
    }

    public static func even(_ path: [Place], _ count: Int = 48) -> [Place] {
        var along = [0.0]
        for (a, b) in zip(path, path.dropFirst()) { along.append(along[along.count - 1] + a.meters(to: b)) }
        guard let total = along.last, total > 0 else { return Array(repeating: path[0], count: count) }
        var i = 0
        return (0..<count).map { n in
            let want = total * Double(n) / Double(count - 1)
            while i < path.count - 2, along[i + 1] < want { i += 1 }
            let step = along[i + 1] - along[i], part = step > 0 ? min(1, max(0, (want - along[i]) / step)) : 0
            return Place(path[i].latitude + (path[i + 1].latitude - path[i].latitude) * part, path[i].longitude + (path[i + 1].longitude - path[i].longitude) * part)
        }
    }
}
