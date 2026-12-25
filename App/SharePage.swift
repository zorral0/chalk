import ChalkCore
import MapKit
import PhotosUI
import SwiftUI

/// A picture of a run to send to people. The first and last stretch stay off it unless you say otherwise, because that's where you live.
struct SharePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    let id: UUID
    @State private var look = Look.map
    @State private var hides = true
    @State private var map: Ground?
    /// Without a connection there's no map to draw on.
    @State private var isOffline = false
    @State private var photo: UIImage?
    @State private var item: PhotosPickerItem?
    @State private var made: Made?

    enum Look: Hashable { case map, plain, photo, clear }
    /// A map drawn once, with where the route falls on it.
    struct Ground { var image: UIImage; var points: [CGPoint] }
    struct Made: Transferable {
        var image: UIImage
        static var transferRepresentation: some TransferRepresentation { DataRepresentation(exportedContentType: .png) { $0.image.pngData() ?? Data() } }
    }
    private struct Need: Hashable { var look: Look; var hides: Bool; var photo: Bool; var map: Int }

    var body: some View {
        if let run = model.run(id), let d = model.digests[id] {
            let path = hides ? Self.trimmed(d.path) : d.path, hasPath = path.count > 1
            // A short run has nothing left to draw once both ends are hidden.
            let mapped = hasPath && !isOffline, look = !mapped && self.look == .map ? .plain : self.look
            Page(title: "Share") {
                Poster(run: run, digest: d, path: path, look: look, map: map, photo: photo)
                    .clipShape(.rect(cornerRadius: 22))
                    .background { if look == .clear { Checks().clipShape(.rect(cornerRadius: 22)) } }
                    .frame(maxWidth: 380)
                Pills(options: [mapped ? (.map, "Map") : nil, (.plain, "Plain"), (.photo, "Photo"), (.clear, "Sticker")].compactMap { $0 }, selection: Binding(get: { look }, set: { self.look = $0 }))
                if look == .photo { PhotosPicker(selection: $item, matching: .images) { Label(photo == nil ? "Choose a Photo" : "Choose Another Photo", systemImage: "photo") }.buttonStyle(WideStyle(filled: photo == nil)) }
                if d.path.count > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Hide where I start and finish", isOn: $hides)
                        Text(!hasPath ? "This run is too short to draw without them." : hides ? "The first and last \(Show.metric ? "200 m" : "650 ft") aren’t drawn." : "Anybody who sees this can tell where you set off from.").font(.footnote).foregroundStyle(.secondary)
                    }
                    .cardBox()
                }
                if look == .photo, photo == nil { EmptyView() } else if let made { ShareLink(item: made, preview: SharePreview(run.name, image: Image(uiImage: made.image))) { Label("Share Picture", systemImage: "square.and.arrow.up") }.buttonStyle(WideStyle(filled: true)) } else { Button {} label: { ProgressView() }.buttonStyle(WideStyle(filled: true)).disabled(true) }
                if hasPath, isOffline { Text("The map couldn’t load. Try again when you’re online.").font(.footnote).foregroundStyle(.secondary) }
                if look == .clear { Text("See-through, to lay over a story or a photo.").font(.footnote).foregroundStyle(.secondary) }
            }
            .task(id: hides) {
                guard path.count > 1 else { return }
                map = nil
                let drawn = await Self.ground(path)
                if !Task.isCancelled { map = drawn; isOffline = drawn == nil }
            }
            .task(id: Need(look: look, hides: hides, photo: photo != nil, map: map?.points.count ?? 0)) { draw(run, d, path, look) }
            .onChange(of: item) { Task { if let data = try? await item?.loadTransferable(type: Data.self), let i = UIImage(data: data)?.preparingThumbnail(of: Self.fitting(UIImage(data: data)?.size ?? .zero)) { photo = i; draw(run, d, path, look) } } }
        }
    }

    private func draw(_ run: Run, _ d: Digest, _ path: [Place], _ look: Look) {
        if look == .map, map == nil { made = nil; return }
        let r = ImageRenderer(content: Poster(run: run, digest: d, path: path, look: look, map: map, photo: photo).frame(width: 360, height: 450))
        r.scale = 3
        r.isOpaque = look != .clear
        made = r.uiImage.map(Made.init)
    }

    private static func fitting(_ s: CGSize) -> CGSize { let k = min(1, 1600 / max(1, max(s.width, s.height))); return CGSize(width: s.width * k, height: s.height * k) }

    /// Without its first and last 200 meters, and without any later part that comes back near either end.
    static func trimmed(_ path: [Place]) -> [Place] {
        guard let a = path.first, let z = path.last else { return [] }
        let kept = path.map { $0.meters(to: a) > 200 && $0.meters(to: z) > 200 }
        // The longest piece that's left, so nothing points back at the gap.
        var best = 0..<0, from: Int?
        for i in 0...kept.count {
            if i < kept.count, kept[i] { from = from ?? i } else if let f = from { if i - f > best.count { best = f..<i }; from = nil }
        }
        return Array(path[best])
    }

    private static func ground(_ path: [Place]) async -> Ground? {
        let o = MKMapSnapshotter.Options(), points = path.map { MKMapPoint(CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)) }
        guard let first = points.first else { return nil }
        var box = points.reduce(MKMapRect(origin: first, size: .init())) { $0.union(MKMapRect(origin: $1, size: .init())) }
        // The words cover the bottom, so the route sits in the upper part.
        let side = max(box.width / 0.8, box.height / 0.52, 600)
        box = MKMapRect(x: box.midX - side / 2, y: box.midY - side * 0.4, width: side, height: side * 1.25)
        o.mapRect = box
        o.size = CGSize(width: 360, height: 450)
        o.traitCollection = UITraitCollection { $0.userInterfaceStyle = .dark; $0.displayScale = 3 }
        let c = MKStandardMapConfiguration(emphasisStyle: .muted)
        c.pointOfInterestFilter = .excludingAll
        o.preferredConfiguration = c
        guard let s = try? await MKMapSnapshotter(options: o).start() else { return nil }
        return Ground(image: s.image, points: path.map { s.point(for: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)) })
    }

    private struct Checks: View {
        var body: some View {
            Canvas { c, size in
                c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.32)))
                for x in 0...Int(size.width / 12) { for y in 0...Int(size.height / 12) where (x + y) % 2 == 0 { c.fill(Path(CGRect(x: CGFloat(x) * 12, y: CGFloat(y) * 12, width: 12, height: 12)), with: .color(Color(white: 0.38))) } }
            }
        }
    }
}

/// The picture itself, always the same shape, so what you see is what gets sent.
private struct Poster: View {
    var run: Run
    var digest: Digest
    var path: [Place]
    var look: SharePage.Look
    var map: SharePage.Ground?
    var photo: UIImage?

    var body: some View {
        Color.clear.aspectRatio(0.8, contentMode: .fit)
            .overlay {
                GeometryReader { b in
                    let k = b.size.width / 360
                    ZStack(alignment: .bottomLeading) {
                        back(b.size)
                        if look == .map, let map {
                            Path { $0.addLines(map.points) }.stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round)).scaleEffect(k, anchor: .topLeading)
                            Path { $0.addLines(map.points) }.stroke(Color.runningOnDark, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)).scaleEffect(k, anchor: .topLeading)
                        } else if look != .map, path.count > 1 {
                            RouteShape(path: path).stroke(look == .plain ? Color.white : Color.runningOnDark, style: StrokeStyle(lineWidth: 5 * k, lineCap: .round, lineJoin: .round))
                                .shadow(color: look == .photo ? .black.opacity(0.4) : .clear, radius: 5)
                                .frame(width: 230 * k, height: 210 * k).position(x: b.size.width / 2, y: 155 * k)
                        }
                        words(k)
                    }
                }
            }
            .environment(\.colorScheme, .dark).dynamicTypeSize(.large)
    }

    @ViewBuilder private func back(_ size: CGSize) -> some View {
        switch look {
        case .map:
            if let map { Image(uiImage: map.image).resizable().scaledToFill().frame(width: size.width, height: size.height) } else { Color(white: 0.14).overlay { ProgressView().tint(.white) } }
            shade
        case .plain: Color.poster
        case .photo:
            if let photo { Image(uiImage: photo).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped() } else { Color(white: 0.2) }
            shade
        case .clear: Color.clear
        }
    }

    private var shade: some View { LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: .black.opacity(0.82), location: 1)], startPoint: .top, endPoint: .bottom) }

    private func words(_ k: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2 * k) {
            Text(run.name).font(.system(size: 19 * k, weight: .bold)).lineLimit(1)
            Text(run.start.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.system(size: 13 * k, weight: .medium)).opacity(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 5 * k) {
                Text(Show.number(digest.distance / Show.unit, 2)).font(.system(size: 62 * k, weight: .heavy)).monospacedDigit()
                Text(Show.unitName).font(.system(size: 22 * k, weight: .bold))
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 22 * k) {
                small(Show.clock(run.isRace ? digest.elapsed : digest.moving), "Time", k)
                small(Show.pace(digest.pace(race: run.isRace)), "Pace", k)
                if digest.up >= 10 { small(Show.height(digest.up), "Climb", k) } else if let h = digest.averageRate { small("\(Int(h.rounded()))", "Heart rate", k) }
            }
        }
        .foregroundStyle(.white).shadow(color: look == .clear ? .black.opacity(0.55) : .clear, radius: 4, y: 1).padding(22 * k)
        // Apple's name stays readable under the map.
        .padding(.bottom, look == .map ? 12 * k : 0)
    }

    private func small(_ v: String, _ n: String, _ k: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) { Text(v).font(.system(size: 20 * k, weight: .bold)).monospacedDigit(); Text(n).font(.system(size: 12 * k, weight: .medium)).opacity(0.75) }.lineLimit(1)
    }
}

private extension Color {
    // A picture looks the same whatever the phone is set to.
    static let runningOnDark = Color(red: 0.263, green: 0.827, blue: 0.573)
    static let poster = Color(red: 0.035, green: 0.34, blue: 0.215)
}
