import ChalkCore
import SwiftUI
import WatchKit

@main struct ChalkWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchDelegate

    var body: some Scene {
        WindowGroup {
            WatchRoot().environment(RunRecorder.shared).environment(GymRecorder.shared).environment(PhoneLink.shared).tint(.running)
        }
        .backgroundTask(.watchConnectivity) { await PhoneLink.shared.takeIn() }
    }
}

final class WatchDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        PhoneLink.shared.start()
        Task { await Comeback.look() }
    }
    func applicationDidBecomeActive() { PhoneLink.shared.send() }
    /// watchOS reopens the app here if it was closed in the middle of a workout.
    func handleActiveWorkoutRecovery() { Task { await Comeback.look() } }
}

/// Finds what was going on when the app was closed, carries on with it if that still makes sense, and puts the rest away.
@MainActor enum Comeback {
    private static var isLooking = false

    static func look() async {
        guard !isLooking else { return }
        // Already carrying on, and only Apple Health's part is still missing.
        guard RunRecorder.shared.phase == .idle, GymRecorder.shared.phase == .idle else { _ = await Vitals.shared.recover(); return }
        isLooking = true
        defer { isLooking = false }
        let open = Recording.all().filter { !$0.about.isFinished }.sorted { $0.about.changed > $1.about.changed }
        var kept: UUID?
        if let last = open.first, last.about.ended == nil {
            let isLive = await Vitals.shared.recover(), age = -last.about.changed.timeIntervalSinceNow
            // Something may have been started while watchOS was looking.
            guard RunRecorder.shared.phase == .idle, GymRecorder.shared.phase == .idle else { return }
            if last.about.gym != nil, isLive || age < 3 * 3600 {
                GymRecorder.shared.recover(last, withHealth: isLive)
                kept = last.id
            } else if last.about.run != nil, isLive || age < 600 {
                RunRecorder.shared.recover(last, withHealth: isLive)
                kept = last.id
            } else if isLive { Vitals.shared.discard() }
        } else if let last = open.first, let ended = last.about.ended, await Vitals.shared.recover() {
            // It was closed while asking how that felt, with everything measured, so Apple Health gets it all the same.
            let start = last.about.run?.start ?? last.about.gym?.session.start ?? ended
            await Vitals.shared.save(last.id, start: start, end: ended, route: last.fixes, effort: nil)
        }
        // Cut off for good. That's as finished as they will get.
        for r in open where r.id != kept { if r.isEmpty { r.delete() } else { r.finish() } }
        PhoneLink.shared.send()
    }
}

struct WatchRoot: View {
    @Environment(RunRecorder.self) private var run
    @Environment(GymRecorder.self) private var gym
    @Environment(PhoneLink.self) private var link
    @Environment(\.scenePhase) private var scene
    @State private var saysHealthIsOff = false
    @State private var way: [Door] = []
    @State private var recipe = Recipe.kept

    var body: some View {
        NavigationStack(path: $way) {
            Group {
                if run.phase != .idle { RunScreens() } else if gym.phase != .idle { GymScreens() } else {
                    ScrollView {
                        StartBody(today: link.fresh.today(), routines: link.news.routines, next: link.fresh.coming?.first, week: link.news.week, problem: run.problem ?? gym.problem, waiting: link.waiting, signal: run.signal,
                                  hasMarks: !link.news.marks.isEmpty, hasWays: !link.news.ways.isEmpty, run: go, open: { way.append($0) }, lift: { run.coolDown(); gym.start($0) })
                        .padding(.horizontal, 6)
                    }
                    .navigationTitle("Chalk")
                    .task { await Vitals.shared.ask(); warm() }
                }
            }
            .navigationDestination(for: Door.self, destination: behind)
        }
        .onChange(of: scene) { if scene == .active { warm() } else if scene == .background { run.coolDown() } }
        .onChange(of: isRecording) {
            guard isRecording else { return }
            Task { await Vitals.shared.ask(); saysHealthIsOff = Vitals.shared.shouldSayItIsOff() }
        }
        .alert("Apple Health Is Off", isPresented: $saysHealthIsOff) { Button("OK") {} } message: {
            Text("Chalk still records everything, but there’s no heart rate, and the rest clock can’t tap you once the screen sleeps.")
        }
    }

    private var isRecording: Bool { run.phase == .running || gym.phase == .lifting }
    /// GPS starts looking while you're still choosing, so a run can begin right away.
    private func warm() { if run.phase == .idle, gym.phase == .idle, scene == .active { run.warmUp() } }

    private func go(_ plan: RunPlan) {
        way = []
        run.getReady(plan)
    }

    @ViewBuilder private func behind(_ door: Door) -> some View {
        let open: (Door) -> Void = { way.append($0) }, setup = Binding(get: { link.setup }, set: { new in link.change { $0 = new } })
        switch door {
        case .goal: page("Goal") { GoalBody(run: go, open: open) }
        case .dial(let isTime): DialPage(isTime: isTime, run: go).pagePadding().navigationTitle("Goal")
        case .race: page("Race Yourself") { RaceBody(marks: link.news.marks, open: open) }
        case .mark(let d): if let m = link.news.marks.first(where: { $0.distance == d }) { MarkPage(mark: m, run: go).pagePadding().navigationTitle("Beat") }
        case .ways: page("Routes") { WaysBody(ways: link.news.ways, open: open) }
        case .way(let id): if let w = link.news.ways.first(where: { $0.id == id }) { page("Route") { WayBody(way: w, run: go) } }
        case .intervals: page("Intervals") { IntervalsBody(recipe: $recipe, run: go) }.onChange(of: recipe) { recipe.keep() }
        case .settings: page("Settings") { SetupBody(setup: setup, open: open); if !link.news.timed.isEmpty { Row("Your Stretches", Show.count(link.news.timed.count, "stretch", "stretches"), "flag.checkered") { open(.stretches) } } }
        case .pages: PagesList(setup: setup, open: open)
        case .page(let id):
            if let i = link.setup.screens.firstIndex(where: { $0.id == id }) {
                page("Numbers") { PageBody(screen: setup.screens[i], open: open) { way.removeLast(); link.change { $0.screens.removeAll { $0.id == id } } } }
            }
        case .field(let id, let at):
            if let s = link.setup.screens.first(where: { $0.id == id }) {
                page("Number") {
                    FieldBody(chosen: s.fields.indices.contains(at) ? s.fields[at] : nil, canRemove: s.fields.count > 1) { f in
                        way.removeLast()
                        link.change { new in
                            guard let i = new.screens.firstIndex(where: { $0.id == id }), new.screens[i].fields.indices.contains(at) else { return }
                            if let f { new.screens[i].fields[at] = f } else { new.screens[i].fields.remove(at: at) }
                        }
                    }
                }
            }
        case .alerts: page("Alerts") { AlertsBody(alerts: setup.alerts, highest: link.news.body.highest) }
        case .stretches: page("Stretches") { StretchesBody(timed: link.news.timed) }
        }
    }

    private func page(_ title: String, @ViewBuilder _ inside: () -> some View) -> some View {
        ScrollView { VStack(spacing: 6) { inside() }.padding(.horizontal, 6) }.navigationTitle(title)
    }
}

extension Recipe {
    /// The one you built last, so it's there again next week.
    static var kept: Recipe { UserDefaults.standard.data(forKey: "recipe").flatMap { try? JSONDecoder().decode(Recipe.self, from: $0) } ?? Recipe() }
    func keep() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "recipe") }
}
