import ChalkCore
import SwiftUI

/// Everything about a gym session at one moment, for the page of numbers.
struct GymFace: Equatable {
    var time: TimeInterval = 0
    var sets = 0, planned = 0
    /// Kilograms so far.
    var volume = 0.0
    var rate: Double?
    var highest = 190.0
    var board = Board()
}

/// How the session is going: the clock, your heart, and what you've moved.
struct GymNumbersPage: View {
    var face: GymFace

    var body: some View {
        let zone = face.rate.map { Zone.of($0, highest: face.highest) }
        Fit { k in
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Figure(Show.clock(face.time.rounded(.down)), size: 40 * k, tint: .lifting)
                    Spacer(minLength: 6)
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill").font(.system(size: 14 * k)).foregroundStyle(Color.beating)
                        Text(face.rate.map { "\(Int($0.rounded()))" } ?? "–").font(.system(size: 24 * k, weight: .bold)).monospacedDigit()
                    }
                    .fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(face.rate.map { "Heart rate \(Int($0.rounded()))" } ?? "No heart rate yet")
                }
                .lineLimit(1).frame(height: 42 * k)
                Spacer(minLength: 2)
                HStack(alignment: .top, spacing: 8) {
                    cell("\(face.sets)", face.planned > face.sets ? "of \(face.planned)" : "", face.sets == 1 ? "Set" : "Sets", k)
                    let lifted = Show.volume(face.volume).split(separator: " ")
                    cell(face.volume > 0 ? String(lifted.first ?? "") : "–", face.volume > 0 ? String(lifted.last ?? "") : "", face.board.now.energy.map { "Lifted, \(Int($0.rounded())) cal" } ?? "Lifted", k)
                }
                Spacer(minLength: 3)
                ZoneBars(zones: face.board.zones, here: zone, k: k * 0.84).padding(.horizontal, 5).padding(.bottom, 9 * k)
            }
        }
    }

    private func cell(_ value: String, _ unit: String, _ name: String, _ k: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: -1) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 22 * k, weight: .bold))
                if !unit.isEmpty { Text(unit).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary) }
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).frame(height: 25 * k)
            Text(name).font(.system(size: max(12, 12.5 * k))).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

struct GymControlsPage: View {
    var all: () -> Void
    var add: () -> Void
    var end: () -> Void
    var lock: () -> Void

    var body: some View {
        Fit { k in
            VStack(spacing: 7 * k) {
                HStack(spacing: 7) { button("All sets", "list.bullet", .lifting, k, all); button("Add", "plus", .lifting, k, add) }
                HStack(spacing: 7) { button("End", "stop.fill", .white, k, end); button("Lock", "drop.fill", .white, k, lock) }
            }
        }
    }

    private func button(_ name: String, _ symbol: String, _ tint: Color, _ k: CGFloat, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { VStack(spacing: 4) { Image(systemName: symbol).font(.system(size: 22 * k, weight: .semibold)).frame(height: 26 * k); Text(name).font(.system(size: 14, weight: .semibold)) } }
            .buttonStyle(BigButton(tint: tint, height: 74 * k))
    }
}

/// Covers the page for a few seconds when a set beats everything before it.
struct FeatPage: View {
    var best: GymFlow.Best

    var body: some View {
        Fit { k in
            VStack(spacing: 3 * k) {
                Image(systemName: "medal.fill").font(.system(size: 40 * k, weight: .semibold)).foregroundStyle(Color.lifting).padding(.bottom, 4)
                Text(best.feat.title).font(.system(size: 22 * k, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(best.exercise.name).font(.system(size: 16 * k, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                Text(best.feat.words(best.lift, best.exercise.kind).replacing(", ", with: "\n")).font(.system(size: 15 * k)).monospacedDigit().foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
            }
            .multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black).accessibilityElement(children: .combine)
    }
}

/// Everything about the session that just ended, for the inside of a scroll view.
struct GymSummaryBody: View {
    var session: GymSession
    var bests: [GymFlow.Best]
    /// Kilograms the same exercises came to last time.
    var before: Double?
    var place: String
    var isSent: Bool
    var close: () -> Void = {}

    var body: some View {
        let items = items, muscles = Gym.sets([session]).sorted { ($0.value, $1.key.name) > ($1.value, $0.key.name) }.prefix(5)
        VStack(alignment: .leading, spacing: 10) {
            Text(session.name).font(.system(size: 20, weight: .bold)).lineLimit(2)
            SummaryBody.cell(.init(value: "\(session.sets)", name: session.sets == 1 ? "Working set" : "Working sets"), 44, .lifting)
            ForEach(bests) { b in SummaryBody.note("medal.fill", "\(b.feat.title): \(b.exercise.name)", b.feat.words(b.lift, b.exercise.kind), .lifting) }
            if let before, before > 0, session.volume > before * 1.01 { SummaryBody.note("arrow.up", "\(Show.volume(session.volume - before)) more", "than last time you did these", .lifting) }
            ForEach(Array(stride(from: 0, to: items.count, by: 2)), id: \.self) { i in
                HStack(alignment: .top, spacing: 6) { ForEach(items[i..<min(i + 2, items.count)]) { SummaryBody.cell($0, 22, .white).frame(maxWidth: .infinity, alignment: .leading) } }
            }
            SummaryBody.heading("Exercises")
            VStack(alignment: .leading, spacing: 6) {
                ForEach(session.blocks) { b in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(b.exercise.name).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                        if let top = b.working.max(by: { $0.size(b.exercise.kind) < $1.size(b.exercise.kind) }) { Text("\(Show.count(b.working.count, "set")), up to \(top.words(b.exercise.kind))").font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary) } else { Text("Warm-ups only").font(.system(size: 13)).foregroundStyle(.secondary) }
                    }
                }
            }
            if let most = muscles.first?.value {
                SummaryBody.heading("Muscles, in sets")
                VStack(spacing: 4) {
                    ForEach(Array(muscles), id: \.key) { m, n in
                        HStack(spacing: 6) {
                            Text(m.name).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).frame(width: 72, alignment: .leading)
                            GeometryReader { g in Capsule().fill(Color.lifting).frame(width: max(g.size.height, g.size.width * n / most)) }.frame(height: 10)
                            Text(Show.sets(n)).font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(width: 26, alignment: .trailing)
                        }
                        .frame(height: 16).accessibilityElement(children: .combine)
                    }
                }
            }
            if let p = session.pulse, p.zones.reduce(0, +) > 30 { SummaryBody.heading("Heart rate zones"); ZoneBars(zones: p.zones) }
            Label(place, systemImage: isSent ? "checkmark" : "iphone").labelStyle(Tight()).font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 2)
            Button("Done", action: close).buttonStyle(BigButton(tint: .lifting, filled: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var items: [SummaryBody.Item] {
        var out: [SummaryBody.Item] = [.init(value: Show.span(session.length), name: "Time")]
        if session.volume > 0 { let v = Show.volume(session.volume).split(separator: " "); out.append(.init(value: String(v.first ?? ""), unit: String(v.last ?? ""), name: "Lifted")) }
        if let p = session.pulse {
            out += [.init(value: "\(Int(p.average))", unit: "bpm", name: "Heart rate"), .init(value: "\(Int(p.highest))", unit: "bpm", name: "Highest")]
            if let e = p.energy { out.append(.init(value: "\(Int(e.rounded()))", unit: "cal", name: "Active")) }
        }
        if session.load >= 1 { out.append(.init(value: "\(Int(session.load.rounded()))", name: "Load")) }
        return out
    }
}
