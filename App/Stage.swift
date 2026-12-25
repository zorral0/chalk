import ChalkCore
import MapKit
import SwiftUI

// One map stays behind everything. A sheet over it holds the log, the training and the gym, and whatever gets opened
// slides up in a second sheet while the same map flies there. In the gym, a figure of your muscles takes the map's place.

/// How much of the screen each sheet takes up right now, as it's dragged.
@MainActor @Observable final class Room {
    var home: CGFloat = 0
    var card: CGFloat = 0
}

struct Stage: View {
    @Environment(AppModel.self) private var model
    @State private var room = Room()
    @State private var hand = MapHand()
    @State private var up = false
    @State private var carded = false
    @State private var detent = Self.half
    @AppStorage("photo") private var photo = false

    static let low = PresentationDetent.height(142)
    static let half = PresentationDetent.fraction(0.6)
    /// Out of sight under the second sheet.
    private static let tucked = PresentationDetent.height(40)

    var body: some View {
        Behind(room: room, hand: hand)
            // The clock and battery have to show up on dark forest and sea. Each sheet goes back to your own setting.
            .tint(.running)
            .preferredColorScheme((photo || model.flight != nil) && !model.showsBody ? .dark : Own.scheme)
            .task { await model.open(); up = true }
            .onChange(of: up) { if !up, model.ready { up = true } }
            .sheet(isPresented: $up) {
                HomeSheet()
                    .modifier(Measured { room.home = $0 })
                    .modifier(Riding(detents: model.card == nil ? [Self.low, Self.half, .large] : [Self.tucked],
                                     detent: Binding(get: { model.card == nil ? detent : Self.tucked }, set: { if model.card == nil { detent = $0 } })))
                    .sheet(isPresented: $carded) {
                        CardSheet()
                            .modifier(Measured { room.card = $0 })
                            .modifier(Modals(on: true))
                            .onDisappear { room.card = 0 }
                    }
                    .onChange(of: model.card != nil, initial: true) { carded = $1 }
                    .modifier(Modals(on: model.card == nil, lift: 92))
                    .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: detent)
            }
            .onAppear { if let d = Rehearsal.value("--detent") { detent = d == "low" ? Self.low : d == "large" ? .large : Self.half } }
    }
}

/// The light or dark the phone is set to, for sheets over a satellite picture that made everything dark.
struct Own: ViewModifier {
    /// Nil keeps the color of the sheet it was opened from.
    var tint: Color? = .running
    @Environment(\.scenePhase) private var phase
    @State private var asks = 0

    static var scheme: ColorScheme? {
        #if DEBUG
        switch Rehearsal.value("--look") { case "dark": return .dark; case "light": return .light; default: return nil }
        #else
        return nil
        #endif
    }
    func body(content: Content) -> some View {
        let _ = asks
        Group { if let tint { content.tint(tint) } else { content } }.preferredColorScheme(Self.scheme ?? (UIScreen.main.traitCollection.userInterfaceStyle == .dark ? .dark : .light))
            .onChange(of: phase) { asks += 1 }
    }
}

extension View {
    /// For a sheet opened from another sheet, which would otherwise be dark like the map far below it.
    func own() -> some View { modifier(Own(tint: nil)) }
}

/// A sheet that lets the map behind it be used, and can't be swiped away.
struct Riding: ViewModifier {
    let detents: Set<PresentationDetent>
    @Binding var detent: PresentationDetent

    func body(content: Content) -> some View {
        content
            .presentationDetents(detents, selection: $detent)
            .presentationBackgroundInteraction(.enabled)
            .presentationDragIndicator(detents.count > 1 ? .visible : .hidden)
            .presentationBackground(Color.page)
            .presentationContentInteraction(.resizes)
            .interactiveDismissDisabled()
            .modifier(Own())
    }
}

/// Reports how much of the screen's height a sheet covers, all the way through a drag.
private struct Measured: ViewModifier {
    let report: (CGFloat) -> Void

    func body(content: Content) -> some View {
        content.background {
            Color.clear.ignoresSafeArea()
                // A sheet floats a little above the bottom, so its own height isn't enough.
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { report(max(0, UIScreen.main.bounds.height - $0)) }
        }
    }
}

/// Full pages go over whichever sheet is on top, since only that one can show them.
private struct Modals: ViewModifier {
    @Environment(AppModel.self) private var model
    let on: Bool
    /// Room to leave at the bottom, for the tabs.
    var lift: CGFloat = 20

    /// The clock between sets is at the bottom of the session, and a message shouldn't cover it.
    private var isResting: Bool { model.card == .lifting && model.modal == nil && (model.gym.rest != nil || model.gym.hold != nil) }

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { on ? model.modal : nil }, set: { if on { model.modal = $0 } })) { ModalPage(modal: $0).modifier(Own()) }
            .alert("Something Went Wrong", isPresented: Binding(get: { on && model.problem != nil }, set: { if on, !$0 { model.problem = nil } })) {} message: { Text(model.problem ?? "") }
            .overlay(alignment: .bottom) {
                if on, let n = model.notice {
                    HStack(spacing: 12) {
                        Text(n.words).font(.subheadline.weight(.semibold)).lineLimit(2)
                        if let undo = n.undo { Button("Undo") { undo(); model.notice = nil }.font(.subheadline.weight(.bold)) }
                    }
                    .padding(.horizontal, 18).padding(.vertical, 11).floating(in: .capsule).padding(.bottom, isResting ? max(lift, 118) : lift).padding(.horizontal, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: n) {
                        AccessibilityNotification.Announcement(n.words).post()
                        try? await Task.sleep(for: .seconds(n.undo == nil ? 3 : 6))
                        if !Task.isCancelled, model.notice == n { model.notice = nil }
                    }
                }
            }
            .animation(.smooth(duration: 0.3), value: model.notice)
    }
}

struct ModalPage: View {
    let modal: Modal

    var body: some View {
        switch modal {
        case .settings: SettingsPage()
        case .bring: BringPage()
        case .fitness: FitnessPage()
        case .records: RecordsPage()
        case .predictions: PredictionsPage()
        case .routes: RoutesPage()
        case .route(let id): RoutePage(id: id)
        case .stretches: StretchesPage()
        case .stretch(let id): StretchPage(id: id)
        case .cut(let id): CutStretchPage(run: id)
        case .calendar: CalendarPage()
        case .balance: BalancePage()
        case .plan: PlanPage()
        case .goals: GoalsPage()
        case .muscles: MusclesPage()
        case .health: HealthPage()
        case .routine(let id): RoutinePage(id: id)
        case .exercise(let id): ExercisePage(id: id)
        case .workout(let w): WorkoutPage(workout: w)
        case .share(let id): SharePage(id: id)
        case .edit(let id): EditRunPage(id: id)
        case .fix(let id): EditSessionPage(id: id)
        case .review(let year): ReviewPage(year: year)
        case .builder: BuilderPage()
        case .program(let id): ProgramPage(id: id)
        case .shelf: ShelfPage()
        case .gyms: GymPlacesPage()
        case .body: BodyPage()
        case .report: ReportPage()
        }
    }
}

// MARK: Home

struct HomeSheet: View {
    @Environment(AppModel.self) private var model
    /// Tabs already opened stay alive, so each one is where you left it.
    @State private var seen: Set<AppModel.Tab> = []
    /// Pulled down to only the title and the tabs, the fade has to end right under the title.
    @State private var isLow = false

    var body: some View {
        ZStack(alignment: .bottom) {
            page(.log) { LogView() }
            page(.training) { TrainingView() }
            page(.gym) { GymView() }
            Color.clear.overlay(alignment: .bottom) {
                LinearGradient(stops: [.init(color: .page.opacity(0), location: 0), .init(color: .page.opacity(0.96), location: isLow ? 0.08 : 0.36), .init(color: .page, location: isLow ? 0.12 : 0.55)], startPoint: .top, endPoint: .bottom).frame(height: isLow ? 110 : 136)
            }
            .ignoresSafeArea().allowsHitTesting(false)
            BottomBar()
        }
        .onGeometryChange(for: Bool.self) { $0.size.height < 220 } action: { isLow = $0 }
        .contentMargins(.bottom, 84, for: .scrollContent)
        .onChange(of: model.tab, initial: true) { seen.insert(model.tab) }
    }

    @ViewBuilder private func page(_ tab: AppModel.Tab, @ViewBuilder _ content: () -> some View) -> some View {
        let on = model.tab == tab
        if on || seen.contains(tab) { content().opacity(on ? 1 : 0).allowsHitTesting(on).accessibilityHidden(!on) }
    }
}

/// The tabs in a floating capsule, with Start beside it on every one of them.
private struct BottomBar: View {
    @Environment(AppModel.self) private var model
    @Namespace private var space

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                tab(.log, "Log", "list.bullet.rectangle.portrait.fill")
                tab(.training, "Training", "chart.line.uptrend.xyaxis")
                tab(.gym, "Gym", "dumbbell.fill")
            }
            .padding(4)
            .floating(in: .capsule)
            StartButton()
        }
        .padding(.horizontal, 16).padding(.bottom, 2)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sensoryFeedback(.selection, trigger: model.tab)
    }

    private func tab(_ tab: AppModel.Tab, _ name: String, _ symbol: String) -> some View {
        let on = model.tab == tab
        return Button { withAnimation(.snappy(duration: 0.28)) { model.tab = tab } } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).frame(height: 23)
                Text(name).font(.caption2.weight(.bold)).lineLimit(1)
            }
            .foregroundStyle(on ? Color.accentColor : .primary)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background { if on { Capsule().fill(Color.primary.opacity(0.1)).matchedGeometryEffect(id: "tab", in: space) } }
            .contentShape(.capsule)
        }
        .buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Starts a run or a gym session, or goes back to the one that's going.
private struct StartButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var beat = false

    var body: some View {
        let running = model.recorder.phase != .idle, lifting = !running && model.gym.session != nil, tint: Color = lifting ? .lifting : .running
        Button { model.record() } label: {
            ZStack {
                if running || lifting, !still, !Rehearsal.on {
                    Circle().fill(tint.opacity(0.35)).scaleEffect(beat ? 1.28 : 1).opacity(beat ? 0 : 1)
                        .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: beat)
                        .onAppear { beat = true }.onDisappear { beat = false }
                }
                Circle().fill(tint)
                Image(systemName: running ? (model.recorder.phase == .paused ? "pause.fill" : "figure.run") : lifting ? "dumbbell.fill" : "plus")
                    .font(.system(size: running || lifting ? 23 : 26, weight: .bold)).foregroundStyle(Color.onFill).contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 62, height: 62).contentShape(.circle)
        }
        .buttonStyle(Press())
        .accessibilityLabel(running ? "Go back to your run" : lifting ? "Go back to your gym session" : "Start something")
    }
}

// MARK: The second sheet

struct CardSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Kept while the sheet slides away, so it doesn't leave empty.
    @State private var last: Card?

    var body: some View {
        Group {
            switch model.card ?? last {
            case .run(let id): if model.flight != nil { Fitted { FlightPanel() } } else { RunSheet(id: id).id(id) }
            case .session(let id): SessionSheet(id: id).id(id)
            case .start: Fitted { StartPanel() }
            case .running: Fitted { RunningPanel() }
            case .lifting: LiftingSheet()
            case nil: Color.clear.modifier(Riding(detents: [.height(260)], detent: .constant(.height(260))))
            }
        }
        .onChange(of: model.card, initial: true) { if let card = model.card { last = card } }
        // Closed again before it was all the way up, a sheet can miss that it should go. This makes sure it does.
        .task(id: model.card == nil) {
            while model.card == nil {
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, model.card == nil else { return }
                dismiss()
            }
        }
    }
}

/// A sheet exactly as tall as what's in it.
struct Fitted<Inside: View>: View {
    @ViewBuilder var inside: Inside
    @State private var tall: CGFloat = 260

    var body: some View {
        ScrollView {
            inside.padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 6)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
        .modifier(Riding(detents: [.height(tall)], detent: .constant(.height(tall))))
    }
}

/// A sheet that rides over the map at three heights.
struct Tall<Inside: View>: View {
    @ViewBuilder var inside: Inside
    @State private var detent = Rehearsal.value("--detent") == "large" ? PresentationDetent.large : Stage.half

    var body: some View {
        ScrollView { VStack(spacing: 14) { inside }.padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 24) }
            .modifier(Fading())
            .scrollDismissesKeyboard(.interactively)
            .modifier(Riding(detents: [Stage.low, Stage.half, .large], detent: $detent))
    }
}

// MARK: Behind

/// Everything behind the sheets: the map or the figure, and the few controls that float just above them.
private struct Behind: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    let room: Room
    let hand: MapHand
    @AppStorage("photo") private var photo = false
    @State private var city: Place?

    var body: some View {
        GeometryReader { box in
            let whole = box.size.height + box.safeAreaInsets.top + box.safeAreaInsets.bottom, covered = max(room.home, room.card)
            ZStack(alignment: .bottom) {
                MapCanvas(lines: lines, web: web, fit: fit, frame: key, inset: covered, dot: dot, ends: ends, you: model.card == .running || model.card == .start, photo: photo || model.flight != nil, hand: hand, flight: model.flight,
                          onTap: model.card == nil ? { pick($0) } : nil)
                    .accessibilityHidden(true)
                if gym { BodyStage(covered: covered).transition(.opacity) } else {
                    controls.padding(.horizontal, 12).padding(.bottom, covered + 10)
                        // Nothing to steer once the sheet is all the way up.
                        .opacity(covered > whole * 0.72 ? 0 : 1).animation(.easeOut(duration: 0.18), value: covered > whole * 0.72)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea()
            .animation(.smooth(duration: 0.35), value: gym)
        }
        .task(id: model.ready) { if model.ready, model.runs.isEmpty { city = await Self.city() } }
    }

    private var gym: Bool { model.showsBody }

    private var controls: some View {
        HStack(alignment: .bottom) {
            VStack(spacing: 0) {
                if abs(hand.heading) > 2, abs(hand.heading - 360) > 2 {
                    Button("Face North", systemImage: "location.north.line.fill") { hand.faceNorth() }.frame(width: 48, height: 48).rotationEffect(.degrees(-hand.heading))
                }
                if hand.roamed, model.flight == nil, !fit.isEmpty { Button("Fit to Screen", systemImage: "viewfinder") { hand.recenter += 1 }.frame(width: 48, height: 48) }
            }
            .floating(in: .capsule)
            Spacer()
            if let flight = model.flight {
                if !flight.follows { Button("Follow", systemImage: "video.fill") { flight.follows = true; if !flight.isPlaying { flight.play() } }.frame(width: 48, height: 48).floating(in: .circle) }
            } else {
                VStack(spacing: 0) {
                    Button(photo ? "Show the Map" : "Show Satellite", systemImage: photo ? "map" : "globe.americas") { photo.toggle() }.frame(width: 48, height: 48).contentTransition(.symbolEffect(.replace))
                    Button { hand.tilt() } label: { Text(hand.isFlat ? "3D" : "2D").font(.headline).frame(width: 48, height: 48).contentTransition(.numericText()) }.accessibilityLabel(hand.isFlat ? "Look from the side" : "Look from above")
                }
                .floating(in: .capsule)
            }
        }
        .labelStyle(.iconOnly).font(.title3).foregroundStyle(Color.primary).buttonStyle(Press()).dynamicTypeSize(...DynamicTypeSize.xLarge)
        .sensoryFeedback(.impact(weight: .light), trigger: photo).sensoryFeedback(.impact(weight: .light), trigger: hand.recenter)
        .animation(.snappy, value: hand.roamed)
    }

    // MARK: What's drawn

    private var open: UUID? { if case .run(let id) = model.card { id } else { nil } }
    private var digest: Digest? { open.flatMap { model.digests[$0] } }

    private var lines: [MapLine] {
        if model.recorder.phase != .idle, model.card == .running { return model.recorder.path.count > 1 ? [MapLine(id: "live \(model.recorder.path.count)", path: model.recorder.path, width: 6)] : [] }
        guard let digest, digest.path.count > 1 else { return [] }
        if model.flight != nil { return [MapLine(id: "flight", path: model.flight?.path ?? digest.path, color: UIColor(Color(hex: 0x4FE3A0)), width: 7)] }
        return [MapLine(id: "run", path: digest.path, width: 5.5)]
    }

    private var web: [[Place]] { open == nil && model.card != .running ? model.runs.compactMap { model.digests[$0.id]?.path }.filter { $0.count > 1 } : [] }
    private var ends: [Place] { guard model.flight == nil, let path = digest?.path, let a = path.first, let b = path.last else { return [] }; return [a, b] }

    private var dot: Place? {
        guard model.flight == nil, let finger = model.finger, let digest, digest.distance > 0, digest.path.count > 1 else { return nil }
        let x = finger / digest.distance * Double(digest.path.count - 1), i = min(digest.path.count - 2, max(0, Int(x))), f = min(1, max(0, x - Double(i))), a = digest.path[i], b = digest.path[i + 1]
        return Place(a.latitude + (b.latitude - a.latitude) * f, a.longitude + (b.longitude - a.longitude) * f)
    }

    /// The part of the map worth looking at: the open run, or where you've been running lately.
    private var fit: [Place] {
        if model.card == .running { return model.recorder.path.isEmpty ? [] : model.recorder.path }
        if model.card == .start, let here = model.recorder.here { return [here] }
        if let digest { return digest.path }
        let lately = model.runs.prefix(12).compactMap { model.digests[$0.id]?.path }.filter { $0.count > 1 }
        guard let here = lately.first?.first else {
            // Nothing recorded yet, so it opens on your city.
            return city.map { [Place($0.latitude - 0.045, $0.longitude), Place($0.latitude + 0.045, $0.longitude)] } ?? []
        }
        return lately.filter { $0[0].meters(to: here) < 12_000 }.flatMap { $0 }
    }

    /// The city the phone's time zone is named after, which needs no permission to know.
    private static func city() async -> Place? {
        let zone = TimeZone.current.identifier
        guard zone.contains("/"), let name = zone.split(separator: "/").last?.replacingOccurrences(of: "_", with: " ") else { return nil }
        let ask = MKLocalSearch.Request()
        ask.naturalLanguageQuery = [name, Locale.current.region.flatMap { Locale.current.localizedString(forRegionCode: $0.identifier) }].compactMap { $0 }.joined(separator: ", ")
        ask.resultTypes = .address
        guard let c = try? await MKLocalSearch(request: ask).start().mapItems.first?.placemark.coordinate else { return nil }
        return Place(c.latitude, c.longitude)
    }

    private var key: AnyHashable {
        if model.card == .running { return "running \(model.recorder.path.count / 25)" }
        if model.card == .start, model.recorder.here != nil { return "here" }
        if let open { return open }
        return "home \(model.runs.first?.id.uuidString ?? "") \(model.runs.count / 10) \(city == nil)"
    }

    /// The newest run that passes near a tap.
    private func pick(_ p: Place) {
        let reach = max(25, (hand.map?.camera.centerCoordinateDistance ?? 3000) * 0.012)
        guard let hit = model.runs.first(where: { model.digests[$0.id]?.path.contains { $0.meters(to: p) < reach } ?? false }) else { return }
        model.card = .run(hit.id)
    }
}

/// Your muscles, front and back, where the map would be.
private struct BodyStage: View {
    @Environment(AppModel.self) private var model
    let covered: CGFloat

    var body: some View {
        @Bindable var model = model
        GeometryReader { box in
            let sets = shown
            VStack(spacing: 0) {
                BodyFigure(sets: sets.count, full: sets.full, picked: model.muscle) { m in withAnimation(.snappy) { model.muscle = model.muscle == m ? nil : m } }
                    .padding(.horizontal, 30).padding(.top, box.safeAreaInsets.top + 64).padding(.bottom, 8)
                Group {
                    if let m = model.muscle { Text("\(m.name): \(Show.sets(sets.count[m] ?? 0)) sets") } else { Text(sets.words) }
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).contentTransition(.opacity).padding(.bottom, 14)
            }
            .frame(width: box.size.width, height: max(200, box.size.height - covered))
            .opacity(box.size.height - covered < 170 ? 0 : 1)
        }
        .background { LinearGradient(colors: [Color(0xF7F6FB, 0x1C1928), .page], startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
        .ignoresSafeArea()
    }

    private var shown: (count: [Muscle: Double], full: Double, words: String) {
        switch model.card {
        case .session(let id): (model.session(id).map { Gym.sets([$0]) } ?? [:], 6, "What this session worked")
        case .lifting: (model.gym.session.map { Gym.sets([$0]) } ?? [:], 6, "What you’ve worked so far")
        default: (Gym.sets(model.sessions.filter { $0.start > .now.addingTimeInterval(-7 * 86400) }), 10, "Sets for each muscle, last 7 days")
        }
    }
}
