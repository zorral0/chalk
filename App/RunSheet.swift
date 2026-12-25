import ChalkCore
import SwiftUI

/// Everything about one run that takes its readings to work out. It's made once, when the run is opened.
struct Opened: Sendable {
    var track: Track
    var beats: [Beat]
    var splits: [Split]
    var laps: [Split]
    var curve: Curve

    init(_ run: Run, _ library: Library, unit: Double) {
        track = library.track(run)
        beats = Beat.trusted(library.beats(run.id))
        // A route that's only a line says nothing about when you were where, so there's only heart rate to show over time.
        let isBare = run.isLine || track.points.count < 2
        splits = isBare ? [] : track.splits(every: unit)
        laps = isBare ? [] : track.laps(at: run.laps)
        curve = isBare ? Curve(beats, from: run.start.timeIntervalSince1970, lasting: run.told?.elapsed ?? 0) : Curve(track, beats)
    }

    /// Average heart rate over a stretch of time.
    func rate(_ span: Span) -> Double? {
        let r = beats.filter { $0.time >= span.start && $0.time <= span.end }.map(\.rate)
        return r.count > 2 ? r.reduce(0, +) / Double(r.count) : nil
    }
}

/// Pace, heart rate and height along the run, evenly spread by distance and light enough to draw every frame.
struct Curve: Sendable {
    struct Sample: Sendable { var distance: Double; var time: TimeInterval; var pace: Double?; var rate: Double?; var height: Double? }
    var samples: [Sample] = []
    var pace: ClosedRange<Double>?
    var rate: ClosedRange<Double>?
    var height: ClosedRange<Double>?
    /// Only heart rate, by the clock. A sample's distance is then its time.
    var isTimed = false

    init(_ beats: [Beat], from start: TimeInterval, lasting: TimeInterval) {
        guard lasting > 120, beats.count > 10 else { return }
        isTimed = true
        let count = min(320, max(40, Int(lasting / 10)))
        var beat = 0
        for i in 0...count {
            let t = lasting * Double(i) / Double(count)
            while beat < beats.count - 1, beats[beat + 1].time <= start + t { beat += 1 }
            let some = beats[max(0, beat - 4)...min(beats.count - 1, beat + 4)].filter { abs($0.time - start - t) < 45 }
            var rate = some.isEmpty ? nil : some.map(\.rate).reduce(0, +) / Double(some.count)
            // Without a workout going, a watch looks only every few minutes, so the line runs from one reading to the next.
            if some.isEmpty, beat + 1 < beats.count, case let (a, b) = (beats[beat], beats[beat + 1]), a.time <= start + t, b.time - a.time < 900 {
                rate = a.rate + (b.rate - a.rate) * (start + t - a.time) / (b.time - a.time)
            }
            samples.append(Sample(distance: t, time: t, rate: rate))
        }
        let rates = samples.compactMap(\.rate)
        guard rates.count > samples.count / 3, let lo = rates.min(), let hi = rates.max() else { samples = []; return }
        rate = (lo - 4)...(max(hi, lo + 20) + 4)
    }

    init(_ track: Track, _ beats: [Beat]) {
        guard track.distance > 200, let start = track.points.first?.time else { return }
        let count = min(320, max(40, Int(track.distance / 20))), reach = max(55, track.distance / 90)
        var beat = 0, point = 0
        for i in 0...count {
            let d = track.distance * Double(i) / Double(count), a = max(0, d - reach), b = min(track.distance, d + reach)
            guard let t = track.time(at: d), let ma = track.moving(at: a), let mb = track.moving(at: b) else { continue }
            while beat < beats.count - 1, beats[beat + 1].time <= t { beat += 1 }
            while point < track.points.count - 1, track.points[point + 1].distance <= d { point += 1 }
            var near: Double?
            if beats.indices.contains(beat), abs(beats[beat].time - t) < 20 {
                let some = beats[max(0, beat - 4)...min(beats.count - 1, beat + 4)]
                near = some.map(\.rate).reduce(0, +) / Double(some.count)
            }
            samples.append(Sample(distance: d, time: t - start, pace: mb > ma ? (mb - ma) / (b - a) : nil, rate: near, height: track.points[point].altitude))
        }
        // Heights hop about by a meter or two, so they're eased.
        let raw = samples.map(\.height)
        for i in samples.indices { let n = raw[max(0, i - 3)...min(raw.count - 1, i + 3)].compactMap { $0 }; samples[i].height = n.isEmpty ? nil : n.reduce(0, +) / Double(n.count) }
        // A stop at a light shouldn't flatten everything else, so the slowest few are left to run off the edge.
        let paces = samples.compactMap(\.pace).sorted()
        if paces.count > 10 { let q = paces[paces.count / 50], s = min(paces[paces.count * 49 / 50], paces[paces.count / 2] * 1.45), room = max(0.012, (s - q) * 0.15, (0.085 - (s - q)) / 2); pace = (q - room)...(s + room) }
        let rates = samples.compactMap(\.rate)
        if rates.count > samples.count / 3, let lo = rates.min(), let hi = rates.max() { rate = (lo - 4)...(max(hi, lo + 20) + 4) }
        let heights = samples.compactMap(\.height)
        if heights.count > samples.count / 2, let lo = heights.min(), let hi = heights.max() { height = lo...max(hi, lo + 25) }
    }

    func at(_ distance: Double) -> Sample? {
        guard let last = samples.last, last.distance > 0 else { return nil }
        return samples[min(samples.count - 1, max(0, Int((distance / last.distance * Double(samples.count - 1)).rounded())))]
    }
}

struct RunSheet: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    @State private var opened: Opened?
    @State private var asks = false

    var body: some View {
        Tall {
            if let run = model.run(id), let digest = model.digests[id] {
                SheetHeader(title: run.name, detail: "\(Show.day(run.start, run.timeZone)), \(Show.time(run.start, run.timeZone))", close: close) { menu(run) }
                StatStrip(stats: numbers(run, digest), counts: true)
                HStack(spacing: 10) {
                    if digest.path.count >= 10 { Button { fly() } label: { Label("Fly Over", systemImage: "airplane") }.buttonStyle(TileStyle(main: true)).disabled(opened == nil) }
                    if let route = model.over.route(of: id) { Button { model.modal = .route(route.id) } label: { Label("Same Route", systemImage: "arrow.triangle.2.circlepath") }.buttonStyle(TileStyle()) }
                    Button { model.modal = .share(id) } label: { Label("Share", systemImage: "square.and.arrow.up") }.buttonStyle(TileStyle())
                    Button { model.modal = .edit(id) } label: { Label("Edit", systemImage: "slider.horizontal.3") }.buttonStyle(TileStyle())
                }
                Remarks(run: run, digest: digest, splits: opened?.splits ?? [])
                if run.effort == nil { AskEffort(run: run) }
                if let opened {
                    if !opened.curve.samples.isEmpty { ChartCard(curve: opened.curve) }
                    if opened.laps.count > 1 { SplitsCard(title: "Laps", splits: opened.laps, opened: opened, byNumber: true) }
                    if !opened.splits.isEmpty { SplitsCard(title: "Splits", splits: opened.splits, opened: opened) }
                } else if digest.path.count > 1 { ProgressView().frame(maxWidth: .infinity, minHeight: 180).cardBox() }
                if !digest.rates.isEmpty { ZonesCard(times: Zone.times(digest.rates, highest: model.you.body.highest)) }
                if digest.path.count >= 10, !run.isLine { StretchesCard(run: id) }
                if let form = run.form, !form.isEmpty { FormCard(form: form) }
                BestsCard(id: id, digest: digest)
                LoadCard(id: id, run: run, digest: digest)
                if !run.note.isEmpty { VStack(alignment: .leading, spacing: 6) { CardTitle(title: "Note"); Text(run.note) }.cardBox() }
                Text(source(run)).font(.footnote).foregroundStyle(.secondary).padding(.top, 2)
            }
        }
        .task(id: model.run(id)?.pauses) {
            guard let run = model.run(id) else { return }
            let lib = model.library, unit = Show.unit
            opened = await Task.detached(priority: .userInitiated) { Opened(run, lib, unit: unit) }.value
            #if DEBUG
            if CommandLine.arguments.contains("--fly") { fly() }
            #endif
        }
        .onDisappear { model.finger = nil }
    }

    private func close() { model.finger = nil; model.card = nil }

    private func fly() {
        guard let opened, opened.track.points.count > 10 else { return }
        model.finger = nil
        let f = Flight(run: id, track: opened.track)
        withAnimation(.snappy) { model.flight = f }
        Task { try? await Task.sleep(for: .milliseconds(500)); f.play() }
    }

    private func numbers(_ run: Run, _ d: Digest) -> [Stat] {
        var out = [Stat(value: Show.distance(d.distance), name: "Distance", symbol: "point.topleft.down.to.point.bottomright.curvepath"), Stat(value: Show.clock(run.isRace ? d.elapsed : d.moving), name: run.isRace ? "Time" : "Moving", symbol: "stopwatch"), Stat(value: Show.pace(d.pace(race: run.isRace)), name: "Pace", symbol: "speedometer")]
        if d.up >= 5 { out.append(Stat(value: Show.height(d.up), name: "Climb", symbol: "arrow.up.right")) }
        if let r = d.averageRate { out.append(Stat(value: Show.rate(r), name: "Heart rate", symbol: "heart.fill", tint: .beating)) }
        if !run.isRace, d.elapsed - d.moving > 30 { out.append(Stat(value: Show.clock(d.elapsed - d.moving), name: "Stopped", symbol: "pause.circle")) }
        if d.flat > 0, d.flat / d.distance > 1.015 { out.append(Stat(value: Show.pace(d.flatPace), name: "On the flat", symbol: "equal.circle")) }
        return out
    }

    private func menu(_ run: Run) -> some View {
        Menu {
            Button(run.isRace ? "Not a Race" : "This Was a Race", systemImage: "flag.checkered") { var r = run; r.isRace.toggle(); model.change(r) }
            Button(run.countsForRecords ? "Leave Out of Records" : "Count for Records", systemImage: run.countsForRecords ? "trophy" : "trophy.fill") { var r = run; r.countsForRecords.toggle(); model.change(r); model.say(r.countsForRecords ? "Counts for records again" : "Left out of records and predictions") }
            if (model.digests[id]?.path.count ?? 0) > 1 { ShareLink(item: GPXFile(run: run, library: model.library), preview: SharePreview(run.name)) { Label("Export GPX", systemImage: "doc") } }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { asks = true }
        } label: { RoundLabel(name: "More", symbol: "ellipsis") }
        .confirmationDialog("Delete this run?", isPresented: $asks, titleVisibility: .visible) { Button("Delete", role: .destructive) { model.delete(run: id) } } message: { Text("You can undo it right after. It’s kept for 30 days.") }
    }

    private func source(_ run: Run) -> String {
        switch run.source {
        case .phone: "Recorded on this iPhone"
        case .watch: "Recorded on Apple Watch"
        case .health: "From Apple Health"
        case .strava: "From your Strava export"
        case .file: "From a file"
        case .sample: "Made up, to look around with"
        }
    }
}

/// What the numbers show, in a sentence each. Nothing at all when nothing stands out.
private struct Remarks: View {
    @Environment(AppModel.self) private var model
    var run: Run
    var digest: Digest
    var splits: [Split]

    var body: some View {
        let found = Story.remarks(past(run, digest), others: model.runs.compactMap { r in r.id == run.id ? nil : model.digests[r.id].map { past(r, $0) } }, route: Set(model.over.route(of: run.id)?.runs.filter { $0 != run.id } ?? []), highest: model.you.body.highest, splits: splits) { Show.gap($0) }
        if !found.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(found, id: \.self) { r in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: symbol(r.kind)).font(.subheadline.weight(.bold)).foregroundStyle(r.kind == .hard || r.kind == .easy ? Color.beating : .running).frame(width: 22)
                        Text(r.text).font(.body.weight(r.kind == .record ? .semibold : .regular)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .cardBox()
        }
    }

    private func past(_ r: Run, _ d: Digest) -> Story.Past { .init(run: r, digest: d, load: model.over.scores[r.id]?.load ?? 0) }
    private func symbol(_ k: Remark.Kind) -> String {
        switch k {
        case .record: "trophy.fill"
        case .route: "arrow.triangle.2.circlepath"
        case .pacing: "gauge.with.needle"
        case .hills: "mountain.2.fill"
        case .easy, .hard, .heat: "heart.fill"
        case .long: "arrow.left.and.right"
        }
    }
}

/// Asks how hard it felt, once, right where the answer is used.
struct AskEffort: View {
    @Environment(AppModel.self) private var model
    var run: Run
    @State private var value: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: "How hard did it feel?")
            EffortPicker(value: $value, tint: .running)
        }
        .cardBox()
        .onChange(of: value) { if let value { var r = run; r.effort = value; Task { try? await Task.sleep(for: .milliseconds(450)); withAnimation { model.change(r) } } } }
    }
}

struct EffortPicker: View {
    @Binding var value: Double?
    var tint: Color

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach(1...10, id: \.self) { n in
                    let on = value.map { Double(n) <= $0 } ?? false
                    Button { withAnimation(.snappy(duration: 0.2)) { value = Double(n) } } label: {
                        Text("\(n)").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(on ? Color.onFill : .primary)
                            .frame(maxWidth: .infinity, minHeight: 42).background(on ? AnyShapeStyle(tint.opacity(0.45 + Double(n) * 0.055)) : AnyShapeStyle(Color.well), in: .rect(cornerRadius: 9)).contentShape(.rect)
                    }
                    .buttonStyle(Press()).accessibilityLabel("\(n), \(Self.word(Double(n)))").accessibilityAddTraits(value == Double(n) ? .isSelected : [])
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            HStack { Text("Easy"); Spacer(); Text(value.map(Self.word) ?? "").fontWeight(.semibold).foregroundStyle(.primary); Spacer(); Text("All out") }.font(.footnote).foregroundStyle(.secondary)
        }
        .sensoryFeedback(.selection, trigger: value)
    }

    static func word(_ x: Double) -> String { ["Very easy", "Easy", "Comfortable", "A bit of work", "Working", "Hard", "Very hard", "Really hard", "Nearly everything", "Everything"][min(9, max(0, Int(x.rounded()) - 1))] }
}

struct ZonesCard: View {
    @Environment(AppModel.self) private var model
    /// Seconds in each zone.
    var times: [Zone: Double]
    var title = "Heart rate zones"

    var body: some View {
        let highest = model.you.body.highest, total = max(1, times.values.reduce(0, +)), most = max(1, times.values.max() ?? 1)
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: title, detail: model.you.measured ? nil : "Highest is a guess")
            ForEach(Zone.allCases.reversed(), id: \.self) { z in
                let t = times[z] ?? 0, low = Int((z.floor * highest).rounded()), next = Zone(rawValue: z.rawValue + 1).map { Int(($0.floor * highest).rounded()) - 1 }
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(z.name).font(.subheadline.weight(.semibold))
                        Text(z == .light ? "under \((next ?? 0) + 1)" : next.map { "\(low)–\($0)" } ?? "\(low)+").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .frame(width: 74, alignment: .leading)
                    Wipe { GeometryReader { b in Capsule().fill(z.color).frame(width: max(4, b.size.width * t / most)).frame(maxHeight: .infinity) } }.frame(height: 14)
                    Text("\(Int((t / total * 100).rounded()))%").font(.subheadline.weight(.semibold)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    Text(Show.clock(t)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().frame(width: 62, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .cardBox()
    }
}

private struct BestsCard: View {
    @Environment(AppModel.self) private var model
    var id: UUID
    var digest: Digest

    var body: some View {
        let best = digest.bests.filter { Show.metric ? ![.half800, .mile2, .mile10].contains($0.mark) : ![.k1, .k15, .k20, .k30].contains($0.mark) }
        if !best.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Button { model.modal = .records } label: { CardTitle(title: "Fastest in this run", opens: true).contentShape(.rect) }.buttonStyle(Press()).padding(.bottom, 8)
                ForEach(best, id: \.mark) { b in
                    let rank = model.over.rank(id, b.mark)
                    HStack {
                        Text(b.mark.name)
                        if let rank, rank <= 3, (model.over.records[b.mark]?.count ?? 0) >= 3 {
                            Text(rank == 1 ? "Best ever" : rank == 2 ? "2nd best" : "3rd best").font(.caption.weight(.bold)).foregroundStyle(Color.running).padding(.horizontal, 8).padding(.vertical, 3).background(Color.running.opacity(0.13), in: .capsule)
                        }
                        Spacer()
                        Text(Show.clock(b.time)).fontWeight(.semibold).monospacedDigit()
                        Text(Show.pace(b.time / b.mark.rawValue)).foregroundStyle(.secondary).monospacedDigit().frame(minWidth: 82, alignment: .trailing)
                    }
                    .font(.subheadline).padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
                if let most = best.compactMap(\.paused).max() { Text("Leaves out the \(Show.count(Int(most.rounded()), "second")) you paused.").font(.footnote).foregroundStyle(.secondary).padding(.top, 4) }
            }
            .cardBox()
        }
    }
}

private struct LoadCard: View {
    @Environment(AppModel.self) private var model
    var id: UUID
    var run: Run
    var digest: Digest

    var body: some View {
        if let s = model.over.scores[id] {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Load").font(.headline)
                    Spacer()
                    Amount(text: "\(Int(s.load.rounded()))", style: .title2)
                }
                Text(why(s.basis)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .cardBox()
        }
    }

    private func why(_ b: Load.Basis) -> String {
        let scale = "An hour as hard as you could hold for an hour is 100."
        return switch b {
        case .heart: "From your heart rate through the run (Banister’s method). \(scale)"
        case .feel: "From how hard it felt, \(Int(run.effort ?? 0)) out of 10, times \(Show.lasted(digest.moving)). \(scale)"
        case .pace: "A guess from your pace, since this run has no heart rate. Say how hard it felt for a better one. \(scale)"
        }
    }
}

extension Track {
    /// The stretches between presses of the lap button.
    func laps(at presses: [TimeInterval]) -> [Split] {
        guard !presses.isEmpty, let first = points.first, let last = points.last else { return [] }
        let edges = [first.time] + presses.filter { $0 > first.time && $0 < last.time }.sorted() + [last.time]
        func point(_ t: TimeInterval) -> Point { points[max(0, (points.firstIndex { $0.time >= t } ?? points.count - 1))] }
        return zip(edges, edges.dropFirst()).enumerated().compactMap { i, e in
            let a = point(e.0), b = point(e.1)
            return b.distance - a.distance > 10 ? Split(number: i + 1, from: a.distance, to: b.distance, moving: b.moving - a.moving, span: Span(e.0, e.1)) : nil
        }
    }
}

/// The controls while flying over a run.
struct FlightPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let f = model.flight {
            @Bindable var f = f
            VStack(spacing: 16) {
                HStack {
                    Button("Close", systemImage: "xmark") { f.stop(); withAnimation(.snappy) { model.flight = nil } }.buttonStyle(RoundStyle())
                    Spacer()
                    if let at = f.at {
                        StatStrip(stats: [Stat(value: Show.distance(at.distance), name: "Distance", symbol: "point.topleft.down.to.point.bottomright.curvepath")] + (model.run(f.run)?.isLine == true ? [] : [Stat(value: Show.clock(at.moving), name: "Time", symbol: "stopwatch"), Stat(value: at.altitude.map(Show.height) ?? "–", name: "Height", symbol: "mountain.2")])).fixedSize()
                    }
                    Spacer()
                }
                Slider(value: Binding(get: { f.part }, set: { f.pause(); f.seek($0) })).accessibilityLabel("Where in the run")
                HStack(spacing: 12) {
                    Button { f.isPlaying ? f.pause() : f.play() } label: { Label(f.isPlaying ? "Pause" : f.part >= 1 ? "Play Again" : "Play", systemImage: f.isPlaying ? "pause.fill" : f.part >= 1 ? "arrow.counterclockwise" : "play.fill") }.buttonStyle(WideStyle(filled: true)).contentTransition(.symbolEffect(.replace))
                    Button { f.speed = f.speed >= 4 ? 0.5 : f.speed * 2 } label: { Text(f.speed == 0.5 ? "½×" : "\(Int(f.speed))×").monospacedDigit() }.buttonStyle(WideStyle()).frame(width: 84).accessibilityLabel("Speed")
                }
            }
            .onDisappear { f.stop() }
        }
    }
}
