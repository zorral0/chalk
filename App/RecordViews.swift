import ChalkCore
import SwiftUI

/// What you're about to do: run outside, run on a treadmill, or lift.
struct StartPanel: View {
    @Environment(AppModel.self) private var model
    @State private var straps = false

    var body: some View {
        @Bindable var r = model.recorder
        let today = model.planned(on: .now)
        VStack(spacing: 14) {
            SheetHeader(title: "Start", close: { model.card = nil }) { signal }
            Pills(options: [(false, "Outside"), (true, "Treadmill")], selection: $r.indoor)
            if let w = r.workout {
                HStack(spacing: 12) {
                    Image(systemName: "list.number").font(.title3.weight(.semibold)).foregroundStyle(Color.running)
                    VStack(alignment: .leading, spacing: 1) { Text(w.name).font(.headline); Text(Show.count(w.steps.count, "step")).font(.subheadline).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Remove") { withAnimation(.snappy) { r.workout = nil } }.font(.subheadline.weight(.bold))
                }
                .cardBox(14)
            } else if let plan = today.first(where: { $0.isRun && $0.workout != nil }), let w = plan.workout {
                Button { withAnimation(.snappy) { r.workout = w } } label: { HStack { Image(systemName: "list.number").font(.title3.weight(.semibold)).foregroundStyle(Color.running); VStack(alignment: .leading, spacing: 1) { Text("Follow today’s workout").font(.headline).foregroundStyle(Color.primary); Text("\(plan.title), \(w.name)").font(.subheadline).foregroundStyle(.secondary) }; Spacer(); Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Color.running) }.cardBox(14).contentShape(.rect) }.buttonStyle(Press())
            }
            if r.signal == .off, !r.indoor {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Location is off for Chalk, so it can’t measure a run outside.").font(.subheadline)
                    if let url = URL(string: UIApplication.openSettingsURLString) { Link("Open Settings", destination: url).font(.subheadline.weight(.bold)) }
                }
                .cardBox(14)
            } else if !r.isPrecise, !r.indoor { Text("Precise Location is off, so distances would be far out. Turn it on for Chalk in Settings.").font(.subheadline).cardBox(14) }
            Button { r.begin(); if r.phase != .idle { model.card = .running } } label: { Label("Start Running", systemImage: "figure.run").font(.title3.weight(.bold)).frame(minHeight: 60) }.buttonStyle(WideStyle(tint: .running, filled: true)).disabled(r.signal == .off && !r.indoor)
            Button { straps = true } label: { Label(r.strap.chosen == nil ? "Add a Heart Rate Strap" : strapWords, systemImage: r.strap.state == .connected ? "heart.fill" : "heart").font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(r.strap.state == .connected ? Color.beating : Color(.secondaryLabel)).frame(maxWidth: .infinity, minHeight: 36).contentShape(.rect) }.buttonStyle(Press())
            Divider().padding(.vertical, 2)
            VStack(spacing: 10) {
                HStack { Text("Or lift").font(.headline); Spacer() }
                // In sight at once, two to a row, so none is cut off at the edge. The next day of a program goes first.
                let next = model.nextDay, shown = Array(model.routines.sorted { model.lastDone($0) > model.lastDone($1) }.prefix(next == nil ? 5 : 4))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                    if let next { lift(next.name, "calendar") { model.lift(next) } }
                    ForEach(shown) { t in lift(t.name, "dumbbell.fill") { model.lift(t) } }
                    lift("Nothing Planned", "plus") { model.lift(nil) }
                }
                if model.routines.count > shown.count { Button("All Routines") { model.card = nil; model.tab = .gym }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.lifting).frame(minHeight: 40) }
            }
        }
        .sheet(isPresented: $straps) { StrapPage().own() }
        .onAppear { r.getReady() }.onDisappear { r.standDown() }
        .onChange(of: r.indoor) { r.standDown(); r.getReady() }
        .onChange(of: r.phase) { if r.phase != .idle, model.card == .start { model.card = .running } }
    }

    private var strapWords: String {
        let s = model.recorder.strap
        return switch s.state { case .connected: model.recorder.rate.map { "\(s.chosen?.name ?? "Strap"), \(Show.rate($0))" } ?? "\(s.chosen?.name ?? "Strap") connected"; case .off: "Bluetooth is off"; case .refused: "Bluetooth isn’t allowed"; default: "Looking for \(s.chosen?.name ?? "your strap")" }
    }

    @ViewBuilder private var signal: some View {
        let r = model.recorder
        if !r.indoor, r.signal != .off {
            Image(systemName: r.signal == .good ? "location.fill" : "location").font(.headline).foregroundStyle(r.signal == .good ? AnyShapeStyle(Color.running) : AnyShapeStyle(.secondary)).symbolEffect(.pulse, isActive: r.signal != .good && !Rehearsal.on).frame(width: 46, height: 46).accessibilityLabel(r.signal == .good ? "GPS is ready" : "Looking for GPS")
        }
    }

    private func lift(_ name: String, _ symbol: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Label(name, systemImage: symbol).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(Color.lifting).padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 46).background(Color.lifting.opacity(0.13), in: .capsule).contentShape(.capsule) }.buttonStyle(Press())
    }
}

/// The numbers while you run, large enough to read with your arm swinging.
struct RunningPanel: View {
    @Environment(AppModel.self) private var model
    @State private var drops = false

    var body: some View {
        let r = model.recorder, paused = r.phase == .paused
        VStack(spacing: 16) {
            if let f = r.flash { FlashCard(flash: f).transition(.scale(scale: 0.95).combined(with: .opacity)) } else if let c = r.coach, !c.isOver { CoachCard(coach: c) } else { status(r) }
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Show.number(r.distance / Show.unit, 2)).font(.system(size: 76, weight: .heavy)).monospacedDigit().contentTransition(.numericText(value: r.distance)).animation(.snappy, value: Int(r.distance / 10)).minimumScaleFactor(0.6).lineLimit(1)
                    Text(Show.metric ? "kilometers" : "miles").font(.headline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .top, spacing: 0) {
                TimelineView(.periodic(from: r.start, by: 1)) { t in big(Show.clock(r.clock(at: t.date)), "Time") }
                big(r.pace.map(Show.paceOnly) ?? "–:––", "Pace now /\(Show.unitName)")
                if let rate = r.rate { big("\(Int(rate.rounded()))", "Heart rate", .beating) } else { big(Show.paceOnly(r.distance > 50 ? r.moving / r.distance : 0), "Average /\(Show.unitName)") }
            }
            if !r.indoor, r.distance > 50 {
                let now = r.splitNow
                HStack {
                    Text("\(Show.unitName) \(r.splits.done.count + 1)").fontWeight(.semibold)
                    TimelineView(.periodic(from: r.start, by: 1)) { t in
                        // GPS is a second or two behind the clock above. Anything longer is time you stood still, which a split leaves out.
                        let late = r.clock(at: t.date) - r.moving
                        Text(Show.clock(now.time + (late < 3 ? late : 0))).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let last = r.splits.done.last { Text("Last \(Show.clock(last))").foregroundStyle(.secondary) }
                    if r.climb >= 5 { Label(Show.height(r.climb), systemImage: "arrow.up.right").foregroundStyle(.secondary).labelStyle(.titleAndIcon).padding(.leading, 8) }
                }
                    .font(.subheadline).monospacedDigit().cardBox(13)
            }
            if paused {
                if r.indoor { treadmill(r) }
                HStack(spacing: 12) {
                    Button { withAnimation(.snappy) { r.resume() } } label: { Label("Carry On", systemImage: "play.fill") }.buttonStyle(WideStyle(tint: .running))
                    Button { Task { await r.finish() } } label: { if r.isSaving { ProgressView().tint(Color.onFill) } else { Label("Finish", systemImage: "flag.checkered") } }.buttonStyle(WideStyle(tint: .running, filled: true)).disabled(r.isSaving)
                }
                Button("Throw This Run Away", role: .destructive) { drops = true }.font(.subheadline.weight(.semibold)).frame(minHeight: 40)
                .confirmationDialog("Throw this run away?", isPresented: $drops, titleVisibility: .visible) { Button("Throw It Away", role: .destructive) { r.discard() } } message: { Text("\(Show.distance(r.distance)) will be lost. This can’t be undone.") }
            } else {
                HStack(spacing: 12) {
                    if let c = r.coach, !c.isOver { Button { r.nextStep() } label: { Label("Next Step", systemImage: "forward.end.fill") }.buttonStyle(WideStyle(tint: .running)) } else { Button { r.lap() } label: { Label(r.laps > 0 ? "Lap \(r.laps + 1)" : "Lap", systemImage: "flag.fill") }.buttonStyle(WideStyle(tint: .running)).sensoryFeedback(.impact, trigger: r.laps) }
                    Button { withAnimation(.snappy) { r.pause() } } label: { Label("Pause", systemImage: "pause.fill") }.buttonStyle(WideStyle(tint: .running, filled: true))
                }
            }
        }
        .animation(.snappy(duration: 0.3), value: r.flash)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func status(_ r: Recorder) -> some View {
        HStack(spacing: 8) {
            Circle().fill(r.phase == .paused ? Color.secondary : r.signal == .good || r.indoor ? .running : .orange).frame(width: 9, height: 9)
            Text(r.phase == .paused ? "Paused" : r.indoor ? "From your steps" : r.signal == .good ? "Recording" : r.signal == .off ? "Location is off" : r.signal == .lost ? "Lost GPS, still timing" : "Looking for GPS").font(.headline)
            Spacer()
            Button("Put Away", systemImage: "chevron.down") { model.card = nil }.buttonStyle(RoundStyle(size: 38))
        }
    }

    private func big(_ value: String, _ name: String, _ tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) { Text(value).font(.system(.title, weight: .bold)).monospacedDigit().foregroundStyle(tint ?? .primary).lineLimit(1).minimumScaleFactor(0.7); Text(name).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func treadmill(_ r: Recorder) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) { Text("What did the treadmill say?").font(.subheadline.weight(.semibold)); Text(Show.distance(r.distance)).font(.title3.weight(.bold)).monospacedDigit() }
            Spacer()
            Button("Less", systemImage: "minus") { r.correct(max(0, r.distance - Show.unit * 0.05)) }.buttonStyle(RoundStyle(fill: .well)).buttonRepeatBehavior(.enabled)
            Button("More", systemImage: "plus") { r.correct(r.distance + Show.unit * 0.05) }.buttonStyle(RoundStyle(fill: .well)).buttonRepeatBehavior(.enabled)
        }
        .cardBox(14)
    }
}

private struct FlashCard: View {
    var flash: Recorder.Flash
    var body: some View {
        HStack(alignment: .firstTextBaseline) { Text(flash.title).font(.title3.weight(.heavy)); Spacer(); Text(flash.detail).font(.title3.weight(.bold)).monospacedDigit() }
            .foregroundStyle(Color.onFill).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 62).background(Color.running, in: .rect(cornerRadius: 20)).accessibilityElement(children: .combine)
    }
}

/// The part of the workout you're in, and what's after it.
private struct CoachCard: View {
    @Environment(AppModel.self) private var model
    var coach: Coach

    var body: some View {
        let r = model.recorder
        TimelineView(.periodic(from: r.start, by: 1)) { t in
            let clock = r.clock(at: t.date), left = coach.left(distance: r.distance, time: clock), hard = coach.step?.kind == .work
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Text(coach.step?.name ?? "").font(.title3.weight(.heavy))
                    if let p = coach.step?.pace { Text("\(Show.paceOnly(p.lowerBound))–\(Show.pace(p.upperBound))").font(.subheadline.weight(.semibold)).opacity(0.75) }
                    Spacer()
                    Text(words(left?.goal)).font(.title2.weight(.heavy)).contentTransition(.numericText())
                }
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                GeometryReader { b in Capsule().fill(.primary.opacity(0.15)); Capsule().frame(width: max(6, b.size.width * (left?.done ?? 0))).animation(.linear(duration: 1), value: left?.done) }.frame(height: 6)
                HStack {
                    if let n = coach.next { Text("Then \(n.name.lowercased()), \(n.goalWords)") } else { Text("Last step") }
                    Spacer()
                    if hard, let p = coach.step?.pace, let now = r.pace { Text(now < p.lowerBound - 0.004 ? "A bit fast" : now > p.upperBound + 0.004 ? "A bit slow" : "On pace").fontWeight(.bold) }
                }
                .font(.subheadline)
            }
            .foregroundStyle(hard ? Color.onFill : .primary).padding(16).background(hard ? Color.running : .card, in: .rect(cornerRadius: 20))
        }
        .accessibilityElement(children: .combine)
    }

    private func words(_ g: Step.Goal?) -> String { switch g { case .distance(let d): "\(Int(d.rounded())) m"; case .time(let t): Show.clock(t); default: "" } }
}
