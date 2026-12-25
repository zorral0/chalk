import SwiftUI

// The parts every watch screen is made of. Nothing in here or in the other view files knows about sensors, so any screen can be drawn from plain values.

/// Gives a screen its size: 1 on a 44 mm watch and a little less on a 40 mm one, so one layout fits both.
struct Fit<Inside: View>: View {
    @ViewBuilder var inside: (CGFloat) -> Inside
    var body: some View { GeometryReader { g in inside(min(1.1, g.size.width / 168, g.size.height / 166)).frame(width: g.size.width, height: g.size.height) } }
}

/// A number first, then its unit in small capitals.
struct Figure: View {
    var value: String
    var unit = ""
    var size: CGFloat
    var tint = Color.white

    init(_ value: String, _ unit: String = "", size: CGFloat, tint: Color = .white) { self.value = value; self.unit = unit; self.size = size; self.tint = tint }

    var body: some View {
        (unit.isEmpty ? number : number + Text(verbatim: " " + unit.uppercased()).font(.system(size: max(12, size * 0.42), weight: .heavy)))
            .monospacedDigit().foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
    }

    private var number: Text { Text(verbatim: value).font(.system(size: size, weight: .bold)) }
}

/// A big button. Filled for the one thing a screen is for.
struct BigButton: ButtonStyle {
    var tint = Color.running
    var filled = false
    var height: CGFloat = 44
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(filled ? Color.onFill : tint)
            .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: height)
            .background(filled ? AnyShapeStyle(tint) : AnyShapeStyle(tint.opacity(0.2)), in: .rect(cornerRadius: height * 0.42))
            .opacity(enabled ? configuration.isPressed ? 0.7 : 1 : 0.4)
            .contentShape(.rect)
    }
}

extension View {
    /// Lets the Digital Crown change a number, one step for each click.
    func crown(_ value: Double, in range: ClosedRange<Double>, quick: Bool = false, change: @escaping (Double) -> Void) -> some View { modifier(CrownTurn(value: value, range: range, quick: quick, change: change)) }
}

private struct CrownTurn: ViewModifier {
    var value: Double
    var range: ClosedRange<Double>
    var quick: Bool
    var change: (Double) -> Void
    /// Where the crown is. It's kept apart from the number, which may lie between two steps until you turn it.
    @State private var turned: Double

    init(value: Double, range: ClosedRange<Double>, quick: Bool, change: @escaping (Double) -> Void) {
        self.value = value; self.range = range; self.quick = quick; self.change = change
        _turned = State(initialValue: value)
    }

    func body(content: Content) -> some View {
        #if os(watchOS)
        content.focusable().focusEffectDisabled()
            .digitalCrownRotation(detent: $turned, from: range.lowerBound, through: range.upperBound, by: 1, sensitivity: quick ? .medium : .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: turned) { let n = turned.rounded(); if abs(n - value) > 0.001, abs(turned - value) > 0.001 { change(n) } }
            .onChange(of: value) { if abs(turned.rounded() - value) > 0.001 { turned = value } }
        #else
        content
        #endif
    }
}
