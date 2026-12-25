import ChalkCore
import SwiftUI

/// How runs behave, changed on the wrist. The phone has the same choices.
struct SetupBody: View {
    @Binding var setup: Setup
    var open: (Door) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Row("Pages", Show.count(setup.screens.count, "page"), "rectangle.stack.fill") { open(.pages) }
            Row("Alerts", alerts, "bell.fill") { open(.alerts) }
            Heading("Tap the screen twice").padding(.top, 6)
            touch(\.doubleTap)
            Heading("Pinch two fingers twice").padding(.top, 6)
            touch(\.pinch)
            Heading("Along the way").padding(.top, 6)
            switched("Pause at stops", "Carries on when you do", $setup.pausesItself)
            switched("Say splits", "In your headphones only", $setup.speaks)
            choose("Split every", split, Self.splits.count, Self.splits.firstIndex(of: setup.splitEvery ?? Show.unit) ?? 1) { setup.splitEvery = Self.splits[$0] == Show.unit ? nil : Self.splits[$0] }
            choose("Countdown", setup.countdown == 0 ? "None" : "\(setup.countdown) seconds", 4, Self.countdowns.firstIndex(of: setup.countdown) ?? 1) { setup.countdown = Self.countdowns[$0] }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static let countdowns = [0, 3, 5, 10]
    static var splits: [Double] { [0.5, 1, 2, 5].map { $0 * Show.unit } }
    private var split: String { Show.distance(setup.splitEvery ?? Show.unit, places: (setup.splitEvery ?? Show.unit) < Show.unit ? 1 : 0) }
    private var alerts: String {
        let a = setup.alerts, on = [a.rate != nil ? "heart rate" : nil, a.pace != nil ? "pace" : nil, a.reminder != nil ? a.words.lowercased() : nil].compactMap { $0 }
        return on.isEmpty ? "None" : on.joined(separator: ", ").firstUp
    }

    private func touch(_ part: WritableKeyPath<Setup, Setup.Touch>) -> some View {
        let all = Setup.Touch.allCases
        return LazyVGrid(columns: [.init(spacing: 6), .init()], spacing: 6) {
            ForEach(all, id: \.self) { t in
                let isOn = setup[keyPath: part] == t
                Button { setup[keyPath: part] = t } label: {
                    Text(t.name).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(isOn ? Color.onFill : .white).frame(maxWidth: .infinity, minHeight: 38)
                        .background(isOn ? Color.running : Color.card, in: .rect(cornerRadius: 12)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func switched(_ name: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) { VStack(alignment: .leading, spacing: 0) { Text(name).font(.system(size: 16, weight: .semibold)); Text(detail).font(.system(size: 13)).foregroundStyle(.secondary) }.lineLimit(1).minimumScaleFactor(0.7) }
            .tint(.running).padding(.horizontal, 10).frame(minHeight: 50).background(Color.card, in: .rect(cornerRadius: 16))
    }

    private func choose(_ name: String, _ value: String, _ count: Int, _ at: Int, _ set: @escaping (Int) -> Void) -> some View { Stepped(name, value, down: at > 0, up: at < count - 1) { set(at + $0) } }
}

extension String { var firstUp: String { prefix(1).uppercased() + dropFirst() } }

/// The pages in the order you turn through them.
struct PagesList: View {
    @Binding var setup: Setup
    var open: (Door) -> Void = { _ in }

    var body: some View {
        List {
            Section {
                ForEach(setup.screens) { s in
                    Button { if s.kind == .numbers { open(.page(s.id)) } } label: {
                        HStack(spacing: 8) {
                            Image(systemName: s.kind.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.running).frame(width: 22)
                            Text(s.name).font(.system(size: 15, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                        }
                    }
                }
                .onMove { setup.screens.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { setup.screens.remove(atOffsets: $0) }
            } footer: { Text("Press and hold a page to move it. Swipe left to remove it.") }
            Section("Add a page") {
                Button { let new = Screen(.numbers, [.distance, .pace]); setup.screens.append(new); open(.page(new.id)) } label: { Label("Numbers", systemImage: "number") }
                ForEach(Screen.Kind.allCases.filter { k in k != .numbers && !setup.screens.contains { $0.kind == k } }, id: \.self) { k in
                    Button { setup.screens.append(Screen(k)) } label: { Label(k.name, systemImage: k.symbol) }
                }
                Button("Use the Usual Pages") { setup.screens = Screen.usual }
            }
        }
        .navigationTitle("Pages")
    }
}

/// The numbers on one page.
struct PageBody: View {
    @Binding var screen: Screen
    var open: (Door) -> Void = { _ in }
    var remove: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(screen.fields.enumerated()), id: \.offset) { i, f in Row(f.name, i == 0 ? "The biggest" : "", action: { open(.field(screen.id, i)) }) }
            if screen.fields.count < Screen.most { Row("Add a Number", "", "plus") { screen.fields.append(Field.allCases.first { !screen.fields.contains($0) } ?? .time); open(.field(screen.id, screen.fields.count - 1)) } }
            Button("Remove Page", role: .destructive, action: remove).buttonStyle(BigButton(tint: .white, height: 40)).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Every number there is, to pick one.
struct FieldBody: View {
    var chosen: Field?
    var canRemove: Bool
    var pick: (Field?) -> Void = { _ in }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 6) {
            if canRemove { Row("Take It Off", "", "minus.circle", .white) { pick(nil) } }
            ForEach(Field.Group.allCases, id: \.self) { g in
                Heading(g.name).padding(.top, 4)
                ForEach(g.fields) { f in Row(f.name, isOn: f == chosen) { pick(f) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AlertsBody: View {
    @Binding var alerts: Alerts
    var highest: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Heading("Stay in a heart rate zone")
            Row("Off", isOn: alerts.rate == nil) { alerts.rate = nil }
            ForEach(Zone.allCases.dropFirst(), id: \.self) { z in
                let r = z.range(highest)
                Row(z.name, "\(Int(r.lowerBound))–\(Int(r.upperBound)) bpm", isOn: alerts.rate == r) { alerts.rate = r }
            }
            Heading("Stay near a pace").padding(.top, 6)
            Stepped("Pace", pace.map { Show.paceOnly($0 / Show.unit) + " /" + Show.unitName } ?? "Off", down: pace != nil, up: (pace ?? 0) < 720) { turn($0) }
            Heading("Remind me").padding(.top, 6)
            ForEach(Self.reminders, id: \.0) { name, every in Row(name, isOn: alerts.reminder == every) { alerts.reminder = every } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static var reminders: [(String, Alerts.Every?)] { [("Never", nil), ("Drink every 15 min", .time(900)), ("Drink every 20 min", .time(1200)), ("Drink every 30 min", .time(1800)), ("Drink every \(Show.distance(5 * Show.unit, places: 0))", .distance(5 * Show.unit))] }

    /// Seconds for a kilometer or a mile, in the middle of the range.
    private var pace: Double? { alerts.pace.map { (($0.lowerBound + $0.upperBound) / 2 * Show.unit).rounded() } }

    /// Five seconds at a time, and off below the quickest.
    private func turn(_ n: Int) {
        let quickest = Show.metric ? 180.0 : 290
        let new = pace.map { $0 + Double(n) * 5 } ?? (Show.metric ? 330 : 530)
        alerts.pace = new < quickest ? nil : Alerts.around(new, Show.unit)
    }
}

/// Your own stretches and your best on each.
struct StretchesBody: View {
    var timed: [Timed]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(timed) { t in
                HStack(spacing: 10) {
                    Trace(path: t.stretch.path).stroke(Color.running, style: .init(lineWidth: 2.5, lineCap: .round, lineJoin: .round)).frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(t.stretch.name).font(.system(size: 16, weight: .semibold))
                        Text("\(Show.short(t.stretch.distance))\(t.best.map { " · \(Show.clock($0.time))" } ?? "")").font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).frame(minHeight: 50).background(Color.card, in: .rect(cornerRadius: 16)).accessibilityElement(children: .combine)
            }
            Text("They start by themselves when you run over one.").font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
