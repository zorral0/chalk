import ChalkCore
import SwiftUI
import WatchKit

/// A run from the countdown to the summary, with the live numbers put into the plain views.
struct RunScreens: View {
    @Environment(RunRecorder.self) private var run
    @Environment(PhoneLink.self) private var link

    var body: some View {
        Group {
            switch run.phase {
            case .idle: EmptyView()
            case .ready: ready
            case .running, .paused: RunPages()
            case .correcting: CorrectPage(meters: run.distance, isIndoor: run.isIndoor) { run.correct($0) }.pagePadding()
            case .asking: EffortPage(tint: .running) { run.save(effort: $0) }.pagePadding()
            case .over: over
            }
        }
    }

    private var ready: some View {
        ReadyPage(count: run.count, note: note, isFound: run.isIndoor || run.signal == .good, aim: run.plan.aim) { run.go() }
            .pagePadding()
            .navigationTitle(run.name.isEmpty ? (run.isIndoor ? "Treadmill" : "Run") : run.name)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { run.cancel() } } }
    }

    private var note: String {
        if run.isIndoor { return "Distance comes from your steps" }
        switch run.signal {
        case .off: return "Location is off. Distance comes from your steps."
        case .good: return "GPS is ready"
        default: return run.count == nil ? "Getting ready" : "Finding GPS"
        }
    }

    @ViewBuilder private var over: some View {
        if let s = run.summary {
            ScrollView { RunSummaryBody(summary: s, place: link.place, isSent: link.waiting == 0) { run.close() }.padding(.horizontal, 8) }
        } else { ProgressView() }
    }
}

/// The pages you turn with the Crown, with the controls on one side and your music on the other.
private struct RunPages: View {
    @Environment(RunRecorder.self) private var run
    @Environment(PhoneLink.self) private var link
    @Environment(\.isLuminanceReduced) private var isDim
    @State private var side = Side.pages
    @State private var page: Page?
    /// Where you were before a stretch took over.
    @State private var before: Page?
    @State private var isEnding = false

    private enum Side { case controls, pages, music }
    private enum Page: Hashable { case step, stretch, chase, own(Screen.ID) }

    var body: some View {
        TabView(selection: $side) {
            // One clock for every page, on the second, so nothing on screen changes more often than that.
            TimelineView(.periodic(from: run.start, by: 1)) { t in
                ControlsPage(face: face(at: t.date), hasSteps: hasSteps, pause: { run.togglePause() }, lap: { run.touch(.lap); side = .pages }, end: { isEnding = true }, lock: { WKInterfaceDevice.current().enableWaterLock(); side = .pages }).pagePadding()
            }
            .tag(Side.controls)
            TimelineView(.periodic(from: run.start, by: 1)) { t in
                let face = face(at: t.date)
                TabView(selection: shown) { ForEach(pages, id: \.self) { p in self.page(p, face).tag(p) } }.tabViewStyle(.verticalPage)
            }
            .tag(Side.pages)
            NowPlayingView().tag(Side.music)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .overlay { if let flash = run.flash { FlashPage(what: flash.what).pagePadding().background(Color.black.ignoresSafeArea())
            // A split often lands right on the line where you want a lap, so tapping twice still counts here.
            .onTapGesture(count: 2) { act(link.setup.doubleTap) }.onTapGesture { run.hideFlash() } } }
        .navigationTitle(title)
        // With the wrist down nothing moves. The numbers just change.
        .transaction { if isDim { $0.animation = nil } }
        .onChange(of: run.phase) { if !run.pausedItself { side = run.phase == .paused ? .controls : .pages } }
        .onChange(of: run.stretch?.stretch.id) { old, new in
            // A stretch shows itself, and gives your page back at the end.
            if new != nil, old == nil { before = page; page = .stretch; side = .pages } else if new == nil, page == .stretch { page = before }
        }
        .confirmationDialog("End this run?", isPresented: $isEnding) {
            Button("Save Run") { run.end() }
            Button("Delete Run", role: .destructive) { run.delete() }
            Button("Keep Running", role: .cancel) {}
        }
    }

    private var hasSteps: Bool { run.coach.map { !$0.isOver } ?? false }

    private var pages: [Page] {
        let own = link.setup.screens.isEmpty ? Screen.usual : link.setup.screens
        var all: [Page] = own.filter { !run.isIndoor || ($0.kind != .map && $0.kind != .hills) }.map { .own($0.id) }
        if run.plan.chase != nil { all.insert(.chase, at: 0) }
        if run.coach != nil { all.insert(.step, at: 0) }
        if run.stretch != nil { all.insert(.stretch, at: 0) }
        return all
    }

    private var shown: Binding<Page> { Binding(get: { let all = pages; return page.flatMap { all.contains($0) ? $0 : nil } ?? all[0] }, set: { page = $0 }) }

    private func turn() {
        let all = pages, i = all.firstIndex(of: shown.wrappedValue) ?? 0
        withAnimation { page = all[(i + 1) % all.count] }
    }

    private func act(_ touch: Setup.Touch) { if touch == .page { turn() } else { run.touch(touch) } }

    @ViewBuilder private func page(_ p: Page, _ face: RunFace) -> some View {
        let isShown = side == .pages && p == shown.wrappedValue
        Group {
            switch p {
            case .step: if let coach = run.coach { stripped(face, isShown) { StepPage(coach: coach, face: face) } }
            case .chase: stripped(face, isShown) { ChasePage(face: face) }
            case .stretch:
                if let f = run.stretch {
                    stripped(face, isShown) { StretchPage(name: f.stretch.name, time: f.time(at: face.date.timeIntervalSince1970) ?? 0, lead: f.lead, best: f.best?.time, left: f.left ?? 0, length: f.stretch.distance) }
                }
            case .own(let id):
                if let s = (link.setup.screens.isEmpty ? Screen.usual : link.setup.screens).first(where: { $0.id == id }) {
                    switch s.kind {
                    case .numbers: stripped(face, isShown) { NumbersPage(face: face, fields: s.fields) }
                    case .heart: HeartPage(face: face).pagePadding()
                    case .laps: stripped(face, isShown) { BarsPage.laps(face) }
                    case .splits: BarsPage.splits(face).pagePadding()
                    case .hills: HillsPage(face: face).pagePadding()
                    case .map: MapPage(path: run.path, way: run.plan.way?.path ?? [], here: run.here, home: face.figure(.home), isDim: isDim).ignoresSafeArea()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onTapGesture(count: 2) { act(link.setup.doubleTap) }
    }

    /// A page with the lap you're in along the bottom.
    private func stripped(_ face: RunFace, _ isShown: Bool, @ViewBuilder _ inside: () -> some View) -> some View {
        VStack(spacing: 4) {
            inside()
            LapStrip(face: face, touch: link.setup.pinch, next: run.coach?.next, isWorkout: hasSteps) { act(link.setup.pinch == .nothing ? .lap : link.setup.pinch) }
                .handGestureShortcut(.primaryAction, isEnabled: isShown && link.setup.pinch != .nothing)
        }
        .pagePadding()
    }

    private var title: String {
        if run.phase == .paused { return "Paused" }
        switch run.signal {
        case .finding where !run.isIndoor: return "No GPS yet"
        case .lost: return "GPS lost"
        default: return ""
        }
    }

    private func face(at now: Date) -> RunFace {
        let here = run.splitNow, device = WKInterfaceDevice.current()
        if !device.isBatteryMonitoringEnabled { device.isBatteryMonitoringEnabled = true }
        return RunFace(board: run.board, time: run.clock(at: now), date: now, isPaused: run.phase == .paused, highest: link.news.body.highest, splits: run.splits.done, splitEvery: run.splits.unit,
                       hereDistance: here.distance, hereTime: here.time, chase: run.plan.chase, goal: run.plan.distance, home: run.here.flatMap { h in run.path.first.map { h.meters(to: $0) } },
                       battery: device.batteryLevel >= 0 ? Double(device.batteryLevel) : nil)
    }
}

extension PhoneLink {
    /// Where the last recording is, in a few words.
    var place: String { waiting == 0 ? "Saved on your iPhone" : waiting == 1 ? "Saved here. Goes to your iPhone when it’s near." : "\(waiting) saved here. They go to your iPhone when it’s near." }
}

extension View {
    func pagePadding() -> some View { padding(.horizontal, 8).padding(.bottom, 4) }
}
