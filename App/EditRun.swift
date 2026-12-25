import ChalkCore
import SwiftUI
import UniformTypeIdentifiers

/// A run as a GPX file, only written when it's really being shared.
struct GPXFile: Transferable {
    var run: Run
    var library: Library
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType("com.topografix.gpx") ?? .xml) { f in
            let url = URL.temporaryDirectory.appending(path: "\(f.run.name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")).gpx")
            try GPX.write(f.run, fixes: f.library.fixes(f.run.id), beats: f.library.beats(f.run.id)).write(to: url)
            return SentTransferredFile(url)
        }
    }
}

struct EditRunPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var run: Run?
    @State private var track: Track?
    @State private var from = 0.0
    @State private var to = 1.0
    @State private var isCutting = false

    var body: some View {
        Page(title: "Edit Run", close: { save(); dismiss() }) {
            if let r = run, let digest = model.digests[id] {
                let run = Binding(get: { self.run ?? r }, set: { self.run = $0 })
                VStack(spacing: 0) {
                    TextField("Name", text: run.name).font(.headline).frame(minHeight: 50)
                    Divider()
                    TextField("How did it go?", text: run.note, axis: .vertical).lineLimit(2...8).padding(.vertical, 12)
                }
                .padding(.horizontal, 16).background(Color.card, in: .rect(cornerRadius: 22))
                VStack(alignment: .leading, spacing: 12) { CardTitle(title: "How hard did it feel?", detail: r.effort == nil ? nil : "Tap again to clear"); EffortPicker(value: Binding(get: { r.effort }, set: { run.wrappedValue.effort = $0 == r.effort ? nil : $0 }), tint: .running) }.cardBox()
                VStack(spacing: 4) {
                    HStack { Text("Shoes"); Spacer(); Picker("Shoes", selection: run.shoe) { Text("None").tag(UUID?.none); ForEach(model.you.shoes.filter { !$0.retired || $0.id == r.shoe }) { Text($0.name).tag(UUID?.some($0.id)) } }.labelsHidden() }.frame(minHeight: 44)
                    Divider(); Toggle("This was a race", isOn: run.isRace).frame(minHeight: 44)
                    Divider(); Toggle("Counts for records", isOn: run.countsForRecords).frame(minHeight: 44)
                }
                .cardBox()
                if digest.path.count < 2, let told = r.told {
                    VStack(alignment: .leading, spacing: 8) {
                        CardTitle(title: "Distance", detail: Show.distance(told.distance))
                        Stepper("Change it to what the treadmill said", value: Binding(get: { told.distance / Show.unit }, set: { run.wrappedValue.told?.distance = $0 * Show.unit }), in: 0...200, step: 0.05).font(.subheadline)
                    }
                    .cardBox()
                }
                if !r.isLine, let track, track.distance > 300 { cut(track, digest) }
            }
        }
        .task { if run == nil { run = model.run(id); let lib = model.library; if let r = run { track = await Task.detached { lib.track(r) }.value } } }
        .onDisappear(perform: save)
    }

    private func cut(_ track: Track, _ digest: Digest) -> some View {
        let a = from * track.distance, b = to * track.distance, path = digest.path, n = Double(max(1, path.count - 1))
        return VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: "Cut the ends off", detail: from > 0 || to < 1 ? Show.distance(b - a) : nil)
            HStack(spacing: 16) {
                ZStack {
                    RouteShape(path: path).stroke(Color.primary.opacity(0.15), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    RouteShape(path: path).trim(from: 0, to: 1).stroke(Color.clear)
                    RoutePart(path: path, from: from * n, to: to * n).stroke(Color.running, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                }
                .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Start").font(.footnote).foregroundStyle(.secondary); Slider(value: $from, in: 0...0.9) { Text("Start") }.onChange(of: from) { if from > to - 0.05 { from = to - 0.05 } }
                    Text("End").font(.footnote).foregroundStyle(.secondary); Slider(value: $to, in: 0.1...1) { Text("End") }.onChange(of: to) { if to < from + 0.05 { to = from + 0.05 } }
                }
            }
            if from > 0 || to < 1 { Button { trim(track, a, b) } label: { if isCutting { ProgressView() } else { Text("Keep This Part") } }.buttonStyle(WideStyle(filled: true)).disabled(isCutting) }
            if model.library.hasFirst(id) { Button("Put Back the Whole Run") { whole() }.buttonStyle(WideStyle()).disabled(isCutting) }
            Text("For a drive home that got recorded, or to leave out where you live. The whole run is kept, so it can always go back.").font(.footnote).foregroundStyle(.secondary)
        }
        .cardBox()
    }

    private func save() {
        guard let run, let old = model.run(id), run != old else { return }
        model.change(run)
    }

    private func trim(_ track: Track, _ a: Double, _ b: Double) {
        guard var r = run, let start = track.time(at: a), let end = track.time(at: b) else { return }
        isCutting = true
        let lib = model.library, id = id
        r.start = Date(timeIntervalSince1970: from > 0 ? start : r.start.timeIntervalSince1970)
        r.pauses = r.pauses.filter { $0.end > start && $0.start < end }
        r.laps = r.laps.filter { $0 > start && $0 < end }
        r.told = nil
        let new = r
        Task {
            let (f, h) = await Task.detached { () -> ([Fix], [Beat]) in try? lib.keepFirst(id); return (lib.fixes(id).filter { $0.time >= start && $0.time <= end }, lib.beats(id).filter { $0.time >= start && $0.time <= end }) }.value
            if f.count > 10, lib.hasFirst(id) { await model.rewrite(new, fixes: f, beats: h); run = new; self.track = await Task.detached { lib.track(new) }.value; (from, to) = (0, 1); model.say("Cut. The whole run is kept.") }
            isCutting = false
        }
    }

    private func whole() {
        guard var r = run else { return }
        isCutting = true
        let lib = model.library, id = id
        Task {
            if let first = await Task.detached(operation: { lib.first(id) }).value {
                (r.start, r.pauses, r.laps, r.told) = (first.run.start, first.run.pauses, first.run.laps, first.run.told)
                let new = r
                await model.rewrite(new, fixes: first.fixes, beats: first.beats)
                lib.dropFirst(id)
                run = new
                track = await Task.detached { lib.track(new) }.value
                model.say("The whole run is back")
            }
            isCutting = false
        }
    }
}

/// The part of a route between two of its points.
struct RoutePart: Shape {
    var path: [Place]; var from, to: Double
    func path(in rect: CGRect) -> Path {
        // Drawn by the whole route's own scale, so it lies exactly on top.
        let whole = RouteShape(path: path).path(in: rect)
        var points: [CGPoint] = []
        whole.forEach { e in switch e { case .move(let p), .line(let p): points.append(p); default: break } }
        guard points.count > 1 else { return Path() }
        let a = max(0, Int(from.rounded())), b = min(points.count - 1, max(a + 1, Int(to.rounded())))
        return Path { $0.addLines(Array(points[a...b])) }
    }
}
