import ChalkCore
import SwiftUI

// The parts every screen is made of. A map or a figure sits behind, and a sheet over it carries a title, a strip of numbers, then cards.

/// A number with its unit in small capitals, so "8.42 km" reads as the number first. "1h 12min" and "5:12 /km" work too.
struct Amount: View {
    var text: String
    var style = Font.TextStyle.title3
    /// Runs up from nothing when it first appears.
    var counts = false
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var done = 0.0

    var body: some View {
        Figures(text: text, style: style, part: counts && !still && !Rehearsal.on ? done : 1)
            .onAppear { if counts, done == 0 { withAnimation(.timingCurve(0.12, 0.75, 0.2, 1, duration: 1.1)) { done = 1 } } }
            .accessibilityLabel(text)
    }

    private struct Figures: View, Animatable {
        var text: String
        var style: Font.TextStyle
        var part: Double
        nonisolated var animatableData: Double { get { part } set { part = newValue } }

        var body: some View {
            var out = Text(verbatim: "")
            var rest = Substring(text)
            while let first = rest.first {
                // A word on its own, such as "Same", isn't a unit.
                guard text.contains(where: \.isNumber) else { out = Text(verbatim: text).font(.system(style, weight: .bold)); break }
                let unit = first.isLetter || first == "/"
                let piece = rest.prefix { ($0.isLetter || $0 == "/") == unit }
                out = out + Text(verbatim: unit ? piece.uppercased() : part >= 1 ? String(piece) : scaled(piece))
                    .font(.system(unit ? small : style, weight: unit ? .heavy : .bold))
                rest = rest.dropFirst(piece.count)
            }
            return out.monospacedDigit().lineLimit(1)
        }

        private var small: Font.TextStyle {
            switch style {
            case .largeTitle: .headline
            case .title, .title2: .subheadline
            case .title3: .caption
            default: .caption2
            }
        }

        /// The same number part of the way there, written the same way. A clock counts in whole parts.
        private func scaled(_ s: Substring) -> String {
            if s.contains(":") {
                let parts = s.trimmingCharacters(in: .whitespaces).split(separator: ":").compactMap { Int($0) }
                guard parts.count > 1 else { return String(s) }
                let now = Int(Double(parts.reduce(0) { $0 * 60 + $1 }) * part)
                let text = parts.count == 3 ? String(format: "%d:%02d:%02d", now / 3600, now / 60 % 60, now % 60) : String(format: "%d:%02d", now / 60, now % 60)
                return text + (s.last?.isWhitespace == true ? " " : "")
            }
            let point = Locale.current.decimalSeparator ?? ".", digits = s.filter { $0.isNumber || String($0) == point }
            guard let value = Double(digits.replacing(point, with: ".")) else { return String(s) }
            let places = digits.firstIndex { String($0) == point }.map { digits.distance(from: $0, to: digits.endIndex) - 1 } ?? 0
            let edge = s.prefix { $0.isWhitespace }, end = s.reversed().prefix { $0.isWhitespace }
            return edge + (value * part).formatted(.number.precision(.fractionLength(places))) + String(end)
        }
    }
}

/// Uncovers what's in it from left to right, once.
struct Wipe<Inside: View>: View {
    @ViewBuilder var inside: Inside
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var on = false

    var body: some View {
        inside.mask(alignment: .leading) { Rectangle().padding(-20).scaleEffect(x: on || still || Rehearsal.on ? 1 : 0, anchor: .leading) }
            .onAppear { withAnimation(.smooth(duration: 1).delay(0.2)) { on = true } }
    }
}

struct Stat: Identifiable {
    var value: String
    var name: String
    var symbol: String
    var tint: Color?
    var id: String { name }
}

/// The numbers that matter, side by side. It scrolls when there are more than fit.
struct StatStrip: View {
    var stats: [Stat]
    var counts = false

    var body: some View {
        ViewThatFits(in: .horizontal) { row(13); row(9); row(8, .headline); ScrollView(.horizontal) { row(13) }.scrollIndicators(.hidden).scrollClipDisabled() }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ gap: CGFloat, _ style: Font.TextStyle = .title3) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(stats.enumerated()), id: \.element.id) { i, s in
                if i > 0 { Divider().frame(height: 32).padding(.horizontal, gap) }
                VStack(alignment: .leading, spacing: 2) {
                    Amount(text: s.value, style: style, counts: counts).foregroundStyle(s.tint ?? .primary)
                    HStack(spacing: 4) {
                        Image(systemName: s.symbol).imageScale(.small).fontWeight(.semibold)
                        Text(s.name)
                    }
                    .font(.footnote).foregroundStyle(s.tint ?? .secondary).lineLimit(1)
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// One of the actions across the top of a sheet: the main one is filled, the others tinted.
struct TileStyle: ButtonStyle {
    var main = false
    var tint = Color.accentColor
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(Stacked()).dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(main ? Color.onFill : tint)
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(main ? AnyShapeStyle(tint) : AnyShapeStyle(tint.opacity(0.13)), in: .rect(cornerRadius: 16))
            .opacity(enabled ? configuration.isPressed ? 0.8 : 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.95 : 1).animation(.snappy(duration: 0.18), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { !$0 && $1 }
            .contentShape(.rect)
    }

    private struct Stacked: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            VStack(spacing: 4) {
                configuration.icon.font(.title3.weight(.semibold)).frame(minHeight: 24)
                configuration.title.font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 6)
        }
    }
}

/// A choice of a few pages, as wide pills. The filled one is showing.
struct Pills<Value: Hashable>: View {
    let options: [(value: Value, name: String)]
    @Binding var selection: Value
    var tint = Color.accentColor
    @Namespace private var space

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.value) { o in
                let on = o.value == selection
                Button { withAnimation(.snappy(duration: 0.28)) { selection = o.value } } label: {
                    Text(o.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(on ? Color.onFill : tint)
                        .padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 38)
                        .background {
                            RoundedRectangle(cornerRadius: 12).fill(tint.opacity(0.13))
                            if on { RoundedRectangle(cornerRadius: 12).fill(tint).matchedGeometryEffect(id: "on", in: space) }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// A sheet's top row: a round close button, a centered title, and something round on the right.
struct SheetHeader<Trailing: View>: View {
    var title: String
    var detail: String?
    var close: (() -> Void)?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group { if let close { Button("Close", systemImage: "xmark", action: close).buttonStyle(RoundStyle()) } }.frame(minWidth: 46, alignment: .leading)
            VStack(spacing: 2) {
                Text(title).font(.title2.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.75)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 46)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            // Kept as wide when it's empty, so the title stays in the middle.
            HStack(spacing: 10) { trailing }.frame(minWidth: 46, alignment: .trailing)
        }
    }
}

extension SheetHeader where Trailing == EmptyView {
    init(title: String, detail: String? = nil, close: (() -> Void)? = nil) { self.init(title: title, detail: detail, close: close) { EmptyView() } }
}

struct RoundStyle: ButtonStyle {
    var size: CGFloat = 46
    var fill = Color.card
    var ink = Color.primary
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.iconOnly).font(.headline).dynamicTypeSize(...DynamicTypeSize.xxxLarge).foregroundStyle(ink.opacity(enabled ? 1 : 0.3))
            .frame(width: size, height: size)
            .background(fill, in: .circle)
            .overlay { Circle().strokeBorder(Color.primary.opacity(0.08)) }
            .opacity(configuration.isPressed ? 0.7 : 1).scaleEffect(configuration.isPressed ? 0.92 : 1).animation(.snappy(duration: 0.18), value: configuration.isPressed)
            .contentShape(.circle)
    }
}

/// The same look for a menu, which can't take a button style of its own.
struct RoundLabel: View {
    var name: String
    var symbol: String
    var body: some View {
        Label(name, systemImage: symbol).labelStyle(.iconOnly).font(.headline).foregroundStyle(Color.primary).frame(width: 46, height: 46)
            .background(Color.card, in: .circle).overlay { Circle().strokeBorder(Color.primary.opacity(0.08)) }.contentShape(.circle)
    }
}

/// A long button. Filled for the one thing a page is for, tinted for the rest.
struct WideStyle: ButtonStyle {
    var tint = Color.accentColor
    var filled = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(filled ? Color.onFill : tint).frame(maxWidth: .infinity, minHeight: 52)
            .background(filled ? AnyShapeStyle(tint) : AnyShapeStyle(tint.opacity(0.13)), in: .rect(cornerRadius: 16))
            .opacity(enabled ? 1 : 0.4).scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.snappy(duration: 0.18), value: configuration.isPressed)
            .contentShape(.rect)
    }
}

/// Buttons give a little under the finger.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

/// A number you can open, two to a row inside a card.
struct StatWell: View {
    var stat: Stat
    var opens = false
    var counts = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Amount(text: stat.value, counts: counts)
                HStack(spacing: 4) { Image(systemName: stat.symbol).imageScale(.small); Text(stat.name) }.font(.footnote).foregroundStyle(stat.tint ?? .secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            if opens { Chevron() }
        }
        .padding(14)
        .background(Color.well, in: .rect(cornerRadius: 14))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct Chevron: View {
    var body: some View { Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary).accessibilityHidden(true) }
}

/// A card's title, with what it's about on the right or a way to open more.
struct CardTitle: View {
    var title: String
    var detail: String?
    var opens = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.trailing) }
            if opens { Chevron() }
        }
    }
}

extension View {
    /// A white card on the page.
    func cardBox(_ inset: CGFloat = 16) -> some View {
        padding(inset).frame(maxWidth: .infinity, alignment: .leading).background(Color.card, in: .rect(cornerRadius: 22))
    }

    /// Glass on phones that have it, and a soft blur on older ones.
    @ViewBuilder func floating(in shape: some InsettableShape) -> some View {
        if #available(iOS 26, *) { glassEffect(.regular.interactive(), in: shape) } else {
            background(.regularMaterial, in: shape).overlay { shape.strokeBorder(Color.primary.opacity(0.06)) }.shadow(color: .black.opacity(0.14), radius: 12, y: 4)
        }
    }
}

/// Lets what's scrolled away fade out under the sheet's handle, so the two never sit on top of each other.
struct Fading: ViewModifier {
    @State private var under = false
    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 6 } action: { under = $1 }
            .overlay(alignment: .top) {
                LinearGradient(stops: [.init(color: .page, location: 0), .init(color: .page.opacity(0.94), location: 0.5), .init(color: .page.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 38).allowsHitTesting(false).opacity(under ? 1 : 0).animation(.easeOut(duration: 0.15), value: under)
            }
    }
}

/// A page inside a sheet: its header, then cards.
struct Page<Inside: View, Trailing: View>: View {
    var title: String
    var detail: String?
    var close: (() -> Void)?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var inside: Inside
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                SheetHeader(title: title, detail: detail, close: close ?? { dismiss() }) { trailing }
                inside
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 24)
        }
        .modifier(Fading())
        .background(Color.page).presentationBackground(Color.page).presentationDragIndicator(.visible)
        .scrollDismissesKeyboard(.interactively)
    }
}

extension Page where Trailing == EmptyView {
    init(title: String, detail: String? = nil, close: (() -> Void)? = nil, @ViewBuilder inside: () -> Inside) { self.init(title: title, detail: detail, close: close, trailing: { EmptyView() }, inside: inside) }
}

/// What a page says when there's nothing on it yet.
struct Nothing: View {
    var symbol: String
    var title: String
    var words: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 34, weight: .semibold)).foregroundStyle(.tertiary).padding(.bottom, 4)
            Text(title).font(.headline)
            Text(words).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12).accessibilityElement(children: .combine)
    }
}

/// A route, small enough for a list.
struct RouteMark: View {
    var path: [Place]
    var tint = Color.running

    var body: some View {
        RouteShape(path: path).stroke(tint, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)).padding(9)
            .frame(width: 54, height: 54).background(tint.opacity(0.1), in: .rect(cornerRadius: 14)).accessibilityHidden(true)
    }
}

struct RouteShape: Shape {
    var path: [Place]

    func path(in rect: CGRect) -> Path {
        guard path.count > 1, let south = path.map(\.latitude).min(), let north = path.map(\.latitude).max(), let west = path.map(\.longitude).min(), let east = path.map(\.longitude).max() else { return Path() }
        // Degrees of longitude are shorter away from the equator.
        let squeeze = cos((south + north) / 2 * .pi / 180), wide = max(1e-6, (east - west) * squeeze), tall = max(1e-6, north - south)
        let scale = min(rect.width / wide, rect.height / tall), dx = (rect.width - wide * scale) / 2, dy = (rect.height - tall * scale) / 2
        return Path { p in p.addLines(path.map { CGPoint(x: rect.minX + dx + ($0.longitude - west) * squeeze * scale, y: rect.minY + dy + (north - $0.latitude) * scale) }) }
    }
}

/// While the app is being photographed for checking, nothing should be halfway through moving.
enum Rehearsal {
    static let on = CommandLine.arguments.contains("--still")
    static func value(_ name: String) -> String? {
        guard let i = CommandLine.arguments.firstIndex(of: name), CommandLine.arguments.indices.contains(i + 1) else { return nil }
        return CommandLine.arguments[i + 1]
    }
}
