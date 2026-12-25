import ChalkCore
import SwiftUI

/// The watch: whether Chalk is on it, and how your runs look and behave there.
struct WatchPage: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Screen.ID?
    @State private var isSorting = false

    var body: some View {
        let w = WatchInbox.shared
        Page(title: "Apple Watch") {
            HStack(spacing: 14) {
                Image(systemName: w.hasWatch ? "applewatch.radiowaves.left.and.right" : w.isPaired ? "applewatch" : "applewatch.slash").font(.title2).foregroundStyle(w.hasWatch ? Color.running : .secondary).frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(w.hasWatch ? "Chalk is on your watch" : w.isPaired ? "Chalk isn’t on your watch yet" : "No watch is paired with this iPhone").font(.headline)
                    Text(w.hasWatch ? "Runs and gym sessions you record there come in by themselves." : w.isPaired ? "Your watch is paired with this iPhone. Chalk’s watch app has to be put on it from the Mac." : "Pair one in the Watch app, and it shows up here.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .cardBox()
            if w.waiting > 0 { Text("\(Show.count(w.waiting, "recording")) from your watch couldn’t be saved yet. Chalk keeps trying.").font(.subheadline).cardBox() }
            if model.isSample { Text("You’re looking at made-up runs. Leave them in Settings to change your own watch.").font(.subheadline).cardBox() } else if w.isPaired || Rehearsal.on { pages; touches; behavior; alerts }
        }
        .sheet(item: Binding(get: { editing.map(Edited.init) }, set: { editing = $0?.id })) { ScreenEditor(setup: setup, id: $0.id).own() }
        .sheet(isPresented: $isSorting) { ScreenOrder(setup: setup).own() }
    }

    private struct Edited: Identifiable { var id: Screen.ID }

    /// Every change is stamped, since the newest one counts on both ends.
    private var setup: Binding<Setup> {
        Binding(get: { model.you.watch ?? Setup() }, set: { new in guard new != model.you.watch else { return }; var s = new; s.changed = .now; model.you.watch = s })
    }

    // MARK: Pages

    private var pages: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { CardTitle(title: "Pages while you run"); Button("Order") { isSorting = true }.font(.subheadline.weight(.semibold)) }
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(setup.wrappedValue.screens) { s in
                        Button { editing = s.id } label: { VStack(spacing: 6) { WatchFace(screen: s); Text(s.kind == .numbers ? "Numbers" : s.kind.name).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }.frame(width: 118) }.buttonStyle(Press()).accessibilityLabel(s.name)
                    }
                    Menu {
                        ForEach(Screen.Kind.allCases.filter { k in k == .numbers || !setup.wrappedValue.screens.contains { $0.kind == k } }, id: \.self) { k in
                            Button(k.name, systemImage: k.symbol) { let new = Screen(k, k == .numbers ? [.distance, .pace] : []); withAnimation(.snappy) { setup.wrappedValue.screens.append(new) }; if k == .numbers { editing = new.id } }
                        }
                    } label: { VStack(spacing: 6) { Image(systemName: "plus").font(.title2.weight(.semibold)).frame(width: 118, height: 142).background(Color.well, in: .rect(cornerRadius: 28)); Text("Add").font(.footnote).foregroundStyle(.secondary) } }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -16)
            Text("Turn through them with the Crown. Swipe right for the controls and left for your music.").font(.footnote).foregroundStyle(.secondary)
        }
        .cardBox()
    }

    // MARK: Touches

    private var touches: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardTitle(title: "Without looking").padding(.bottom, 4)
            touch("Tap the screen twice", setup.doubleTap)
            Divider()
            touch("Pinch two fingers twice", setup.pinch)
            Text("In a workout, a new lap goes on to the next step instead.").font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
        }
        .cardBox()
    }

    private func touch(_ name: String, _ value: Binding<Setup.Touch>) -> some View {
        HStack { Text(name); Spacer(); Picker(name, selection: value) { ForEach(Setup.Touch.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden() }.frame(minHeight: 44)
    }

    // MARK: Behavior

    private var behavior: some View {
        let unit = Show.unit
        return VStack(alignment: .leading, spacing: 4) {
            CardTitle(title: "Along the way").padding(.bottom, 4)
            Toggle(isOn: setup.pausesItself) { VStack(alignment: .leading, spacing: 2) { Text("Pause at stops"); Text("Carries on by itself when you do").font(.footnote).foregroundStyle(.secondary) } }.frame(minHeight: 50)
            Divider()
            Toggle(isOn: setup.speaks) { VStack(alignment: .leading, spacing: 2) { Text("Say splits and laps"); Text("Only into headphones on the watch").font(.footnote).foregroundStyle(.secondary) } }.frame(minHeight: 50)
            Divider()
            HStack {
                Text("Split every"); Spacer()
                Picker("Split every", selection: Binding(get: { (setup.wrappedValue.splitEvery ?? unit) / unit }, set: { setup.wrappedValue.splitEvery = $0 == 1 ? nil : $0 * unit })) { ForEach([0.5, 1, 2, 5], id: \.self) { Text(Show.distance($0 * unit, places: $0 < 1 ? 1 : 0)).tag($0) } }.labelsHidden()
            }
            .frame(minHeight: 44)
            Divider()
            HStack { Text("Countdown"); Spacer(); Picker("Countdown", selection: setup.countdown) { Text("None").tag(0); ForEach([3, 5, 10], id: \.self) { Text("\($0) seconds").tag($0) } }.labelsHidden() }.frame(minHeight: 44)
        }
        .cardBox()
    }

    // MARK: Alerts

    private var alerts: some View {
        let highest = model.you.body.highest, now = setup.wrappedValue.alerts
        return VStack(alignment: .leading, spacing: 4) {
            CardTitle(title: "Tap my wrist").padding(.bottom, 4)
            HStack {
                Text("Outside a heart rate zone"); Spacer()
                Picker("Outside a heart rate zone", selection: setup.alerts.rate) {
                    Text("Off").tag(ClosedRange<Double>?.none)
                    ForEach(Zone.allCases.dropFirst(), id: \.self) { z in let r = z.range(highest); Text("\(z.name), \(Int(r.lowerBound))–\(Int(r.upperBound))").tag(ClosedRange<Double>?.some(r)) }
                    if let r = now.rate, !Zone.allCases.contains(where: { $0.range(highest) == r }) { Text("\(Int(r.lowerBound))–\(Int(r.upperBound))").tag(ClosedRange<Double>?.some(r)) }
                }
                .labelsHidden()
            }
            .frame(minHeight: 44)
            Divider()
            Toggle("Away from a pace", isOn: Binding(get: { now.pace != nil }, set: { setup.wrappedValue.alerts.pace = $0 ? Alerts.around(Show.metric ? 330 : 530, Show.unit) : nil })).frame(minHeight: 44)
            if let pace = now.pace {
                let middle = ((pace.lowerBound + pace.upperBound) / 2 * Show.unit).rounded()
                Stepper("\(Show.clock(middle)) /\(Show.unitName), give or take 10 s", value: Binding(get: { middle }, set: { setup.wrappedValue.alerts.pace = Alerts.around($0, Show.unit) }), in: 150...900, step: 5).font(.subheadline).monospacedDigit()
            }
            Divider()
            HStack {
                Text("Remind me to"); TextField("Drink", text: Binding(get: { now.words }, set: { setup.wrappedValue.alerts.words = String($0.prefix(18)) })).foregroundStyle(Color.accentColor); Spacer()
                Picker("Reminder", selection: setup.alerts.reminder) {
                    Text("Never").tag(Alerts.Every?.none)
                    ForEach([10, 15, 20, 30, 45], id: \.self) { Text("Every \($0) min").tag(Alerts.Every?.some(.time(Double($0) * 60))) }
                    ForEach([2, 5, 8, 10], id: \.self) { Text("Every \($0) \(Show.unitName)").tag(Alerts.Every?.some(.distance(Double($0) * Show.unit))) }
                }
                .labelsHidden()
            }
            .frame(minHeight: 44)
        }
        .cardBox()
    }
}

/// One of the watch's pages in small, with made-up numbers on it.
struct WatchFace: View {
    var screen: Screen

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Spacer(); Text("10:09").font(.system(size: 9, weight: .semibold)) }.padding(.trailing, 6)
            Spacer(minLength: 2)
            Group {
                switch screen.kind {
                case .numbers: numbers
                case .heart: bars([0.25, 0.8, 1, 0.5, 0.2], Zone.allCases.reversed().map(\.color))
                case .splits: bars([0.8, 0.95, 0.7, 1], Array(repeating: Color.running.opacity(0.5), count: 4))
                case .laps: bars([0.9, 0.6, 1], Array(repeating: Color.running.opacity(0.5), count: 3))
                case .hills: hills
                case .map: map
                }
            }
            .frame(maxHeight: .infinity)
        }
        .foregroundStyle(.white).padding(10).frame(width: 118, height: 142)
        .background(.black, in: .rect(cornerRadius: 28)).overlay { RoundedRectangle(cornerRadius: 28).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1) }
        .environment(\.colorScheme, .dark).dynamicTypeSize(.large)
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(screen.fields.enumerated()), id: \.offset) { i, f in
                HStack(alignment: .center, spacing: 3) {
                    if f == .rate { Image(systemName: "heart.fill").font(.system(size: 7)).foregroundStyle(Color.beating) }
                    Text(f.sample).font(.system(size: i == 0 ? 25 : screen.fields.count > 4 ? 12 : 16, weight: .bold)).monospacedDigit().foregroundStyle(i == 0 ? Color.running : .white)
                    Spacer(minLength: 2)
                    Text(f.label).font(.system(size: 6.5, weight: .medium)).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.trailing).lineSpacing(-2).lineLimit(2).fixedSize()
                }
                .lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
        }
    }

    private func bars(_ parts: [Double], _ colors: [Color]) -> some View {
        VStack(spacing: 5) { ForEach(Array(parts.enumerated()), id: \.offset) { i, p in GeometryReader { g in Capsule().fill(colors[i % colors.count]).frame(width: g.size.width * p) }.frame(height: parts.count > 4 ? 9 : 14) }; Spacer(minLength: 0) }.padding(.top, 6)
    }

    private var hills: some View {
        GeometryReader { g in
            let y = [0.7, 0.5, 0.55, 0.25, 0.3, 0.6, 0.45, 0.8, 0.65], points = y.enumerated().map { CGPoint(x: g.size.width * Double($0.offset) / Double(y.count - 1), y: g.size.height * $0.element) }
            Path { p in p.addLines(points); p.addLine(to: CGPoint(x: g.size.width, y: g.size.height)); p.addLine(to: CGPoint(x: 0, y: g.size.height)); p.closeSubpath() }.fill(Color.running.opacity(0.25))
            Path { $0.addLines(points) }.stroke(Color.running, style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .clipShape(.rect(cornerRadius: 8))
    }

    private var map: some View {
        GeometryReader { g in
            Path { p in
                p.move(to: CGPoint(x: g.size.width * 0.15, y: g.size.height * 0.85))
                p.addCurve(to: CGPoint(x: g.size.width * 0.8, y: g.size.height * 0.3), control1: CGPoint(x: g.size.width * 0.1, y: g.size.height * 0.2), control2: CGPoint(x: g.size.width * 0.7, y: g.size.height * 0.9))
            }
            .stroke(Color.running, style: .init(lineWidth: 3, lineCap: .round))
            Circle().fill(Color.running).frame(width: 10).overlay(Circle().stroke(.white, lineWidth: 2)).position(x: g.size.width * 0.8, y: g.size.height * 0.3)
        }
    }
}

/// Changes one page: which numbers are on it, in which order.
private struct ScreenEditor: View {
    @Binding var setup: Setup
    let id: Screen.ID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let i = setup.screens.firstIndex(where: { $0.id == id }) {
            let screen = setup.screens[i]
            Page(title: screen.kind == .numbers ? "Numbers" : screen.kind.name) {
                WatchFace(screen: screen).scaleEffect(1.3).frame(width: 154, height: 186).padding(.vertical, 6).animation(.snappy, value: screen)
                if screen.kind == .numbers {
                    VStack(spacing: 0) {
                        ForEach(Array(screen.fields.enumerated()), id: \.offset) { n, f in
                            if n > 0 { Divider().padding(.leading, 16) }
                            HStack(spacing: 8) {
                                Menu {
                                    ForEach(Field.Group.allCases, id: \.self) { g in Menu(g.name) { ForEach(g.fields) { new in Button { setup.screens[i].fields[n] = new } label: { if new == f { Label(new.name, systemImage: "checkmark") } else { Text(new.name) } } } } }
                                } label: { HStack { Text(f.name).font(.headline); if n == 0 { Text("the biggest").font(.subheadline).foregroundStyle(.secondary) }; Spacer(); Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }.contentShape(.rect) }
                                .buttonStyle(.plain)
                                if n > 0 { Button("Move Up", systemImage: "arrow.up") { withAnimation(.snappy) { setup.screens[i].fields.swapAt(n, n - 1) } }.labelStyle(.iconOnly).frame(width: 36, height: 44) }
                                if screen.fields.count > 1 { Button("Take Off", systemImage: "minus.circle.fill") { withAnimation(.snappy) { _ = setup.screens[i].fields.remove(at: n) } }.labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 36, height: 44) }
                            }
                            .padding(.horizontal, 16).frame(minHeight: 54)
                        }
                    }
                    .background(Color.card, in: .rect(cornerRadius: 22))
                    if screen.fields.count < Screen.most { Button { withAnimation(.snappy) { setup.screens[i].fields.append(Field.allCases.first { !screen.fields.contains($0) } ?? .time) } } label: { Label("Add a Number", systemImage: "plus") }.buttonStyle(WideStyle()) }
                }
                Button("Remove This Page") { dismiss(); withAnimation(.snappy) { setup.screens.removeAll { $0.id == id } } }.font(.headline).foregroundStyle(.secondary).frame(minHeight: 44).disabled(setup.screens.count < 2)
            }
            .presentationDetents([.large])
        }
    }
}

private struct ScreenOrder: View {
    @Binding var setup: Setup
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(setup.screens) { s in Label(s.name, systemImage: s.kind.symbol).lineLimit(1) }
                    .onMove { setup.screens.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { if setup.screens.count > $0.count { setup.screens.remove(atOffsets: $0) } }
                Section { Button("Use the Usual Pages") { setup.screens = Screen.usual } }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Order").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

extension Field {
    /// A number that looks like the real thing, for the little watch.
    var sample: String {
        switch self {
        case .distance: Show.number(8420 / Show.unit, 2)
        case .time, .movingTime: "42:18"
        case .dayTime: "10:09"
        case .pace, .averagePace, .rollingPace, .lapPace, .splitPace, .lapBefore, .flatPace, .averageFlatPace: Show.paceOnly(0.302)
        case .rate, .averageRate, .lapRate: "152"
        case .highestRate: "171"
        case .zone: "Steady"
        case .zoneTime: "18:24"
        case .share: "78%"
        case .lapTime, .splitTime: "3:12"
        case .lapDistance: "0.64"
        case .cadence, .averageCadence: "172"
        case .stride: Show.metric ? "1.12" : "3.7"
        case .power, .averagePower: "262"
        case .contact: "243"
        case .bounce: Show.metric ? "8.6" : "3.4"
        case .climb: Show.metric ? "64" : "210"
        case .height: Show.metric ? "88" : "289"
        case .slope: "3%"
        case .climbRate: "420"
        case .energy: "486"
        case .load: "58"
        case .lead: "+0:12"
        case .left: Show.number(1580 / Show.unit, 2)
        case .finish: "50:14"
        case .home: Show.number(742 / Show.unit, 2)
        case .battery: "71%"
        }
    }
}
