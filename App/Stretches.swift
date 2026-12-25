import Charts
import ChalkCore
import SwiftUI

/// Every time you've run over each of your stretches, looked up again whenever a run or a stretch changes.
@MainActor @Observable final class Timings {
    struct Row: Hashable, Identifiable, Sendable { var run: UUID; var date: Date; var pass: Stretch.Pass; var id: TimeInterval { pass.start } }
    private struct Key: Hashable { var stretch: UUID; var run: UUID; var distance: Double }

    /// Fastest first.
    private(set) var rows: [UUID: [Row]] = [:]
    private(set) var isLooking = false
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private var known: [Key: [Stretch.Pass]] = [:]
    @ObservationIgnored private var again = false

    func latest(_ id: UUID) -> Date? { rows[id]?.map(\.date).max() }

    /// Goes over what it hasn't seen yet, then tells the watch.
    func look() {
        again = true
        guard !isLooking else { return }
        isLooking = true
        Task {
            while again { again = false; await work() }
            isLooking = false
            Watch.shared.tell()
        }
    }

    private func work() async {
        guard let model else { return }
        let stretches = model.you.stretches, lib = model.library, digests = model.digests
        let runs = model.runs.filter { !$0.isLine && !$0.isIndoor && (digests[$0.id]?.path.count ?? 0) > 2 }
        for run in runs {
            let left = stretches.filter { known[Key(stretch: $0.id, run: run.id, distance: digests[run.id]?.distance ?? 0)] == nil }
            guard !left.isEmpty else { continue }
            let path = digests[run.id]?.path ?? []
            let found = await Task.detached(priority: .utility) { () -> [UUID: [Stretch.Pass]] in
                // The light path says at once when a run was nowhere near, and its whole recording stays closed.
                let near = left.filter { s in s.path.first.map { gate in path.contains { gate.meters(to: $0) < 400 } } ?? false }
                guard !near.isEmpty else { return [:] }
                let track = lib.track(run)
                return Dictionary(uniqueKeysWithValues: near.map { ($0.id, $0.passes(track)) })
            }.value
            for s in left { known[Key(stretch: s.id, run: run.id, distance: digests[run.id]?.distance ?? 0)] = found[s.id] ?? [] }
        }
        var out: [UUID: [Row]] = [:]
        for s in stretches {
            out[s.id] = runs.flatMap { r in (known[Key(stretch: s.id, run: r.id, distance: digests[r.id]?.distance ?? 0)] ?? []).map { Row(run: r.id, date: r.start, pass: $0) } }.sorted { $0.pass.time < $1.pass.time }
        }
        if out != rows { rows = out }
    }
}

/// On a run's page: the stretches you ran over, how fast, and a way to make a new one.
struct StretchesCard: View {
    @Environment(AppModel.self) private var model
    let run: UUID

    var body: some View {
        let on = model.you.stretches.flatMap { s in (model.timings.rows[s.id] ?? []).enumerated().filter { $0.element.run == run }.map { (stretch: s, place: $0.offset + 1, row: $0.element) } }
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: "Stretches", detail: on.isEmpty ? nil : Show.count(on.count, "time"))
            ForEach(on, id: \.row.id) { s in
                Button { model.modal = .stretch(s.stretch.id) } label: {
                    HStack(spacing: 12) {
                        RouteMark(path: s.stretch.path)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.stretch.name).font(.headline).lineLimit(1)
                            Text("\(Show.short(s.stretch.distance)), \(Show.pace(s.row.pass.time / s.stretch.distance))").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Show.clock(s.row.pass.time)).font(.headline).monospacedDigit()
                            Text(place(s.place, of: s.stretch)).font(.subheadline).foregroundStyle(s.place == 1 ? Color.running : .secondary)
                        }
                        Chevron()
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(Press())
            }
            if on.isEmpty { Text("Pick a hill, a loop or a straight piece of path. Chalk times you on it every time, and your watch races you against your best while you run.").font(.subheadline).foregroundStyle(.secondary) }
            Button { model.modal = .cut(run) } label: { Label("Time a Stretch of This Run", systemImage: "flag.checkered") }.buttonStyle(WideStyle())
        }
        .cardBox()
    }

    private func place(_ n: Int, of s: Stretch) -> String {
        guard let all = model.timings.rows[s.id], all.count > 1 else { return "First time" }
        return n == 1 ? "Your best" : "\(Show.nth(n)) of \(all.count)"
    }
}

struct StretchesPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Page(title: "Stretches", detail: "Pieces of road you time yourself on") {
            if model.you.stretches.isEmpty {
                Nothing(symbol: "flag.checkered", title: "None Yet", words: "Open a run and choose Time a Stretch of This Run. Every other run over the same ground is timed too, and your watch shows how far ahead of your best you are.").cardBox(24)
            }
            ForEach(model.you.stretches) { s in
                let all = model.timings.rows[s.id] ?? []
                Button { model.modal = .stretch(s.id) } label: {
                    HStack(spacing: 14) {
                        RouteMark(path: s.path)
                        VStack(alignment: .leading, spacing: 3) { Text(s.name).font(.headline).lineLimit(1); Text("\(Show.short(s.distance)), \(Show.count(all.count, "time"))").font(.subheadline).foregroundStyle(.secondary) }
                        Spacer()
                        if let best = all.first { VStack(alignment: .trailing, spacing: 3) { Text(Show.clock(best.pass.time)).font(.headline).monospacedDigit(); Text("Best").font(.subheadline).foregroundStyle(.secondary) } }
                        Chevron()
                    }
                    .cardBox(12).contentShape(.rect)
                }
                .buttonStyle(Press())
            }
        }
    }
}

struct StretchPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID

    var body: some View {
        if let s = model.you.stretches.first(where: { $0.id == id }) {
            let all = model.timings.rows[id] ?? [], byDate = all.sorted { $0.pass.start < $1.pass.start }, best = all.first?.pass.time ?? 0
            // Within a few months, only the month would say the same thing several times.
            let isShort = (byDate.last?.date ?? .now).timeIntervalSince(byDate.first?.date ?? .now) < 150 * 86400
            Page(title: s.name, detail: "\(Show.short(s.distance))\(s.climb >= 3 ? ", climbs \(Show.height(s.climb))" : "")") {
                Menu {
                    Button("Remove", systemImage: "trash", role: .destructive) { model.you.stretches.removeAll { $0.id == id }; dismiss() }
                } label: { Image(systemName: "ellipsis").font(.headline).frame(width: 36, height: 36).contentShape(.rect) }.accessibilityLabel("Change")
            } inside: {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 16) {
                        RouteShape(path: s.path).stroke(Color.running, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)).frame(width: 96, height: 96)
                        if let first = all.first {
                            StatStrip(stats: [Stat(value: Show.clock(first.pass.time), name: "Best", symbol: "trophy.fill", tint: .running), Stat(value: Show.pace(first.pass.time / s.distance), name: "Pace", symbol: "speedometer")])
                        } else { Text(model.timings.isLooking ? "Looking through your runs…" : "No run has gone all the way over it yet.").font(.subheadline).foregroundStyle(.secondary) }
                    }
                    if byDate.count > 1 {
                        Chart {
                            ForEach(byDate) { r in
                                LineMark(x: .value("Date", r.date), y: .value("Time", -r.pass.time)).foregroundStyle(Color.running.opacity(0.3)).lineStyle(StrokeStyle(lineWidth: 2)).interpolationMethod(.monotone)
                                PointMark(x: .value("Date", r.date), y: .value("Time", -r.pass.time)).foregroundStyle(Color.running).symbolSize(r.id == all.first?.id ? 110 : 44)
                            }
                        }
                        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) { v in AxisGridLine().foregroundStyle(Color.primary.opacity(0.06)); AxisValueLabel { if let x = v.as(Double.self) { Text(Show.clock(-x)) } } } }
                        .chartYScale(domain: .automatic(includesZero: false)).chartXScale(range: .plotDimension(startPadding: 6, endPadding: 12))
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: isShort ? 3 : 4)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.06)); AxisValueLabel(format: isShort ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated)) } }
                        .frame(height: 170)
                    }
                }
                .cardBox()
                if !all.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(all.enumerated()), id: \.element.id) { i, r in
                            if i > 0 { Divider().padding(.leading, 50) }
                            Button { model.modal = nil; model.card = .run(r.run) } label: {
                                HStack(spacing: 12) {
                                    Text("\(i + 1)").font(.headline).monospacedDigit().foregroundStyle(i == 0 ? Color.running : .secondary).frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) { Text(Show.day(r.date)).font(.headline); Text(model.run(r.run)?.name ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                                    Spacer(minLength: 4)
                                    VStack(alignment: .trailing, spacing: 2) { Text(Show.clock(r.pass.time)).font(.headline).monospacedDigit(); Text(i == 0 ? Show.pace(r.pass.time / s.distance) : r.pass.time - best < 0.5 ? "Level" : "+\(Show.clock(r.pass.time - best))").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                                    Chevron()
                                }
                                .padding(.horizontal, 14).frame(minHeight: 62).contentShape(.rect)
                            }
                            .buttonStyle(Press())
                        }
                    }
                    .background(Color.card, in: .rect(cornerRadius: 22))
                }
                Text("Timed from its start to its end, red lights included, only in this direction.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 12)
            }
        } else { Page(title: "Stretch") { Nothing(symbol: "flag.checkered", title: "It’s Gone", words: "This stretch was removed.").cardBox() } }
    }
}

/// Picks a piece of one run to time yourself on.
struct CutStretchPage: View {
    @Environment(AppModel.self) private var model
    let run: UUID
    @State private var track: Track?
    @State private var name = ""
    @State private var from = 0.25
    @State private var to = 0.5

    var body: some View {
        Page(title: "Time a Stretch", detail: model.run(run)?.name) {
            if let track, let path = model.digests[run]?.path, track.distance > Stretch.least * 2 {
                let a = from * track.distance, b = to * track.distance, n = Double(max(1, path.count - 1)), isShort = b - a < Stretch.least
                VStack(alignment: .leading, spacing: 16) {
                    ZStack {
                        RouteShape(path: path).stroke(Color.primary.opacity(0.15), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        RoutePart(path: path, from: from * n, to: to * n).stroke(Color.running, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    }
                    .frame(maxWidth: .infinity).frame(height: 220).accessibilityHidden(true)
                    StatStrip(stats: [Stat(value: Show.short(b - a), name: "Long", symbol: "ruler"), Stat(value: time(track, a, b), name: "This run", symbol: "stopwatch"), Stat(value: "\(Show.number(a / Show.unit, 2))–\(Show.number(b / Show.unit, 2)) \(Show.unitName)", name: "Where", symbol: "mappin.and.ellipse")])
                    ends(track)
                    if let hill = track.steepest { Button { withAnimation(.snappy) { (from, to) = (hill.lowerBound / track.distance, hill.upperBound / track.distance) }; if name.isEmpty { name = "The Hill" } } label: { Label("Use the Biggest Climb", systemImage: "mountain.2.fill") }.buttonStyle(WideStyle()) }
                }
                .cardBox()
                VStack(spacing: 12) {
                    TextField("Name, such as Canal Path", text: $name).font(.headline).submitLabel(.done).padding(.horizontal, 14).frame(minHeight: 50).background(Color.well, in: .rect(cornerRadius: 14))
                    Button("Save Stretch") { save(track, a, b) }.buttonStyle(WideStyle(filled: true)).disabled(isShort)
                    if isShort { Text("Make it at least \(Show.short(Stretch.least)) long, or GPS matters more than your legs.").font(.footnote).foregroundStyle(.secondary) }
                }
                .cardBox()
            } else { ProgressView().frame(maxWidth: .infinity, minHeight: 200).cardBox() }
        }
        .task { guard track == nil, let r = model.run(run) else { return }; let lib = model.library; track = await Task.detached(priority: .userInitiated) { lib.track(r) }.value }
    }

    private func ends(_ track: Track) -> some View {
        // Fifty meters a nudge, since a slider alone can't be that exact on a long run.
        let nudge = 50 / track.distance, least = Stretch.least / track.distance
        return VStack(spacing: 10) {
            end("Start", $from, 0...max(0.001, 1 - least), nudge).onChange(of: from) { if to < from + least { to = min(1, from + least) } }
            end("End", $to, min(least, 0.999)...1, nudge).onChange(of: to) { if from > to - least { from = max(0, to - least) } }
        }
    }

    private func end(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ nudge: Double) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.subheadline.weight(.medium)).frame(width: 40, alignment: .leading)
            Slider(value: value, in: range) { Text(name) }
            Stepper(name, onIncrement: { value.wrappedValue = min(range.upperBound, value.wrappedValue + nudge) }, onDecrement: { value.wrappedValue = max(range.lowerBound, value.wrappedValue - nudge) }).labelsHidden()
        }
    }

    private func time(_ track: Track, _ a: Double, _ b: Double) -> String { track.time(at: a).flatMap { s in track.time(at: b).map { Show.clock($0 - s) } } ?? "–" }

    private func save(_ track: Track, _ a: Double, _ b: Double) {
        let words = name.trimmingCharacters(in: .whitespaces)
        guard let new = Stretch(name: words.isEmpty ? "Stretch \(model.you.stretches.count + 1)" : words, track: track, from: a, to: b) else { return }
        model.you.stretches.append(new)
        model.modal = .stretch(new.id)
    }
}

/// How you ran, as the watch measured it.
struct FormCard: View {
    var form: Run.Form

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: "How you ran", detail: "Averages")
            let all = stats
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 14) {
                ForEach(Array(stride(from: 0, to: all.count, by: 3)), id: \.self) { i in
                    GridRow {
                        ForEach(all[i..<min(i + 3, all.count)]) { s in
                            VStack(alignment: .leading, spacing: 2) { Amount(text: s.value); Text(s.name).font(.footnote).foregroundStyle(.secondary) }
                                .lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .cardBox()
    }

    private var stats: [Stat] {
        var out: [Stat] = []
        if let c = form.cadence { out.append(Stat(value: "\(Int(c.rounded())) spm", name: "Cadence", symbol: "metronome.fill")) }
        if let s = form.stride { out.append(Stat(value: Show.metric ? "\(Show.number(s, 2)) m" : "\(Show.number(s * 3.28084, 1)) ft", name: "Stride", symbol: "arrow.left.and.right")) }
        if let p = form.power { out.append(Stat(value: "\(Int(p.rounded())) W", name: "Power", symbol: "bolt.fill")) }
        if let g = form.contact { out.append(Stat(value: "\(Int(g.rounded())) ms", name: "Ground contact", symbol: "shoe.fill")) }
        if let b = form.bounce { out.append(Stat(value: Show.metric ? "\(Show.number(b, 1)) cm" : "\(Show.number(b / 2.54, 1)) in", name: "Bounce", symbol: "arrow.up.and.down")) }
        if let e = form.energy { out.append(Stat(value: "\(Int(e.rounded())) cal", name: "Active", symbol: "flame.fill")) }
        return out
    }
}
