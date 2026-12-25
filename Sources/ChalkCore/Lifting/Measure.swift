import Foundation

/// Something about your body, on one day.
public struct Measure: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case weight, fat, neck, shoulders, chest, arms, waist, hips, thighs, calves
        /// Kilograms, a share of 100, or centimeters.
        public var isLength: Bool { self != .weight && self != .fat }
    }
    public var id: UUID
    public var kind: Kind
    public var date: Date
    public var value: Double
    public init(id: UUID = UUID(), _ kind: Kind, _ value: Double, on date: Date = .now) { self.id = id; self.kind = kind; self.value = value; self.date = date }

    /// A weight smoothed the way scales with an app do it, so one salty dinner doesn't look like a gain: each day moves the line a tenth of the way (Hacker's Diet, 1991).
    /// Days without a reading count too, so a gap doesn't hold the line back.
    public static func smooth(_ all: [Measure]) -> [(date: Date, value: Double)] {
        var out: [(date: Date, value: Double)] = []
        for m in all.sorted(by: { $0.date < $1.date }) {
            guard let last = out.last else { out.append((m.date, m.value)); continue }
            let days = max(0.2, m.date.timeIntervalSince(last.date) / 86400), part = 1 - pow(0.9, days)
            out.append((m.date, last.value + (m.value - last.value) * part))
        }
        return out
    }
}
