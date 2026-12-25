import ChalkCore
import MapKit
import SwiftUI

// The pages you turn through while you run. Each one is drawn from a RunFace and nothing else.

/// Up to six numbers. The first one is the biggest.
struct NumbersPage: View {
    var face: RunFace
    var fields: [Field]

    var body: some View {
        Fit { k in
            let rest = Array(fields.dropFirst())
            VStack(alignment: .leading, spacing: 0) {
                if let first = fields.first { row(first, rest.isEmpty ? 64 * k : rest.count < 4 ? 50 * k : 44 * k, main: true) }
                if rest.count < 4 {
                    ForEach(Array(rest.enumerated()), id: \.offset) { _, f in Spacer(minLength: 0); row(f, (rest.count < 3 ? 40 : 34) * k) }
                } else {
                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 3 * k) {
                        ForEach(Array(stride(from: 0, to: rest.count, by: 2)), id: \.self) { i in
                            GridRow { ForEach(Array(rest[i..<min(i + 2, rest.count)].enumerated()), id: \.offset) { _, f in cell(f, rest.count > 4 ? 23 * k : 26 * k) } }
                        }
                    }
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func tint(_ f: Field, _ main: Bool) -> Color {
        if f == .lead { return (face.lead?.seconds ?? 0) >= 0 ? .running : .white }
        return main ? .running : .white
    }

    private func label(_ f: Field) -> String { f == .lead && (face.lead?.seconds ?? 0) < 0 ? "Behind" : f.label }

    private func row(_ f: Field, _ size: CGFloat, main: Bool = false) -> some View {
        let n = face.figure(f)
        return HStack(alignment: .center, spacing: 4) {
            if f.group == .heart, f != .zoneTime { Image(systemName: "heart.fill").font(.system(size: size * 0.42)).foregroundStyle(Color.beating) }
            Figure(n?.value ?? "–", n?.unit ?? "", size: size, tint: tint(f, main))
            Spacer(minLength: 2)
            Text(label(f)).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).multilineTextAlignment(.trailing).lineSpacing(-2).lineLimit(2).fixedSize()
        }
        .frame(height: size * 1.02)
        .accessibilityElement(children: .ignore).accessibilityLabel(f.name).accessibilityValue(n.map { "\($0.value) \($0.unit)" } ?? "Not known yet")
    }

    private func cell(_ f: Field, _ size: CGFloat) -> some View {
        let n = face.figure(f)
        return VStack(alignment: .leading, spacing: -2) {
            Figure(n?.value ?? "–", n?.unit ?? "", size: size, tint: tint(f, false))
            Text(label(f).replacingOccurrences(of: "\n", with: " ")).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore).accessibilityLabel(f.name).accessibilityValue(n.map { "\($0.value) \($0.unit)" } ?? "Not known yet")
    }
}

/// Heart rate now, and how long you've spent in each zone.
struct HeartPage: View {
    var face: RunFace

    var body: some View {
        Fit { k in
            let zone = face.board.zone
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill").font(.system(size: 20 * k)).foregroundStyle(Color.beating)
                    Figure(face.rate.map { "\(Int($0.rounded()))" } ?? "–", size: 42 * k).fixedSize()
                    Spacer(minLength: 2)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(zone?.name ?? "").font(.system(size: 17 * k, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(face.board.averageRate.map { "Avg \(Int($0.rounded()))" } ?? "No reading yet").font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .frame(height: 44 * k)
                Spacer(minLength: 2)
                ZoneBars(zones: face.board.zones, here: zone, k: k)
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// How long you've spent in each zone, the hardest on top.
struct ZoneBars: View {
    var zones: [Double]
    var here: Zone?
    var k: CGFloat = 1

    var body: some View {
        let most = max(60, zones.max() ?? 0)
        VStack(spacing: 3 * k) {
            ForEach(Zone.allCases.reversed(), id: \.self) { z in
                let time = zones[z.rawValue], isHere = z == here
                HStack(spacing: 6) {
                    Text(z.name).font(.system(size: 13 * k, weight: isHere ? .bold : .medium)).foregroundStyle(isHere ? .white : .secondary).frame(width: 47 * k, alignment: .leading).lineLimit(1).minimumScaleFactor(0.8)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.well)
                            if time > 0 { Capsule().fill(z.color).frame(width: max(g.size.height, g.size.width * time / most)) }
                        }
                    }
                    .frame(height: 11 * k)
                    Text(Show.clock(time)).font(.system(size: 13 * k, weight: .semibold)).monospacedDigit().foregroundStyle(isHere ? .white : .secondary).frame(width: 42 * k, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(height: 16 * k)
            }
        }
    }
}

/// Kilometers, laps, or anything else that comes one after another. The longer the bar, the faster it was.
struct BarsPage: View {
    struct Bar: Identifiable { var id: Int; var pace: Double?; var detail: String; var isNow = false }
    var title: String
    var bars: [Bar]
    var empty: String

    /// - Parameter every: meters in each one.
    static func bars(_ splits: [TimeInterval], every: Double) -> [Bar] { splits.enumerated().map { Bar(id: $0.offset + 1, pace: $0.element / every, detail: every == Show.unit ? "" : Show.clock($0.element)) } }
    static func bars(_ laps: [Board.Lap]) -> [Bar] { laps.map { Bar(id: $0.number, pace: $0.distance > 40 ? $0.pace : nil, detail: "\(Show.clock($0.time.rounded(.down))) · \(Show.short($0.distance))") } }

    static func splits(_ face: RunFace) -> BarsPage {
        let whole = face.splitEvery == Show.unit, done = bars(face.splits, every: face.splitEvery)
        return BarsPage(title: whole ? (Show.metric ? "Kilometers" : "Miles") : "Splits", bars: done + [Bar(id: done.count + 1, pace: face.hereDistance > 40 ? face.hereTime / face.hereDistance : nil, detail: Show.number(face.hereDistance / Show.unit, 2), isNow: true)],
                        empty: "Each one shows up here as you finish it.")
    }

    static func laps(_ face: RunFace) -> BarsPage {
        var now = bars([face.lap])
        now[0].isNow = true
        return BarsPage(title: "Laps", bars: bars(face.board.laps) + now, empty: "Tap the screen twice to start a new lap.")
    }

    var body: some View {
        Fit { k in
            VStack(alignment: .leading, spacing: 4 * k) {
                Text(title).font(.system(size: 14 * k, weight: .semibold)).foregroundStyle(.secondary)
                BarList(bars: Array(bars.suffix(bars.contains { $0.detail.contains("·") } ? 3 : 4).reversed()), k: k)
                if bars.count < 2 { Text(empty).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 2) }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The rows of bars on their own, for a page or a summary.
struct BarList: View {
    var bars: [BarsPage.Bar]
    var k: CGFloat = 1

    var body: some View {
        let paces = bars.compactMap(\.pace), quick = paces.min() ?? 1, slow = paces.max() ?? 1
        VStack(spacing: 4 * k) {
            ForEach(bars) { b in
                let isTall = b.detail.contains("·"), least = isTall ? 0.68 : 0.5, part = b.pace.map { slow > quick ? least + (1 - least) * (slow - $0) / (slow - quick) : 1 } ?? 0
                HStack(spacing: 6) {
                    Text("\(b.id)").font(.system(size: 15 * k, weight: .bold)).monospacedDigit().foregroundStyle(b.isNow ? Color.running : .secondary).frame(minWidth: 18, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(b.pace.map(Show.paceOnly) ?? "–:––").font(.system(size: 19 * k, weight: .bold)).monospacedDigit()
                            Spacer(minLength: 0)
                            if !isTall { Text(b.detail).font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary) }
                        }
                        if isTall { Text(b.detail).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
                    }
                    .padding(.horizontal, 7).padding(.vertical, 2 * k).frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .leading) { GeometryReader { g in RoundedRectangle(cornerRadius: 7).fill(Color.running.opacity(b.isNow ? 0.18 : 0.38)).frame(width: g.size.width * part) } }
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(b.id)\(b.isNow ? ", now" : ""), \(b.pace.map(Show.pace) ?? "no pace yet"), \(b.detail)")
            }
        }
    }
}

/// The ground you've covered, seen from the side.
struct HillsPage: View {
    var face: RunFace

    var body: some View {
        Fit { k in
            VStack(alignment: .leading, spacing: 4 * k) {
                HStack(alignment: .top) { number(.climb, 32 * k); Spacer(minLength: 4); number(.slope, 32 * k) }
                Hills(dots: face.board.heights).frame(maxWidth: .infinity, maxHeight: .infinity).overlay {
                    if face.board.heights.count < 3 { Text("Your hills show up here as you run.").font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                }
                HStack(alignment: .top) { number(.height, 20 * k); Spacer(minLength: 4); number(.flatPace, 20 * k) }.padding(.horizontal, 9).padding(.bottom, 3)
            }
        }
    }

    private func number(_ f: Field, _ size: CGFloat) -> some View {
        let n = face.figure(f)
        return VStack(alignment: .leading, spacing: -2) {
            Figure(n?.value ?? "–", n?.unit ?? "", size: size, tint: f == .climb ? .running : .white)
            Text(f.label.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

private struct Hills: View {
    var dots: [Board.Dot]
    var body: some View {
        GeometryReader { g in
            if dots.count >= 3, let a = dots.first, let b = dots.last, b.x > a.x {
                // Flat ground should look flat, so the scale never shows less than 20 meters.
                let low = dots.map(\.y).min() ?? 0, tall = max(20, (dots.map(\.y).max() ?? 0) - low)
                let points = dots.map { CGPoint(x: g.size.width * ($0.x - a.x) / (b.x - a.x), y: g.size.height * (0.92 - 0.8 * ($0.y - low) / tall)) }
                ZStack {
                    Path { p in p.move(to: CGPoint(x: 0, y: g.size.height)); points.forEach { p.addLine(to: $0) }; p.addLine(to: CGPoint(x: g.size.width, y: g.size.height)); p.closeSubpath() }
                        .fill(LinearGradient(colors: [Color.running.opacity(0.42), Color.running.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                    Path { p in p.addLines(points) }.stroke(Color.running, style: .init(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .clipShape(.rect(cornerRadius: 8)).accessibilityHidden(true)
    }
}

/// Where you've been, the way you meant to go, and how far back it is.
struct MapPage: View {
    var path: [Place]
    var way: [Place]
    var here: Place?
    var home: (value: String, unit: String)?
    /// With the wrist down it doesn't need to follow you.
    var isDim = false

    @State private var camera = MapCameraPosition.automatic
    @State private var isWhole = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Map(position: $camera, interactionModes: []) {
                if way.count > 1 { MapPolyline(coordinates: way.map(\.spot)).stroke(.white.opacity(0.55), style: .init(lineWidth: 6, lineCap: .round, lineJoin: .round)) }
                if path.count > 1 { MapPolyline(coordinates: path.map(\.spot)).stroke(Color.running, style: .init(lineWidth: 4, lineCap: .round, lineJoin: .round)) }
                if let first = path.first { Annotation("", coordinate: first.spot) { Circle().fill(.white).frame(width: 9, height: 9).overlay(Circle().stroke(.black, lineWidth: 2)) } }
                if let here { Annotation("", coordinate: here.spot) { Circle().fill(Color.running).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 3)) } }
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            HStack(alignment: .bottom) {
                if let home {
                    VStack(alignment: .leading, spacing: -2) { Figure(home.value, home.unit, size: 22); Text("to the start").font(.system(size: 12)).foregroundStyle(.secondary) }
                        .padding(.horizontal, 9).padding(.vertical, 4).background(.black.opacity(0.72), in: .rect(cornerRadius: 11)).accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
                Button { isWhole.toggle(); look() } label: { Image(systemName: isWhole ? "location.fill" : "arrow.up.left.and.arrow.down.right").font(.system(size: 15, weight: .bold)).frame(width: 38, height: 38).background(.black.opacity(0.72), in: .circle) }
                    .buttonStyle(.plain).accessibilityLabel(isWhole ? "Follow me" : "Show it all")
            }
            .padding(8)
        }
        .onAppear(perform: look)
        .onChange(of: here) { if !isDim { look() } }
    }

    private func look() {
        let all = path + way
        guard let here, !isWhole else {
            guard let a = all.map(\.latitude).min(), let b = all.map(\.latitude).max(), let c = all.map(\.longitude).min(), let d = all.map(\.longitude).max() else { camera = .userLocation(fallback: .automatic); return }
            camera = .region(.init(center: .init(latitude: (a + b) / 2, longitude: (c + d) / 2), span: .init(latitudeDelta: max(0.003, (b - a) * 1.4), longitudeDelta: max(0.003, (d - c) * 1.4))))
            return
        }
        camera = .region(.init(center: here.spot, latitudinalMeters: 550, longitudinalMeters: 550))
    }
}

extension Place { var spot: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) } }

/// You against a pace or against yourself.
struct ChasePage: View {
    var face: RunFace

    var body: some View {
        Fit { k in
            if let chase = face.chase, let lead = face.lead {
                let isAhead = lead.seconds.rounded() >= 0, left = chase.distance - face.distance, time = chase.time - face.chaseTime
                VStack(alignment: .leading, spacing: 0) {
                    Text(chase.name).font(.system(size: 14 * k, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    Figure(RunFace.signed(lead.seconds), size: 54 * k, tint: isAhead ? .running : .white).frame(height: 54 * k)
                    Text("\(Int(abs(lead.meters).rounded())) m \(isAhead ? "ahead" : "behind")").font(.system(size: 16 * k, weight: .semibold)).monospacedDigit()
                    Spacer(minLength: 4)
                    GeometryReader { g in
                        let you = min(1, max(0, face.distance / chase.distance)), them = min(1, max(0, chase.distance(at: face.chaseTime) / chase.distance)), room = g.size.width - 14
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.well).frame(height: 6)
                            Capsule().fill(Color.running.opacity(0.5)).frame(width: 7 + room * you, height: 6)
                            Circle().fill(Color.page).frame(width: 14, height: 14).overlay(Circle().stroke(.secondary, lineWidth: 2.5)).offset(x: room * them)
                            Circle().fill(Color.running).frame(width: 14, height: 14).offset(x: room * you)
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: 16).accessibilityHidden(true)
                    Spacer(minLength: 4)
                    HStack(alignment: .top) {
                        small(left > 0 ? Show.number(left / Show.unit, 2) : "Done", left > 0 ? Show.unitName : "", "to go", k)
                        Spacer(minLength: 4)
                        // What it takes from here to finish level.
                        small(left > 50 && time > 0 ? Show.paceOnly(time / left) : "–:––", "/" + Show.unitName, "needed", k)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func small(_ value: String, _ unit: String, _ name: String, _ k: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: -2) { Figure(value, unit, size: 24 * k); Text(name).font(.system(size: 12)).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One of your stretches, while you're on it.
struct StretchPage: View {
    var name: String
    var time: TimeInterval
    /// Seconds ahead of your best, or nil without one.
    var lead: Double?
    var best: TimeInterval?
    var left: Double
    var length: Double

    var body: some View {
        Fit { k in
            VStack(alignment: .leading, spacing: 0) {
                Label(name, systemImage: "flag.checkered").labelStyle(Tight()).font(.system(size: 15 * k, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Figure(Show.clock(time.rounded(.down)), size: 54 * k, tint: .running).frame(height: 56 * k)
                if let lead {
                    let isAhead = lead.rounded() >= 0
                    Text("\(RunFace.signed(lead)) \(isAhead ? "ahead of" : "behind") your best").font(.system(size: 15 * k, weight: .semibold)).monospacedDigit().foregroundStyle(isAhead ? Color.running : .white).lineLimit(1).minimumScaleFactor(0.7)
                } else { Text("Your first time here").font(.system(size: 15 * k, weight: .semibold)).foregroundStyle(.secondary) }
                Spacer(minLength: 4)
                Capsule().fill(Color.well).frame(height: 7).overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(Color.running).frame(width: max(7, g.size.width * (1 - left / max(1, length)))) } }.accessibilityHidden(true)
                Spacer(minLength: 4)
                HStack(alignment: .top) {
                    small("\(Int(left.rounded()))", "m", "to go", k)
                    Spacer(minLength: 4)
                    small(best.map(Show.clock) ?? "–", "", "your best", k)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func small(_ value: String, _ unit: String, _ name: String, _ k: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: -2) { Figure(value, unit, size: 24 * k); Text(name).font(.system(size: 12)).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Along the bottom of every page: the lap you're in, and the button that starts the next one.
struct LapStrip: View {
    var face: RunFace
    /// What pressing it does.
    var touch: Setup.Touch
    var next: Step?
    var isWorkout: Bool
    var act: () -> Void

    var body: some View {
        Button(action: act) {
            HStack(spacing: 6) {
                Image(systemName: touch == .pause ? (face.isPaused ? "play.fill" : "pause.fill") : isWorkout ? "forward.end.fill" : "flag.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.running)
                if touch == .pause || isWorkout { Text(words).lineLimit(1).minimumScaleFactor(0.75); Spacer(minLength: 0) } else {
                    // A long lap leaves room for its time only.
                    ViewThatFits(in: .horizontal) { lap("\(Show.number(face.lap.distance / Show.unit, 2))  "); lap("") }
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 28)
            .background(Color.well, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(touch == .pause ? words : isWorkout ? "Next step" : "New lap")
    }

    private func lap(_ distance: String) -> some View {
        HStack(spacing: 6) {
            Text(words).fixedSize()
            Spacer(minLength: 0)
            Text(distance + Show.clock(face.lap.time.rounded(.down))).fontWeight(.medium).monospacedDigit().foregroundStyle(.secondary).fixedSize()
        }
    }

    private var words: String {
        if touch == .pause { return face.isPaused ? "Resume" : "Pause" }
        if isWorkout { return next.map { "Next: \($0.kind.name) \($0.goal.words)" } ?? "Finish the workout" }
        return "Lap \(face.lap.number)"
    }
}

/// One swipe to the right of the numbers: everything you can do.
struct ControlsPage: View {
    var face: RunFace
    /// True while a workout has steps left, when the next step is worth more than a lap.
    var hasSteps: Bool
    var pause: () -> Void
    var lap: () -> Void
    var end: () -> Void
    var lock: () -> Void

    var body: some View {
        Fit { k in
            VStack(spacing: 7 * k) {
                HStack(spacing: 7) {
                    button(face.isPaused ? "Resume" : "Pause", face.isPaused ? "play.fill" : "pause.fill", .running, k, filled: true, pause)
                    button(hasSteps ? "Next step" : "Lap", hasSteps ? "forward.end.fill" : "flag.fill", .running, k, lap).disabled(face.isPaused)
                }
                HStack(spacing: 7) {
                    button("End", "stop.fill", .white, k, end)
                    button("Lock", "drop.fill", .white, k, lock)
                }
            }
        }
    }

    private func button(_ name: String, _ symbol: String, _ tint: Color, _ k: CGFloat, filled: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { VStack(spacing: 4) { Image(systemName: symbol).font(.system(size: 22 * k, weight: .semibold)); Text(name).font(.system(size: 14, weight: .semibold)) } }
            .buttonStyle(BigButton(tint: tint, filled: filled, height: 74 * k))
    }
}

/// Covers the page for a few seconds, so the news can be read at a glance.
struct FlashPage: View {
    var what: RunFlash.What

    var body: some View {
        Fit { k in
            VStack(spacing: 2) {
                switch what {
                case .split(let n, let every, let time, let before):
                    title(every == Show.unit ? "\(Show.metric ? "Kilometer" : "Mile") \(n)" : Show.distance(every * Double(n)), k)
                    Figure(Show.paceOnly(time / every), "/" + Show.unitName, size: 48 * k, tint: .running)
                    if let before { change((before - time) / every * Show.unit, k) }
                case .lap(let lap, let before):
                    title("Lap \(lap.number)", k)
                    Figure(Show.clock(lap.time), size: 54 * k, tint: .running)
                    Text("\(Show.short(lap.distance))\(lap.pace.map { "  ·  " + Show.paceOnly($0) + " /" + Show.unitName } ?? "")").font(.system(size: 16 * k, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    if let a = lap.pace, let b = before?.pace { change((b - a) * Show.unit, k) }
                    if let rate = lap.rate { Label("\(Int(rate.rounded()))", systemImage: "heart.fill").labelStyle(Tight()).font(.system(size: 14 * k, weight: .semibold)).foregroundStyle(Color.beating).padding(.top, 2) }
                case .step(let step):
                    Text(step.kind.name).font(.system(size: 40 * k, weight: .heavy)).foregroundStyle(Color.running).lineLimit(1).minimumScaleFactor(0.6)
                    Text(step.goal.words).font(.system(size: 26 * k, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    if let aim = step.pace { Text("\(aim.words) /\(Show.unitName)").font(.system(size: 16, weight: .medium)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7) }
                case .workoutDone: done("Workout done", k)
                case .goal(let lead):
                    done("You’re there", k)
                    if let lead { Text("\(Show.clock(abs(lead))) \(lead >= 0 ? "ahead" : "behind")").font(.system(size: 18 * k, weight: .semibold)).monospacedDigit() }
                case .alert(let bark): alert(bark, k)
                case .stretch(let s, let best):
                    Image(systemName: "flag.checkered").font(.system(size: 30 * k, weight: .bold)).foregroundStyle(Color.running)
                    title(s.name, k * 1.1)
                    Text(Show.short(s.distance)).font(.system(size: 18 * k, weight: .semibold)).monospacedDigit()
                    Text(best.map { "Beat \(Show.clock($0))" } ?? "Your first time").font(.system(size: 15 * k)).foregroundStyle(.secondary).monospacedDigit()
                case .stretchDone(let name, let time, let best):
                    let isBest = best.map { time < $0 } ?? false
                    title(name, k)
                    Figure(Show.clock(time), size: 54 * k, tint: .running)
                    if let best { Text(isBest ? "Your best yet, by \(Show.clock(best - time))" : "\(Show.clock(time - best)) off your best").font(.system(size: 15 * k, weight: .semibold)).monospacedDigit().multilineTextAlignment(.center).minimumScaleFactor(0.8) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black)
        .accessibilityElement(children: .combine)
    }

    private func title(_ s: String, _ k: CGFloat) -> some View { Text(s).font(.system(size: 20 * k, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6) }
    private func done(_ s: String, _ k: CGFloat) -> some View { VStack(spacing: 4) { Image(systemName: "checkmark").font(.system(size: 44 * k, weight: .bold)).foregroundStyle(Color.running); title(s, k) } }

    /// - Parameter seconds: for each kilometer or mile. More than nothing is faster.
    @ViewBuilder private func change(_ seconds: Double, _ k: CGFloat) -> some View {
        let s = Int(abs(seconds).rounded())
        if s > 0 {
            Label("\(s < 60 ? "\(s) s" : Show.clock(Double(s))) \(seconds > 0 ? "faster" : "slower")", systemImage: seconds > 0 ? "arrow.up" : "arrow.down").labelStyle(Tight())
                .font(.system(size: 15 * k, weight: .semibold)).monospacedDigit().foregroundStyle(seconds > 0 ? AnyShapeStyle(Color.running) : AnyShapeStyle(.secondary))
        } else { Text("Same as the last one").font(.system(size: 15 * k, weight: .semibold)).foregroundStyle(.secondary) }
    }

    @ViewBuilder private func alert(_ bark: Watchdog.Bark, _ k: CGFloat) -> some View {
        switch bark {
        case .rateHigh(let r): heart(r, "Ease off", k)
        case .rateLow(let r): heart(r, "Pick it up", k)
        case .tooFast(let p): Figure(Show.paceOnly(p), "/" + Show.unitName, size: 48 * k); title("Ease off", k * 1.3)
        case .tooSlow(let p): Figure(Show.paceOnly(p), "/" + Show.unitName, size: 48 * k); title("Pick it up", k * 1.3)
        case .reminder(let words): Image(systemName: "bell.fill").font(.system(size: 34 * k, weight: .bold)).foregroundStyle(Color.running); title(words, k * 1.6)
        }
    }

    private func heart(_ rate: Double, _ words: String, _ k: CGFloat) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 6) { Image(systemName: "heart.fill").font(.system(size: 24 * k)).foregroundStyle(Color.beating); Figure("\(Int(rate.rounded()))", size: 50 * k) }
            title(words, k * 1.3)
        }
    }
}
