import ChalkCore
import SwiftUI
import WatchKit

/// A gym session from the first set to the summary, with the live numbers put into the plain views.
struct GymScreens: View {
    @Environment(GymRecorder.self) private var gym
    @Environment(PhoneLink.self) private var link

    var body: some View {
        switch gym.phase {
        case .idle: EmptyView()
        case .lifting: GymPages()
        case .asking: EffortPage(tint: .lifting) { gym.save(effort: $0) }.pagePadding()
        case .over:
            if let s = gym.summary {
                ScrollView { GymSummaryBody(session: s, bests: gym.summaryBests, before: gym.summaryBefore, place: link.place, isSent: link.waiting == 0) { gym.close() }.padding(.horizontal, 8) }
            }
        }
    }
}

/// The set you're on, with the controls on one side, and the numbers and your music on the other. The Crown is busy with reps and weight here, so pages turn with a swipe.
private struct GymPages: View {
    @Environment(GymRecorder.self) private var gym
    @Environment(PhoneLink.self) private var link
    @Environment(\.isLuminanceReduced) private var isDim
    @State private var side = Side.floor
    @State private var sheet: Sheet?
    @State private var isEnding = false

    private enum Side { case controls, floor, numbers, music }
    private enum Sheet: Identifiable {
        case more, everything, add, swap, how, rest
        var id: Self { self }
    }

    var body: some View {
        TabView(selection: $side) {
            GymControlsPage(all: { sheet = .everything }, add: { sheet = .add }, end: { isEnding = true }, lock: { WKInterfaceDevice.current().enableWaterLock(); side = .floor }).pagePadding().tag(Side.controls)
            floor.pagePadding().tag(Side.floor)
            TimelineView(.periodic(from: gym.flow?.session.start ?? .now, by: 1)) { t in GymNumbersPage(face: face(at: t.date)).pagePadding() }.tag(Side.numbers)
            NowPlayingView().tag(Side.music)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .overlay { if let best = gym.flash { FeatPage(best: best).pagePadding().background(Color.black.ignoresSafeArea()).onTapGesture { gym.hideFlash() } } }
        .transaction { if isDim { $0.animation = nil } }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if side == .floor {
                    if gym.before != nil { Button("Undo", systemImage: "arrow.uturn.backward") { gym.undo() } } else if gym.flow?.lift != nil { Button("More", systemImage: "ellipsis") { sheet = .more } }
                }
            }
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .more: more
            case .everything: everything
            case .add: ExercisePicker(title: "Add") { e in gym.stopHolding(); gym.change { $0.add(e) }; sheet = nil }
            case .swap: ExercisePicker(title: "Swap", instead: gym.flow?.block?.exercise) { e in gym.stopHolding(); gym.change { $0.swap(to: e) }; sheet = nil }
            case .how: ScrollView { if let e = gym.flow?.block?.exercise { HowBody(exercise: e, last: gym.flow?.lastSets(e.id) ?? []).padding(.horizontal, 6) } }
            case .rest: RestTimePage(seconds: gym.flow?.restTime ?? 120) { t in gym.change { $0.setRest(t) }; sheet = nil }.pagePadding()
            }
        }
        .confirmationDialog("End this session?", isPresented: $isEnding) {
            if gym.flow?.hasDone ?? false { Button("Save Session") { gym.end() } }
            Button("Delete Session", role: .destructive) { gym.delete() }
            Button("Keep Lifting", role: .cancel) {}
        }
    }

    @ViewBuilder private var floor: some View {
        if let flow = gym.flow {
            if let rest = flow.rest, !flow.isFixing, let block = flow.block, let lift = flow.lift {
                TimelineView(.periodic(from: rest.start, by: 1)) { t in
                    RestPage(left: max(0, rest.end.timeIntervalSince(t.date)), whole: rest.end.timeIntervalSince(rest.start), exercise: block.exercise.name, name: flow.setName, next: lift.words(block.exercise.kind),
                             plates: flow.plates(lift), rate: gym.rate(at: t.date), asks: flow.asksLeft, hint: flow.hint.map { "\($0.isLighter ? "Lighter" : "Heavier"): \(Lift(kilograms: $0.kilograms, reps: $0.reps).words(block.exercise.kind))" }, isShown: isShown,
                             tell: { gym.left($0) }, useHint: { gym.change { $0.useHint() } }, longer: { gym.restLonger() }, skip: { gym.endRest() })
                }
            } else if let block = flow.block, let lift = flow.lift {
                SetPage(exercise: block.exercise, name: flow.isFixing ? "Fixing a set" : flow.setName, lift: lift, last: flow.isFixing ? nil : flow.lastTime, goal: flow.goal, isFixing: flow.isFixing, plates: flow.plates(lift), weights: flow.weights, isShown: isShown, holding: gym.holding,
                        turnReps: { n in gym.change { $0.turn(reps: n) } }, turnWeight: { w in gym.change { $0.turn(kilograms: w) } }, turnSeconds: { s in gym.change { $0.turn(seconds: s) } }, turnMeters: { m in gym.change { $0.turn(meters: m) } },
                        hold: { gym.startHolding() }, done: { gym.done() })
                .id(lift.id)
            } else {
                TimelineView(.everyMinute) { t in GymPausePage(sets: flow.doneSets, time: t.date.timeIntervalSince(flow.session.start), isShown: isShown, add: { sheet = .add }, end: { gym.end() }) }
            }
        }
    }

    /// Only the page in front listens for a pinch, or it could tick off a set you can't see.
    private var isShown: Bool { side == .floor && gym.flash == nil }

    private func face(at now: Date) -> GymFace {
        let flow = gym.flow
        return GymFace(time: flow.map { now.timeIntervalSince($0.session.start) } ?? 0, sets: flow?.doneSets ?? 0, planned: flow?.plannedSets ?? 0, volume: flow?.volume ?? 0, rate: gym.rate(at: now), highest: link.news.body.highest, board: gym.board)
    }

    private var more: some View {
        NavigationStack {
            ScrollView {
                if let flow = gym.flow {
                    GymMenuBody(flow: flow, change: { how in gym.stopHolding(); gym.change(how); sheet = nil }, open: { door in sheet = switch door { case .how: .how; case .rest: .rest; case .swap: .swap } })
                        .padding(.horizontal, 6)
                }
            }
            .navigationTitle(gym.flow?.block?.exercise.name ?? "Gym")
        }
    }

    private var everything: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let flow = gym.flow {
                        let rounds = flow.session.groups
                        ForEach(Array(flow.session.blocks.enumerated()), id: \.element.id) { b, block in
                            BlockRows(block: block, isSkipped: flow.isSkipped(b), current: flow.at?.block == b ? flow.at?.lift : nil, round: block.group.flatMap { rounds[$0] }.map { String(UnicodeScalar(UInt8(65 + $0 % 26))) },
                                      open: { i in gym.stopHolding(); gym.change { $0.go(to: .init(block: b, lift: i)); if !$0.isFixing { $0.endRest() } }; sheet = nil },
                                      add: { gym.stopHolding(); gym.change { $0.addSet(to: b); $0.endRest() }; sheet = nil })
                        }
                    }
                }
                .padding(.horizontal, 6)
            }
            .navigationTitle("All Sets")
        }
    }
}

/// Finds an exercise: ones like the one it's for, the ones you've done before, then by muscle.
private struct ExercisePicker: View {
    @Environment(PhoneLink.self) private var link
    var title: String
    /// The exercise it takes the place of.
    var instead: Exercise?
    var pick: (Exercise) -> Void

    var body: some View {
        NavigationStack {
            List {
                if let instead {
                    Section("Much the same") { ForEach(instead.similar(in: link.news.exercises, having: link.news.place.map { $0.gear.union([.none]) }).prefix(5)) { row($0) } }
                }
                let recent = link.news.exercises.filter { link.news.last[$0.id] != nil }.sorted { $0.name < $1.name }
                if !recent.isEmpty { NavigationLink("Done Before") { list("Done Before", recent) } }
                ForEach(Muscle.allCases, id: \.self) { m in
                    let some = link.news.exercises.filter { $0.main.contains(m) }
                    if !some.isEmpty { NavigationLink(m.name) { list(m.name, some.sorted { $0.name < $1.name }) } }
                }
            }
            .navigationTitle(title)
        }
    }

    private func list(_ name: String, _ all: [Exercise]) -> some View {
        List(all) { row($0) }.navigationTitle(name)
    }

    private func row(_ e: Exercise) -> some View {
        Button { pick(e) } label: {
            HStack(spacing: 8) {
                MoveIcon(exercise: e, size: 34)
                VStack(alignment: .leading, spacing: 0) {
                    Text(e.name).fontWeight(.semibold).lineLimit(2).minimumScaleFactor(0.8)
                    if let last = link.fresh.last[e.id]?.first { Text("Last \(last.words(e.kind))").font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
                }
            }
        }
    }
}
