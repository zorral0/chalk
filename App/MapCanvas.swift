import ChalkCore
import MapKit
import SwiftUI

extension Place {
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

/// One line on the map.
struct MapLine: Equatable {
    var id: String
    var path: [Place]
    var color: UIColor = UIColor(Color.running)
    /// Colors along the way, evenly spread, when the line shows something such as pace.
    var shades: [UIColor] = []
    var width: CGFloat = 5
    /// A light edge, so it stands out from the streets.
    var cased = true
    var dashed = false
}

/// Moves the map from outside it, and says which way it's turned.
@MainActor @Observable final class MapHand {
    @ObservationIgnored weak var map: MKMapView?
    var heading = 0.0
    /// Moved by hand since it was last framed.
    var roamed = false
    var recenter = 0
    var isFlat = true

    func tilt() {
        guard let map, let camera = map.camera.copy() as? MKMapCamera else { return }
        camera.pitch = isFlat ? 58 : 0
        map.setCamera(camera, animated: true)
        isFlat.toggle()
    }
    func faceNorth() {
        guard let map, let camera = map.camera.copy() as? MKMapCamera else { return }
        camera.heading = 0
        map.setCamera(camera, animated: true)
    }
}

struct MapCanvas: UIViewRepresentable {
    var lines: [MapLine]
    /// Every run at once, drawn so the streets you use most come out strongest.
    var web: [[Place]] = []
    /// What should be in view. It moves when `frame` changes, and leaves you alone otherwise.
    var fit: [Place]
    var frame: AnyHashable
    /// How much of the bottom is under a sheet.
    var inset: CGFloat
    var dot: Place?
    var ends: [Place] = []
    var you = false
    var photo = false
    let hand: MapHand
    var flight: Flight?
    var onTap: ((Place) -> Void)?
    @Environment(\.colorScheme) private var scheme

    func makeCoordinator() -> Keeper { Keeper(hand) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsCompass = false
        map.isRotateEnabled = true
        map.preferredConfiguration = look
        map.pointOfInterestFilter = .excludingAll
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Keeper.tapped))
        tap.delegate = context.coordinator
        map.addGestureRecognizer(tap)
        hand.map = map
        return map
    }

    private var look: MKMapConfiguration {
        if photo { let c = MKHybridMapConfiguration(elevationStyle: .realistic); c.pointOfInterestFilter = .excludingAll; return c }
        let c = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
        c.pointOfInterestFilter = .excludingAll
        return c
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let k = context.coordinator
        k.onTap = onTap
        if k.photo != photo { k.photo = photo; map.preferredConfiguration = look }
        if map.showsUserLocation != you { map.showsUserLocation = you }
        k.draw(lines, web, bright: photo || scheme == .dark, on: map)
        if k.flight !== flight { k.flight?.map = nil; k.flight = flight; flight?.map = map; flight?.keeper = k }
        k.mark(dot, ends, on: map)
        k.frame(fit, frame, recenter: hand.recenter, inset: inset, on: map)
    }

    @MainActor final class Keeper: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        let hand: MapHand
        var photo = false
        var onTap: ((Place) -> Void)?
        weak var flight: Flight?
        private var drawn: [MapLine] = []
        private var overlays: [String: [MKOverlay]] = [:]
        private var webbed: Web?
        private var webCount = -1
        private var webBright = false
        private var looks: [ObjectIdentifier: (color: UIColor, shades: [UIColor], width: CGFloat, dashed: Bool)] = [:]
        private var framed: AnyHashable?
        private var recentered = 0
        private var insetUsed: CGFloat = -1
        private var settle: Task<Void, Never>?
        private let dot = Spot(.dot), start = Spot(.start), finish = Spot(.finish)

        init(_ hand: MapHand) { self.hand = hand }

        // MARK: Lines

        func draw(_ lines: [MapLine], _ web: [[Place]], bright: Bool, on map: MKMapView) {
            if web.count != webCount || (web.isEmpty != (webbed == nil)) || bright != webBright {
                (webCount, webBright) = (web.count, bright)
                if let webbed { map.removeOverlay(webbed) }
                webbed = web.isEmpty ? nil : Web(web, bright: bright)
                if let webbed { map.insertOverlay(webbed, at: 0, level: .aboveRoads) }
            }
            guard lines != drawn else { return }
            let wanted = Dictionary(uniqueKeysWithValues: lines.map { ($0.id, $0) })
            for old in drawn where wanted[old.id] != old { for o in overlays[old.id] ?? [] { looks[ObjectIdentifier(o)] = nil; map.removeOverlay(o) }; overlays[old.id] = nil }
            for line in lines where overlays[line.id] == nil && line.path.count > 1 {
                let points = line.path.map(\.coordinate)
                var made: [MKOverlay] = []
                if line.cased {
                    let edge = MKPolyline(coordinates: points, count: points.count)
                    looks[ObjectIdentifier(edge)] = (.white, [], line.width + 3.5, false)
                    made.append(edge)
                }
                let main = MKPolyline(coordinates: points, count: points.count)
                looks[ObjectIdentifier(main)] = (line.color, line.shades, line.width, line.dashed)
                made.append(main)
                overlays[line.id] = made
                map.addOverlays(made, level: line.id == "flight" ? .aboveLabels : .aboveRoads)
            }
            drawn = lines
        }

        func mapView(_ map: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let web = overlay as? Web { return WebRenderer(web: web) }
            guard let line = overlay as? MKPolyline, let look = looks[ObjectIdentifier(line)] else { return MKOverlayRenderer(overlay: overlay) }
            let r: MKPolylineRenderer
            if look.shades.count > 1 {
                let g = MKGradientPolylineRenderer(polyline: line)
                g.setColors(look.shades, locations: look.shades.indices.map { CGFloat($0) / CGFloat(look.shades.count - 1) })
                r = g
            } else { r = MKPolylineRenderer(polyline: line); r.strokeColor = look.color }
            r.lineWidth = look.width
            r.lineCap = .round; r.lineJoin = .round
            if look.dashed { r.lineDashPattern = [2, 9] }
            return r
        }

        /// Uncovers the route as a flight goes along it.
        func reveal(_ part: Double) {
            guard let map = hand.map else { return }
            for o in overlays["flight"] ?? [] { if let r = map.renderer(for: o) as? MKPolylineRenderer { r.strokeEnd = part; r.setNeedsDisplay() } }
        }

        // MARK: Marks

        func mark(_ at: Place?, _ ends: [Place], on map: MKMapView) {
            if flight == nil { set(dot, at, on: map) }
            set(start, ends.first, on: map)
            set(finish, ends.count > 1 && ends[0].meters(to: ends[ends.count - 1]) > 40 ? ends.last : nil, on: map)
        }
        func moveDot(_ at: Place) { if let map = hand.map { set(dot, at, on: map) } }
        private func set(_ spot: Spot, _ at: Place?, on map: MKMapView) {
            if let at {
                if spot.coordinate.latitude != at.latitude || spot.coordinate.longitude != at.longitude { spot.coordinate = at.coordinate }
                if !spot.on { spot.on = true; map.addAnnotation(spot) }
            } else if spot.on { spot.on = false; map.removeAnnotation(spot) }
        }

        func mapView(_ map: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let spot = annotation as? Spot else { return nil }
            let v = MKAnnotationView(annotation: spot, reuseIdentifier: nil)
            let size: CGFloat = spot.kind == .dot ? 20 : 15
            v.frame = CGRect(x: 0, y: 0, width: size, height: size)
            v.layer.cornerRadius = spot.kind == .finish ? 4 : size / 2
            v.backgroundColor = spot.kind == .dot ? UIColor(Color.running) : .white
            v.layer.borderWidth = spot.kind == .dot ? 3 : 3.5
            v.layer.borderColor = spot.kind == .dot ? UIColor.white.cgColor : UIColor(Color(hex: spot.kind == .start ? 0x0B6E46 : 0x15211B)).cgColor
            v.layer.shadowOpacity = 0.25; v.layer.shadowRadius = 3; v.layer.shadowOffset = CGSize(width: 0, height: 1)
            v.zPriority = spot.kind == .dot ? .max : .defaultUnselected
            v.isAccessibilityElement = false
            return v
        }

        // MARK: What's in view

        func frame(_ fit: [Place], _ key: AnyHashable, recenter: Int, inset: CGFloat, on map: MKMapView) {
            guard flight == nil else { return }
            let new = key != framed || recenter != recentered
            guard new || (abs(inset - insetUsed) > 1 && !hand.roamed) else { return }
            if new { hand.roamed = false }
            let first = framed == nil
            (framed, recentered, insetUsed) = (key, recenter, inset)
            guard !fit.isEmpty else { return }
            settle?.cancel()
            // A sheet on the move changes this many times a second, so wait for it to rest.
            settle = Task { [weak self, weak map] in
                if !first { try? await Task.sleep(for: .milliseconds(new ? 60 : 160)) }
                guard !Task.isCancelled, let self, let map, map.bounds.height > 0 else { return }
                let points = fit.map { MKMapPoint($0.coordinate) }
                var box = points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: .init(width: 0, height: 0))) }
                let least = MKMapPointsPerMeterAtLatitude(fit[0].latitude) * 500
                box = box.insetBy(dx: min(0, (box.width - least) / 2), dy: min(0, (box.height - least) / 2))
                let low = min(insetUsed, map.bounds.height * 0.72)
                map.setVisibleMapRect(box, edgePadding: UIEdgeInsets(top: map.safeAreaInsets.top + 36, left: 44, bottom: low + 44, right: 70), animated: !first)
                hand.isFlat = true
            }
        }

        func mapView(_ map: MKMapView, regionWillChangeAnimated animated: Bool) {
            let byHand = map.subviews.first?.gestureRecognizers?.contains { $0.state == .began || $0.state == .changed || $0.state == .ended } ?? false
            if byHand { hand.roamed = true; flight?.follows = false }
        }
        func mapViewDidChangeVisibleRegion(_ map: MKMapView) {
            if abs(hand.heading - map.camera.heading) > 0.5 { hand.heading = map.camera.heading }
            let flat = map.camera.pitch < 8
            if hand.isFlat != flat { hand.isFlat = flat }
        }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let map = g.view as? MKMapView, let onTap else { return }
            let c = map.convert(g.location(in: map), toCoordinateFrom: map)
            onTap(Place(c.latitude, c.longitude))
        }
        nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

private final class Spot: NSObject, MKAnnotation {
    enum Kind { case dot, start, finish }
    let kind: Kind
    var on = false
    @objc dynamic var coordinate = CLLocationCoordinate2D()
    init(_ kind: Kind) { self.kind = kind }
}

/// Every run you've done, as one thing to draw.
private final class Web: NSObject, MKOverlay {
    let paths: [(points: [MKMapPoint], box: MKMapRect)]
    /// For a dark map or a photo.
    let bright: Bool
    let boundingMapRect: MKMapRect
    var coordinate: CLLocationCoordinate2D { MKMapPoint(x: boundingMapRect.midX, y: boundingMapRect.midY).coordinate }

    init(_ web: [[Place]], bright: Bool) {
        self.bright = bright
        paths = web.map { p in
            let points = p.map { MKMapPoint($0.coordinate) }
            return (points, points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: .init(width: 1, height: 1))) })
        }
        boundingMapRect = paths.reduce(MKMapRect.null) { $0.union($1.box) }.insetBy(dx: -4000, dy: -4000)
    }
}

private final class WebRenderer: MKOverlayRenderer {
    let web: Web
    init(web: Web) { self.web = web; super.init(overlay: web) }

    override func draw(_ rect: MKMapRect, zoomScale: MKZoomScale, in c: CGContext) {
        // Never thinner than this on screen, so the lines don't fade away from far off.
        let width = 3.2 / zoomScale, near = rect.insetBy(dx: -Double(width) * 2, dy: -Double(width) * 2)
        c.setLineCap(.round); c.setLineJoin(.round); c.setLineWidth(width)
        c.setStrokeColor(UIColor(Color.running).resolvedColor(with: UITraitCollection(userInterfaceStyle: web.bright ? .dark : .light)).withAlphaComponent(max(web.bright ? 0.34 : 0.3, 0.95 - CGFloat(web.paths.count) * 0.03)).cgColor)
        for p in web.paths where p.box.intersects(near) && p.points.count > 1 {
            // One path at a time, so where they lie on top of each other the color builds up.
            c.addLines(between: p.points.map { point(for: $0) })
            c.strokePath()
        }
    }
}

/// Flies along a run in 3D.
@MainActor @Observable final class Flight {
    let run: UUID
    private(set) var part = 0.0
    private(set) var isPlaying = false
    var speed = 1.0
    /// Off while you look around by hand.
    var follows = true { didSet { if follows, !oldValue { eased = nil } } }
    let track: Track
    @ObservationIgnored weak var map: MKMapView?
    @ObservationIgnored weak var keeper: MapCanvas.Keeper?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var eased: (lat: Double, lon: Double, heading: Double)?
    @ObservationIgnored private var drawn = 0.0
    /// Points an even distance apart, so the camera moves steadily however the runner did.
    @ObservationIgnored private let even: [Track.Point]
    let length: TimeInterval

    init(run: UUID, track: Track) {
        self.run = run
        self.track = track
        let step = max(4, track.distance / 1500)
        var out: [Track.Point] = [], next = 0.0
        for p in track.points where p.distance >= next { out.append(p); next = p.distance + step }
        even = out
        path = out.map { Place($0.latitude, $0.longitude) }
        var far = [0.0]
        for (a, b) in zip(path, path.dropFirst()) { far.append(far[far.count - 1] + a.meters(to: b)) }
        let whole = max(1, far[far.count - 1])
        along = far.map { $0 / whole }
        // Long runs go faster, because nobody watches for more than a minute.
        length = min(55, 14 + track.distance / 1000 * 3)
    }

    /// What the line is drawn through, so its tip is exactly where the dot is.
    @ObservationIgnored let path: [Place]
    /// How far along the drawn line each of its points is, from 0 to 1.
    @ObservationIgnored private let along: [Double]

    var at: Track.Point? { even.isEmpty ? nil : even[min(even.count - 1, Int(part * Double(even.count - 1)))] }

    func play() {
        if part >= 1 { part = 0; eased = nil }
        isPlaying = true
        follows = true
        guard link == nil else { return }
        last = 0
        let l = CADisplayLink(target: Beat(self), selector: #selector(Beat.tick))
        l.add(to: .main, forMode: .common)
        link = l
    }
    func pause() { isPlaying = false; link?.invalidate(); link = nil }
    func stop() { pause(); keeper?.reveal(1) }
    func seek(_ to: Double) { part = min(1, max(0, to)); drawn = -1; show(0.5) }

    fileprivate func tick(_ now: CFTimeInterval) {
        defer { last = now }
        guard isPlaying, last > 0 else { return }
        let time = min(0.1, now - last)
        part = min(1, part + time / length * speed)
        show(time)
        if part >= 1 { pause() }
    }

    private func show(_ time: Double) {
        guard even.count > 2 else { return }
        let x = part * Double(even.count - 1), i = min(even.count - 2, Int(x)), f = x - Double(i), a = even[i], b = even[i + 1]
        let lat = a.latitude + (b.latitude - a.latitude) * f, lon = a.longitude + (b.longitude - a.longitude) * f
        keeper?.moveDot(Place(lat, lon))
        if abs(part - drawn) > 0.001 || part >= 1 { drawn = part; keeper?.reveal(along[i] + (along[i + 1] - along[i]) * f) }
        guard follows, let map else { return }
        // Looks well ahead, so it leans into a bend instead of twitching at every step.
        let ahead = even[min(even.count - 1, i + max(6, Int(260 / max(1, track.distance / Double(even.count)))))]
        let want = Self.heading(lat, lon, ahead.latitude, ahead.longitude)
        guard var e = eased else {
            eased = (lat, lon, want)
            map.setCamera(MKMapCamera(lookingAtCenter: .init(latitude: lat, longitude: lon), fromDistance: 1100, pitch: 62, heading: want), animated: false)
            return
        }
        let near = 1 - exp(-time * 3.2), turn = 1 - exp(-time * 0.9 * max(1, speed))
        e.lat += (lat - e.lat) * near; e.lon += (lon - e.lon) * near
        e.heading += ((want - e.heading + 540).truncatingRemainder(dividingBy: 360) - 180) * turn
        eased = e
        map.camera = MKMapCamera(lookingAtCenter: .init(latitude: e.lat, longitude: e.lon), fromDistance: 1100, pitch: 62, heading: e.heading)
    }

    private static func heading(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        let r = Double.pi / 180, y = sin((d - b) * r) * cos(c * r), x = cos(a * r) * sin(c * r) - sin(a * r) * cos(c * r) * cos((d - b) * r)
        return (atan2(y, x) / r + 360).truncatingRemainder(dividingBy: 360)
    }

    /// A display link holds on to what it calls, so it gets this instead of the flight.
    private final class Beat: NSObject {
        weak var flight: Flight?
        init(_ f: Flight) { flight = f }
        @MainActor @objc func tick(_ l: CADisplayLink) { if let flight { flight.tick(l.targetTimestamp) } else { l.invalidate() } }
    }
}
