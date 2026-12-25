import ChalkCore
import SwiftUI

// MARK: Before

struct ReadyPage: View {
    /// Whole seconds to go, or nil while a permission is being asked for.
    var count: Int?
    /// About GPS, in a few words.
    var note: String
    var isFound: Bool
    /// What you've set out to do, if anything.
    var aim: String?
    var start: () -> Void

    var body: some View {
        Fit { k in
            VStack(spacing: 6 * k) {
                Spacer(minLength: 0)
                if let count, count > 0 {
                    Text("\(count)").font(.system(size: 72 * k, weight: .heavy)).monospacedDigit().minimumScaleFactor(0.6).foregroundStyle(Color.running).frame(minHeight: 48 * k, maxHeight: 70 * k).accessibilityLabel("Starts in \(count) seconds")
                } else {
                    Image(systemName: "figure.run").font(.system(size: 46 * k, weight: .semibold)).foregroundStyle(Color.running).frame(minHeight: 48 * k, maxHeight: 70 * k).accessibilityHidden(true)
                }
                if let aim { Text(aim).font(.system(size: 20 * k, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) }
                Text(note).font(.system(size: 14, weight: .medium)).foregroundStyle(isFound ? Color.running : .secondary).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Start Now", action: start).buttonStyle(BigButton(filled: true)).handGestureShortcut(.primaryAction).disabled(count == nil)
            }
        }
    }
}

/// An icon close to its words.
struct Tight: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.icon.imageScale(.small); configuration.title } }
}

// MARK: While running

/// Heart rate, with the zone it's in as a word and as one of five steps.
struct HeartLine: View {
    var rate: Double?
    var highest: Double
    var size: CGFloat

    var body: some View {
        let zone = rate.map { Zone.of($0, highest: highest) }
        HStack(spacing: 6) {
            Image(systemName: "heart.fill").font(.system(size: size * 0.6)).foregroundStyle(Color.beating)
            Text(rate.map { "\(Int($0.rounded()))" } ?? "–").font(.system(size: size, weight: .bold)).monospacedDigit()
            if let zone {
                VStack(alignment: .leading, spacing: 3) {
                    Text(zone.name).font(.system(size: max(12, size * 0.5), weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    HStack(spacing: 2) {
                        ForEach(Zone.allCases, id: \.self) { z in Capsule().fill(z.rawValue <= zone.rawValue ? AnyShapeStyle(Color.beating) : AnyShapeStyle(Color.well)).frame(width: size * 0.42, height: 4) }
                    }
                }
                .padding(.leading, 2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rate.map { "\(Show.rate($0)), \(zone?.name ?? "")" } ?? "No heart rate yet")
    }
}

/// A step of a workout: what to do, how much is left, and what comes after.
struct StepPage: View {
    var coach: Coach
    var face: RunFace

    var body: some View {
        Fit { k in
            VStack(alignment: .leading, spacing: 0) {
                if let step = coach.step, let left = coach.left(distance: face.distance, time: face.time) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(step.kind.name).font(.system(size: 20 * k, weight: .bold))
                        Spacer(minLength: 4)
                        if let place = coach.place { Text(place).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary) }
                    }
                    .lineLimit(1)
                    if case .open = step.goal {
                        let so = coach.soFar(distance: face.distance, time: face.time)
                        Figure(Show.clock(so.time.rounded(.down)), size: 54 * k, tint: .running)
                        Text("Until you’re ready").font(.system(size: 14)).foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        HeartLine(rate: face.rate, highest: face.highest, size: 26 * k)
                        Spacer(minLength: 0)
                    } else {
                        let parts = left.goal.figure(counting: true)
                        Figure(parts.value, parts.unit, size: 54 * k, tint: .running).padding(.vertical, -3 * k).accessibilityLabel("\(parts.value) \(parts.unit) left")
                        Capsule().fill(Color.well).frame(height: 6).overlay(alignment: .leading) {
                            GeometryReader { g in Capsule().fill(Color.running).frame(width: max(6, g.size.width * left.done)) }
                        }
                        .accessibilityHidden(true)
                        Spacer(minLength: 4)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Figure(face.pace.map(Show.paceOnly) ?? "–:––", "/" + Show.unitName, size: 30 * k)
                            if let aim = step.pace, let pace = face.pace {
                                Text(pace < aim.lowerBound * 0.99 ? "Ease off" : pace > aim.upperBound * 1.01 ? "Speed up" : "On pace").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                            }
                        }
                        if let aim = step.pace { line("Aim for", aim.words, k) } else if let rate = face.rate { line("Heart rate", "\(Int(rate.rounded()))", k) }
                        Spacer(minLength: 0)
                    }
                } else {
                    Text("Workout done").font(.system(size: 20 * k, weight: .bold))
                    Figure(Show.number(face.distance / Show.unit, 2), Show.unitName, size: 54 * k, tint: .running)
                    Spacer(minLength: 4)
                    Text("Keep going, or scroll down to end the run.").font(.system(size: 15)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(_ name: String, _ value: String, _ k: CGFloat) -> some View {
        (Text(name + " ").foregroundStyle(.secondary) + Text(value).fontWeight(.semibold)).font(.system(size: max(13, 15 * k))).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
    }
}

// MARK: Words for a workout

extension Step.Kind {
    /// The same words the phone uses.
    var name: String { switch self { case .warmUp: "Warm up"; case .work: "Go"; case .rest: "Recover"; case .coolDown: "Cool down" } }
}

extension Step.Goal {
    /// - Parameter counting: rounds what's left down to something that can be read on the move.
    func figure(counting: Bool = false) -> (value: String, unit: String) {
        switch self {
        case .open: return ("Open", "")
        case .time(let t): return (Show.clock(counting ? t.rounded(.up) : t), "")
        case .distance(let d):
            let tens = counting ? 10.0 : 1
            if Show.metric { return d < 1000 ? ("\(Int((d / tens).rounded(.up) * tens))", "m") : (Show.number(d / 1000, d.truncatingRemainder(dividingBy: 1000) == 0 ? 0 : counting ? 2 : 1), "km") }
            // Tracks are measured in meters everywhere, so a plain 400 or 800 stays one.
            if !counting, [200, 300, 400, 600, 800, 1000, 1200].contains(d) { return ("\(Int(d))", "m") }
            return d < 160 ? ("\(Int((d * 3.28084 / 10).rounded(.up) * 10))", "ft") : (Show.number(d / Show.unit, 2), "mi")
        }
    }
    var words: String { let f = figure(); return f.unit.isEmpty ? f.value : "\(f.value) \(f.unit)" }
}

extension ClosedRange<Double> {
    /// "4:05–4:15"
    var words: String { "\(Show.paceOnly(lowerBound))–\(Show.paceOnly(upperBound))" }
}

extension Coach {
    /// "3 of 6", counting only the hard parts.
    var place: String? {
        guard step?.kind == .work else { return nil }
        let all = steps.filter { $0.kind == .work }.count
        return all > 1 ? "\(steps[...index].filter { $0.kind == .work }.count) of \(all)" : nil
    }
}
