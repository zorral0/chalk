import ChalkCore
import SwiftUI

/// Pace, heart rate and height together, along the run. Drag along it and the map follows.
struct ChartCard: View {
    @Environment(AppModel.self) private var model
    var curve: Curve
    @AppStorage("chartPace") private var pace = true
    @AppStorage("chartRate") private var rate = true
    /// Where the finger is when there's no place on the map to go with it.
    @State private var moment: Double?

    var body: some View {
        let at = (curve.isTimed ? moment : model.finger).flatMap(curve.at), rate = rate || curve.isTimed, pace = pace && !curve.isTimed
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if let at {
                    if !curve.isTimed { Text(Show.distance(at.distance)).font(.headline).monospacedDigit() }
                    Text(Show.clock(at.time)).font(curve.isTimed ? .headline : .subheadline).foregroundStyle(curve.isTimed ? .primary : .secondary).monospacedDigit()
                    Spacer()
                    if pace { Text(Show.pace(at.pace ?? 0)).font(.subheadline.weight(.bold)).foregroundStyle(Color.running).monospacedDigit() }
                    if rate, let r = at.rate { Text(Show.rate(r)).font(.subheadline.weight(.bold)).foregroundStyle(Color.beating).monospacedDigit() }
                    if let h = at.height { Text(Show.height(h)).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit() }
                } else {
                    Text(curve.isTimed ? "Heart rate" : "Along the run").font(.headline)
                    Spacer()
                    if curve.rate != nil, !curve.isTimed { chip("Pace", .running, $pace); chip("Heart rate", .beating, $rate) }
                }
            }
            .frame(minHeight: 32).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.xLarge)
            Wipe { RunChart(curve: curve, pace: pace || curve.rate == nil, rate: rate, at: at) }
                .frame(height: 190)
                .contentShape(.rect)
                .overlay { GeometryReader { b in Scrub { x in let to = x.map { min(1, max(0, $0 / b.size.width)) * (curve.samples.last?.distance ?? 0) }; if curve.isTimed { moment = to } else { model.finger = to } } } }
                .accessibilityElement().accessibilityLabel(curve.isTimed ? "Chart of heart rate" : "Chart of pace, heart rate and height").accessibilityValue(words)
        }
        .cardBox()
        .sensoryFeedback(.selection, trigger: curve.isTimed ? moment.map { Int($0 / 60) } : model.finger.map { Int($0 / Show.unit) })
    }

    private var words: String { [curve.pace.map { "Pace from \(Show.pace($0.lowerBound)) to \(Show.pace($0.upperBound))" }, curve.rate.map { "heart rate from \(Int($0.lowerBound)) to \(Int($0.upperBound))" }].compactMap { $0 }.joined(separator: ", ") }

    private func chip(_ name: String, _ tint: Color, _ on: Binding<Bool>) -> some View {
        Button { withAnimation(.snappy) { on.wrappedValue.toggle(); if !pace, !rate { on.wrappedValue = true } } } label: {
            HStack(spacing: 5) { Circle().fill(on.wrappedValue ? tint : Color.secondary.opacity(0.4)).frame(width: 8, height: 8); Text(name) }
                .font(.footnote.weight(.semibold)).foregroundStyle(on.wrappedValue ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)).padding(.horizontal, 11).frame(height: 32).background(Color.well, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(Press()).accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
    }
}

/// A sideways drag that leaves up and down to the page.
struct Scrub: UIViewRepresentable {
    /// Points from the left, or nil once the finger lifts.
    var move: (CGFloat?) -> Void

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Hand.pan)), press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Hand.pan))
        press.minimumPressDuration = 0.12
        pan.delegate = context.coordinator; press.delegate = context.coordinator
        v.addGestureRecognizer(pan); v.addGestureRecognizer(press)
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { context.coordinator.move = move }
    func makeCoordinator() -> Hand { Hand(move) }

    final class Hand: NSObject, UIGestureRecognizerDelegate {
        var move: (CGFloat?) -> Void
        init(_ m: @escaping (CGFloat?) -> Void) { move = m }
        @objc func pan(_ g: UIGestureRecognizer) {
            switch g.state {
            case .began, .changed: move(g.location(in: g.view).x)
            default: move(nil)
            }
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { other.view === g.view }
    }
}

private struct RunChart: View {
    var curve: Curve
    var pace, rate: Bool
    var at: Curve.Sample?

    var body: some View {
        Canvas { c, size in
            guard let end = curve.samples.last?.distance, end > 0 else { return }
            let plot = CGRect(x: 0, y: 6, width: size.width, height: size.height - 26)
            func x(_ d: Double) -> CGFloat { CGFloat(d / end) * plot.width }

            // Distance along the bottom, or minutes, at round numbers.
            let unit = curve.isTimed ? 60 : Show.unit, far = end / unit, step = (curve.isTimed ? [1, 2, 5, 10, 15, 30, 60] : [0.5, 1, 2, 5, 10]).first { far / $0 <= 6 } ?? (curve.isTimed ? 60 : 10)
            for i in 0...Int(far / step) {
                let d = Double(i) * step * unit
                var line = Path(); line.move(to: CGPoint(x: x(d), y: plot.minY)); line.addLine(to: CGPoint(x: x(d), y: plot.maxY))
                c.stroke(line, with: .color(.primary.opacity(0.06)), lineWidth: 1)
                let label = Text(i == 0 ? (curve.isTimed ? "min" : Show.unitName) : (Double(i) * step).formatted()).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                c.draw(label, at: CGPoint(x: min(max(x(d), curve.isTimed ? 11 : 8), plot.width - 8), y: size.height - 8))
            }

            if let h = curve.height {
                var area = Path(); area.move(to: CGPoint(x: 0, y: plot.maxY))
                for s in curve.samples { if let v = s.height { area.addLine(to: CGPoint(x: x(s.distance), y: plot.maxY - 4 - CGFloat((v - h.lowerBound) / (h.upperBound - h.lowerBound)) * plot.height * 0.42)) } }
                area.addLine(to: CGPoint(x: plot.width, y: plot.maxY)); area.closeSubpath()
                c.fill(area, with: .color(.primary.opacity(0.08)))
            }
            func line(_ range: ClosedRange<Double>, _ up: Bool, _ key: (Curve.Sample) -> Double?) -> Path {
                var p = Path(), on = false
                for s in curve.samples {
                    guard let v = key(s) else { on = false; continue }
                    let part = min(1, max(0, (v - range.lowerBound) / (range.upperBound - range.lowerBound))), point = CGPoint(x: x(s.distance), y: plot.minY + CGFloat(up ? 1 - part : part) * plot.height)
                    if on { p.addLine(to: point) } else { p.move(to: point); on = true }
                }
                return p
            }
            /// The lines run under these numbers, so each gets a bit of clear card behind it.
            func mark(_ words: String, _ tint: Color, y: CGFloat, right: Bool) {
                let t = c.resolve(Text(words).font(.caption2.weight(.semibold)).foregroundStyle(tint)), s = t.measure(in: size)
                let box = CGRect(x: right ? plot.width - s.width - 4 : 0, y: y - s.height / 2, width: s.width + 4, height: s.height)
                c.fill(Path(roundedRect: box.insetBy(dx: -2, dy: 0), cornerRadius: 5), with: .color(.card.opacity(0.86)))
                c.draw(t, at: CGPoint(x: box.midX, y: y))
            }
            let style = StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
            if rate, let r = curve.rate { c.stroke(line(r, true, \.rate), with: .color(.beating), style: style) }
            // Faster is higher.
            if pace, let r = curve.pace { c.stroke(line(r, false, \.pace), with: .color(.running), style: style) }
            if pace, let r = curve.pace {
                let all = curve.samples.compactMap(\.pace)
                for (v, y) in [(max(r.lowerBound, all.min() ?? 0), plot.minY + 7), (min(r.upperBound, all.max() ?? 0), plot.maxY - 9)] { mark(Show.paceOnly(v), .running, y: y, right: false) }
            }
            if rate, let r = curve.rate {
                for (v, y) in [(curve.samples.compactMap(\.rate).max() ?? r.upperBound, plot.minY + 7), (curve.samples.compactMap(\.rate).min() ?? r.lowerBound, plot.maxY - 9)] { mark("\(Int(v.rounded()))", .beating, y: y, right: true) }
            }
            if let at {
                let px = x(at.distance)
                c.fill(Path(CGRect(x: px - 0.75, y: plot.minY, width: 1.5, height: plot.height)), with: .color(.primary.opacity(0.5)))
                func dot(_ v: Double?, _ r: ClosedRange<Double>?, _ up: Bool, _ color: Color) {
                    guard let v, let r else { return }
                    let part = min(1, max(0, (v - r.lowerBound) / (r.upperBound - r.lowerBound))), y = plot.minY + CGFloat(up ? 1 - part : part) * plot.height
                    c.fill(Path(ellipseIn: CGRect(x: px - 6, y: y - 6, width: 12, height: 12)), with: .color(.card)); c.fill(Path(ellipseIn: CGRect(x: px - 4, y: y - 4, width: 8, height: 8)), with: .color(color))
                }
                if rate { dot(at.rate, curve.rate, true, .beating) }
                if pace { dot(at.pace, curve.pace, false, .running) }
            }
        }
    }
}

/// Each kilometer or mile, longer bars for faster ones.
struct SplitsCard: View {
    @Environment(AppModel.self) private var model
    var title: String
    var splits: [Split]
    var opened: Opened
    var byNumber = false

    var body: some View {
        let rows = splits.map { ($0, opened.track.flatPace($0), opened.rate($0.span)) }, paces = splits.filter { $0.distance > 200 }.map(\.pace)
        let quick = paces.min() ?? 1, slow = paces.max() ?? 1, hilly = rows.contains { $0.0.pace > 0 && abs($0.1 / $0.0.pace - 1) > 0.02 }, beats = rows.contains { $0.2 != nil }
        VStack(alignment: .leading, spacing: 9) {
            CardTitle(title: title, detail: byNumber ? nil : "Moving time")
            HStack(spacing: 10) {
                Text(byNumber ? "" : Show.unitName).frame(width: 30, alignment: .leading)
                Text("Pace").frame(maxWidth: .infinity, alignment: .leading)
                if hilly { Text("Flat").frame(width: 48, alignment: .trailing) }
                if beats { Image(systemName: "heart.fill").frame(width: 38, alignment: .trailing) }
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(rows, id: \.0.number) { s, flat, rate in
                // The slowest still gets half a bar, since nobody runs one split at half the pace of another.
                let part = slow > quick ? 0.5 + 0.5 * min(1, max(0, (slow - s.pace) / (slow - quick))) : 1, short = s.distance < Show.unit * 0.95
                HStack(spacing: 10) {
                    Text(byNumber || !short ? "\(s.number)" : Show.number(s.distance / Show.unit, 1)).foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
                    GeometryReader { b in
                        HStack { Text(Show.paceOnly(s.pace)).fontWeight(.bold).foregroundStyle(Color.onFill).padding(.leading, 10); Spacer(minLength: 0) }
                            .frame(width: max(58, b.size.width * part), height: 28)
                            .background(Color.running.opacity(s.pace == quick ? 1 : 0.78), in: .rect(cornerRadius: 8))
                    }
                    .frame(height: 28)
                    if hilly { Text(Show.paceOnly(flat)).foregroundStyle(.secondary).frame(width: 48, alignment: .trailing) }
                    if beats { Text(rate.map { "\(Int($0.rounded()))" } ?? "–").foregroundStyle(Color.beating).frame(width: 38, alignment: .trailing) }
                }
                .font(.subheadline.weight(.medium)).monospacedDigit().lineLimit(1)
                .contentShape(.rect).onTapGesture { model.finger = (s.from + s.to) / 2 }
                .accessibilityElement(children: .combine)
            }
            if hilly { Text("“Flat” is an estimate of the same effort without the hills (Minetti, 2002).").font(.caption).foregroundStyle(.secondary).padding(.top, 2) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .cardBox()
    }
}
