import ChalkCore
import SwiftUI

/// Logging a gym session as it happens: every exercise along the top, a row for each set with last time beside it, big keys for tired hands, and the rest clock.
struct LiftingSheet: View {
    @Environment(AppModel.self) private var model
    @State private var box: Box?
    @State private var adds = false
    @State private var swaps: UUID?
    @State private var notes: UUID?
    @State private var orders = false
    @State private var ends = false
    @State private var drops = false
    @State private var empty = false
    @State private var here: UUID?
    @State private var detent = PresentationDetent.large

    /// The box being typed in.
    struct Box: Hashable { enum Field { case weight, reps, time, far }; var block, lift: UUID; var field: Field }

    var body: some View {
        let g = model.gym
        ZStack(alignment: .bottom) {
            if let s = g.session {
                VStack(spacing: 0) {
                    header(s).padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 10)
                    ScrollViewReader { reader in
                        ScrollView {
                            VStack(spacing: 14) {
                                ForEach(s.blocks) { b in BlockCard(block: b, session: s, box: $box, swaps: $swaps, notes: $notes, orders: $orders).id(b.id) }
                                if s.blocks.isEmpty { Nothing(symbol: "dumbbell", title: "Nothing Here Yet", words: "Add what you’re about to do.").cardBox(24) }
                                Button { box = nil; adds = true } label: { Label("Add Exercises", systemImage: "plus") }.buttonStyle(WideStyle(tint: .lifting, filled: s.blocks.isEmpty))
                                foot(g)
                            }
                            .scrollTargetLayout()
                            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, box != nil ? 390 : g.rest != nil || g.hold != nil ? 130 : 30)
                        }
                        .modifier(Fading())
                        .scrollDismissesKeyboard(.immediately)
                        // The first one that's mostly in sight is the one you're at.
                        .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.35) { ids in if box == nil, let first = s.blocks.first(where: { ids.contains($0.id) }) { here = first.id } }
                        .onChange(of: box) { if let box { here = box.block; withAnimation(.smooth) { reader.scrollTo(box.lift, anchor: UnitPoint(x: 0.5, y: 0.2)) } } }
                        .onChange(of: g.goto) { if let to = g.goto { withAnimation(.smooth(duration: 0.45)) { reader.scrollTo(to, anchor: .top) }; here = to; g.goto = nil } }
                    }
                }
                VStack(spacing: 10) {
                    if let h = g.hold { HoldStrip(hold: h, name: g.block(h.block)?.exercise.name ?? "").padding(.horizontal, 12).transition(.move(edge: .bottom).combined(with: .opacity)) } else if let r = g.rest, box == nil || r.end > .now { RestStrip(rest: r, isBrief: box != nil).padding(.horizontal, 12).transition(.move(edge: .bottom).combined(with: .opacity)) }
                    if let box, let b = s.blocks.first(where: { $0.id == box.block }), let l = b.lifts.first(where: { $0.id == box.lift }) {
                        KeyPad(block: b, lift: l, field: box.field, move: { self.box = $0 }).id(box).transition(.move(edge: .bottom))
                    }
                }
                .frame(maxWidth: .infinity)
                // What scrolls under a strip fades out, so the two can be told apart.
                .background(alignment: .bottom) { if box == nil, g.rest != nil || g.hold != nil { LinearGradient(stops: [.init(color: .page.opacity(0), location: 0), .init(color: .page.opacity(0.94), location: 0.45), .init(color: .page, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 150).offset(y: 40).allowsHitTesting(false).ignoresSafeArea() } }
                .animation(.snappy(duration: 0.28), value: box == nil).animation(.snappy, value: g.rest?.start).animation(.snappy, value: g.hold)
            }
        }
        .overlay(alignment: .top) { if let n = g.news { NewsStrip(news: n).padding(.horizontal, 12).padding(.top, 14).transition(.move(edge: .top).combined(with: .opacity)).onTapGesture { g.hideNews() } } }
        .modifier(Riding(detents: [Stage.low, Stage.half, .large], detent: $detent))
        .tint(.lifting)
        .sheet(isPresented: $adds) { ExercisePicker(many: true) { e in g.add(e); adds = false }.own() }
        .sheet(item: Binding(get: { swaps.map(ID.init) }, set: { swaps = $0?.id })) { x in ExercisePicker(title: "Do This Instead", near: g.block(x.id)?.exercise) { e in if let e = e.first { withAnimation { g.swap(x.id, to: e) } }; swaps = nil }.own() }
        .sheet(item: Binding(get: { notes.map(ID.init) }, set: { notes = $0?.id })) { x in NotePage(block: x.id).own() }
        .sheet(isPresented: $orders) { OrderPage().own() }
        .sheet(isPresented: $ends) { EndSession().own() }
        .onAppear { if Rehearsal.value("--detent") == nil { detent = .large }; rehearse() }
    }

    private struct ID: Identifiable { let id: UUID }

    private func rehearse() {
        #if DEBUG
        guard let b = model.gym.session?.blocks.first, let l = b.lifts.first(where: { $0.done == nil }) ?? b.lifts.last else { return }
        switch Rehearsal.value("--shows") {
        case "weight": box = Box(block: b.id, lift: l.id, field: .weight)
        case "reps": box = Box(block: b.id, lift: l.id, field: .reps)
        case "add": adds = true
        case "swap": swaps = b.id
        case "note": notes = b.id
        case "order": orders = true
        case "end": ends = true
        default: break
        }
        #endif
    }

    private func header(_ s: GymSession) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button("Put Away", systemImage: "chevron.down") { model.card = nil }.buttonStyle(RoundStyle())
                VStack(spacing: 1) {
                    TextField("Name", text: Binding(get: { s.name }, set: { model.gym.rename($0) })).font(.title2.weight(.heavy)).multilineTextAlignment(.center).submitLabel(.done)
                    TimelineView(.periodic(from: s.start, by: 1)) { t in Text("\(Show.clock(t.date.timeIntervalSince(s.start))) · \(model.gym.done) of \(model.gym.planned) sets").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                }
                Button("Finish") { box = nil; model.gym.done == 0 ? (empty = true) : (ends = true) }.font(.subheadline.weight(.bold)).foregroundStyle(Color.onFill).padding(.horizontal, 16).frame(height: 40).background(Color.lifting, in: .capsule).buttonStyle(Press()).fixedSize()
                    .confirmationDialog("No sets are ticked", isPresented: $empty, titleVisibility: .visible) { Button("Throw It Away", role: .destructive) { model.gym.discard() } } message: { Text("There’s nothing to keep yet. Tick a set, or throw this session away.") }
            }
            if !s.blocks.isEmpty { Strip(session: s, here: here) { model.gym.goto = $0; box = nil } }
        }
    }

    private func foot(_ g: GymFloor) -> some View {
        VStack(spacing: 2) {
            if model.you.gyms.count > 1 {
                Menu {
                    Picker("Where you are", selection: Binding(get: { g.place.id }, set: { g.go(to: $0) })) { ForEach(model.you.gyms) { Text($0.name).tag($0.id) } }
                } label: { HStack(spacing: 5) { Image(systemName: "mappin.and.ellipse"); Text("At \(g.place.name)"); Image(systemName: "chevron.up.chevron.down").imageScale(.small) }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(.rect) }
            }
            Button("Throw This Session Away", role: .destructive) { g.done == 0 ? g.discard() : (drops = true) }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                .confirmationDialog("Throw this session away?", isPresented: $drops, titleVisibility: .visible) { Button("Throw It Away", role: .destructive) { g.discard() } } message: { Text("\(Show.count(g.done, "set")) will be lost.") }
        }
    }
}

extension Block {
    /// The number of a set, without the warm-ups and drops around it.
    func number(_ i: Int) -> Int { lifts[...i].count { $0.kind != .warmUp && $0.kind != .drop } }
}

// MARK: The strip

/// Every exercise as a little picture, with its sets drawn around it.
private struct Strip: View {
    var session: GymSession
    var here: UUID?
    var go: (UUID) -> Void

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(session.blocks.enumerated()), id: \.element.id) { i, b in
                        let joined = b.group != nil && i + 1 < session.blocks.count && session.blocks[i + 1].group == b.group
                        Button { go(b.id) } label: { icon(b) }.buttonStyle(Press()).id(b.id)
                        // A bar between two that are done in turn.
                        Capsule().fill(joined ? Color.lifting : .clear).frame(width: joined ? 10 : 9, height: 4)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 3)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -16)
            .onChange(of: here) { if let here { withAnimation(.smooth) { reader.scrollTo(here, anchor: .center) } } }
        }
        .dynamicTypeSize(.large)
    }

    private func icon(_ b: Block) -> some View {
        let sets = b.lifts.filter { $0.kind != .warmUp && $0.kind != .drop }, done = sets.count { $0.done != nil }, part = sets.isEmpty ? 0 : Double(done) / Double(sets.count), on = here == b.id
        return MoveIcon(exercise: b.exercise, size: 48, fill: on ? Color.lifting.opacity(0.16) : .card)
            .opacity(part >= 1 ? 0.55 : 1)
            .overlay {
                RoundedRectangle(cornerRadius: 13).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1.5)
                RoundedRectangle(cornerRadius: 13).inset(by: 1.25).trim(from: 0, to: part).stroke(Color.lifting, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).animation(.snappy, value: part)
            }
            .overlay(alignment: .bottomTrailing) { if part >= 1 { Image(systemName: "checkmark.circle.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(Color.onFill, Color.lifting).offset(x: 4, y: 4) } }
            .accessibilityElement().accessibilityLabel("\(b.exercise.name), \(done) of \(sets.count) sets done")
    }
}

// MARK: One exercise

private struct BlockCard: View {
    @Environment(AppModel.self) private var model
    var block: Block
    var session: GymSession
    @Binding var box: LiftingSheet.Box?
    @Binding var swaps: UUID?
    @Binding var notes: UUID?
    @Binding var orders: Bool

    var body: some View {
        let g = model.gym, e = block.exercise, last = g.before(block), ask = g.asks[block.id] ?? Ask()
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                Button { model.modal = .exercise(e.id) } label: {
                    HStack(spacing: 11) {
                        MoveIcon(exercise: e, size: 46, fill: .well)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) { Text(e.name).font(.headline).foregroundStyle(Color.primary).lineLimit(2).multilineTextAlignment(.leading); Chevron() }
                            Text(asked(e, ask)).font(.footnote).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(Press())
                Spacer(minLength: 0)
                menu(g)
            }
            if let pair { Label(pair, systemImage: "link").font(.footnote.weight(.semibold)).foregroundStyle(Color.lifting).lineLimit(1) }
            chips(g, e, ask)
            ForEach(noteLines, id: \.words) { n in
                Button { notes = block.id } label: { HStack(alignment: .firstTextBaseline, spacing: 7) { Image(systemName: n.symbol).imageScale(.small).foregroundStyle(Color.lifting); Text(n.words).multilineTextAlignment(.leading) }.font(.subheadline).foregroundStyle(Color.primary).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(Press())
            }
            head(e, last.date)
            ForEach(Array(block.lifts.enumerated()), id: \.element.id) { i, l in SetRow(block: block, lift: l, number: block.number(i), before: last.sets[l.id], feat: g.feats[l.id], box: $box).id(l.id) }
            if let a = g.advice[block.id] { hint(a, g) }
            Button { withAnimation(.snappy) { g.addSet(block.id) } } label: { Label("Add a Set", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40).background(Color.well, in: .rect(cornerRadius: 12)).contentShape(.rect) }.foregroundStyle(Color.lifting).buttonStyle(Press())
        }
        .cardBox(14)
    }

    /// "3 sets of 8–12, 2 kept back"
    private func asked(_ e: Exercise, _ ask: Ask) -> String {
        let n = block.lifts.count { $0.kind != .warmUp && $0.kind != .drop }
        let what = e.kind == .time || e.kind == .distance ? Show.count(n, "set") : "\(Show.count(n, "set")) of \(Show.reps(ask.low, ask.high))"
        if ask.isLight { return "\(what), kept light" }
        return ask.left.map { $0 > 0 ? "\(what), \($0) in reserve" : "\(what), all the way" } ?? what
    }

    private var pair: String? {
        let others = session.blocks.filter { $0.group != nil && $0.group == block.group && $0.id != block.id }.map(\.exercise.name)
        return others.isEmpty ? nil : "In turn with \(others.formatted(.list(type: .and)))"
    }

    private var noteLines: [(symbol: String, words: String)] {
        let item = model.routine(model.gym.routine)?.items.first { $0.exercise == block.exercise.id }?.note
        return [("pin.fill", model.you.pins[block.exercise.id] ?? ""), ("list.clipboard", item ?? ""), ("note.text", block.note)].filter { !$0.1.isEmpty }
    }

    private func menu(_ g: GymFloor) -> some View {
        Menu {
            let others = session.blocks.filter { $0.id != block.id && ($0.group == nil || $0.group != block.group) }
            if !others.isEmpty { Menu("Do in Turn With", systemImage: "link") { ForEach(others) { o in Button(o.exercise.name) { withAnimation { g.pair(block.id, with: o.id) } } } } }
            if block.group != nil { Button("Do on Its Own", systemImage: "link.badge.minus") { withAnimation { g.unpair(block.id) } } }
            if block.exercise.kind == .time, !block.lifts.contains(where: { $0.kilograms > 0 }) { Button("Add Weight", systemImage: "scalemass") { g.change(block.id) { b in for i in b.lifts.indices where b.lifts[i].done == nil { b.lifts[i].kilograms = g.place.up(0, block.exercise) ?? Show.step } } } }
            if session.blocks.count > 1 { Button("Change the Order", systemImage: "arrow.up.arrow.down") { orders = true } }
            Button("Remove", systemImage: "minus.circle", role: .destructive) { withAnimation { g.remove(block.id) } }
        } label: { Image(systemName: "ellipsis").font(.headline).foregroundStyle(Color(.secondaryLabel)).frame(width: 40, height: 40).contentShape(.rect) }.accessibilityLabel("Change \(block.exercise.name)")
    }

    private func chips(_ g: GymFloor, _ e: Exercise, _ ask: Ask) -> some View {
        let warm = block.lifts.contains { $0.kind == .warmUp && $0.done == nil }, warms = [.weight, .eachHand].contains(e.kind) && (block.lifts.first { $0.kind == .working }?.kilograms ?? 0) > 0
        return HStack(spacing: 7) {
            Menu {
                Picker("Rest", selection: Binding(get: { ask.rest }, set: { g.setRest($0, block.id) })) { ForEach(Array(Set([30, 45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300, ask.rest])).sorted(), id: \.self) { Text(Show.clock($0)).tag($0) } }
            } label: { chip(Show.clock(ask.rest), "timer") }.accessibilityLabel("Rest \(Show.clock(ask.rest))")
            if warms { Button { withAnimation(.snappy) { g.toggleWarmUps(block.id) } } label: { chip("Warm-up", "thermometer.low", on: warm) }.accessibilityAddTraits(warm ? .isSelected : []) }
            Button { swaps = block.id } label: { chip("Swap", "arrow.left.arrow.right") }
            Button { notes = block.id } label: { chip("Note", "square.and.pencil") }
            Spacer(minLength: 0)
        }
        .buttonStyle(Press()).dynamicTypeSize(...DynamicTypeSize.large)
    }
    private func chip(_ words: String, _ symbol: String, on: Bool = false) -> some View {
        HStack(spacing: 4) { Image(systemName: symbol).imageScale(.small); Text(words).monospacedDigit() }.font(.footnote.weight(.semibold)).lineLimit(1).fixedSize().foregroundStyle(on ? Color.onFill : .lifting)
            .padding(.horizontal, 10).frame(height: 32).background(on ? Color.lifting : .lifting.opacity(0.13), in: .capsule).contentShape(.capsule)
    }

    private func head(_ e: Exercise, _ date: Date?) -> some View {
        let heavy = SetRow.hasWeight(block)
        return HStack(spacing: 6) {
            Text("Set").frame(width: 34)
            Text(date.map(ago) ?? "Last time").frame(width: 78, alignment: .leading).lineLimit(1).minimumScaleFactor(0.8)
            if heavy { Text(e.kind.weightHead).frame(maxWidth: .infinity) } else if e.kind == .time { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            Text(e.kind == .time ? "Time" : e.kind == .distance ? Show.stretchName : "Reps").frame(maxWidth: .infinity)
            Color.clear.frame(width: 46, height: 1)
        }
        .font(.caption.weight(.semibold)).foregroundStyle(.secondary).dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
    private func ago(_ d: Date) -> String {
        let n = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: d), to: Calendar.current.startOfDay(for: .now)).day ?? 0
        return n == 0 ? "Today" : n == 1 ? "Yesterday" : n < 100 ? "\(n) days ago" : d.formatted(.dateTime.month(.abbreviated).day())
    }

    private func hint(_ a: Gym.Advice, _ g: GymFloor) -> some View {
        HStack(spacing: 10) {
            Image(systemName: a.isLighter ? "arrow.down.circle.fill" : "arrow.up.circle.fill").font(.title3).foregroundStyle(Color.lifting)
            VStack(alignment: .leading, spacing: 1) {
                Text(a.isLighter ? "That one was hard" : "That one was easy").font(.footnote).foregroundStyle(.secondary)
                Text("Try \(Lift(kilograms: a.kilograms, reps: a.reps).words(block.exercise.kind))").font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            Spacer(minLength: 0)
            Button("Use It") { withAnimation(.snappy) { g.take(a, block.id) } }.font(.subheadline.weight(.bold)).foregroundStyle(Color.onFill).padding(.horizontal, 14).frame(height: 36).background(Color.lifting, in: .capsule).buttonStyle(Press())
        }
        .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 8).background(Color.lifting.opacity(0.11), in: .rect(cornerRadius: 14))
        .transition(.opacity)
    }
}

/// One set: what kind it is, last time, what you do now, and the tick.
private struct SetRow: View {
    @Environment(AppModel.self) private var model
    var block: Block
    var lift: Lift
    var number: Int
    var before: Lift?
    var feat: Gym.Feat?
    @Binding var box: LiftingSheet.Box?

    static func hasWeight(_ b: Block) -> Bool { b.exercise.kind != .time || b.lifts.contains { $0.kilograms > 0 } }

    var body: some View {
        let g = model.gym, e = block.exercise, l = lift, on = l.done != nil, noWeight = l.kilograms <= 0 && ([.weight, .eachHand].contains(e.kind) || (e.kind == .assisted && before == nil && g.lacksWeight(block))), timed = e.kind == .time
        HStack(spacing: 6) {
            Menu {
                Picker("Kind", selection: Binding(get: { l.kind }, set: { k in g.change(block.id, l.id) { $0.kind = k } })) {
                    Label("Working Set", systemImage: "number").tag(Lift.Kind.working); Label("Warm-Up", systemImage: "thermometer.low").tag(Lift.Kind.warmUp)
                    Label("To Failure", systemImage: "xmark").tag(Lift.Kind.failed); Label("Drop Set", systemImage: "arrow.down").tag(Lift.Kind.drop)
                }
                if !timed, l.kind != .warmUp { Button("Add a Lighter Set Right After", systemImage: "arrow.turn.down.right") { withAnimation(.snappy) { g.addDrop(block.id, after: l.id) } } }
                Button("Delete Set", systemImage: "trash", role: .destructive) { withAnimation { g.removeSet(block.id, l.id) } }
            } label: { SetMark(lift: l, number: number).frame(width: 34, height: 46).contentShape(.rect) }
            Button {
                guard let before, !on else { return }
                withAnimation(.snappy) { g.change(block.id, l.id) { $0.kilograms = before.kilograms; $0.reps = before.reps; $0.seconds = before.seconds; $0.meters = before.meters } }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(before?.brief(e.kind) ?? "–").font(.subheadline.weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    if let n = before?.left, before?.kind != .warmUp { Text("\(n == 4 ? "4+" : "\(n)") left").font(.caption2) }
                }
                .foregroundStyle(.secondary).frame(width: 78, height: 46, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(Press()).disabled(before == nil || on).accessibilityLabel(before.map { "Last time \($0.words(e.kind)). Use the same" } ?? "No last time")
            if Self.hasWeight(block) { field(noWeight ? "–" : Show.weightOnly(l.kilograms), .weight) } else if timed { play(g, on) }
            switch e.kind {
            case .time: field(Show.clock(l.seconds ?? 0), .time)
            case .distance: field(Show.stretchOnly(l.meters ?? 0), .far)
            default: field("\(l.reps)", .reps, under: on && l.kind != .warmUp ? l.left.map { $0 == 0 ? "no more" : "\($0 == 4 ? "4+" : "\($0)") left" } : nil)
            }
            Button {
                // The first time, it doesn't know the weight yet, so it asks. Pressing again keeps it without one.
                if !on, noWeight, box?.lift != l.id { box = .init(block: block.id, lift: l.id, field: .weight); return }
                if !on, !timed, e.kind != .distance, l.reps <= 0 { box = .init(block: block.id, lift: l.id, field: .reps); return }
                if box?.lift == l.id { box = nil }
                withAnimation(.snappy(duration: 0.25)) { g.tick(block.id, l.id) }
            } label: {
                Image(systemName: feat != nil && on ? "trophy.fill" : "checkmark").font(.system(size: 17, weight: .heavy)).foregroundStyle(on ? Color.onFill : .secondary.opacity(0.7)).contentTransition(.symbolEffect(.replace)).accessibilityHidden(true)
                    .frame(width: 46, height: 46).background(on ? Color.lifting : .well, in: .rect(cornerRadius: 12)).contentShape(.rect)
            }
            .buttonStyle(Press()).sensoryFeedback(.success, trigger: on) { !$0 && $1 }.accessibilityLabel(on ? feat.map { "Done. \($0.title)" } ?? "Done" : "Mark as done").accessibilityAddTraits(on ? .isSelected : [])
        }
        .background { if on { RoundedRectangle(cornerRadius: 14).fill(Color.lifting.opacity(0.09)).padding(-4) } }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func play(_ g: GymFloor, _ on: Bool) -> some View {
        Button { withAnimation(.snappy) { g.hold(block.id, lift.id) }; box = nil } label: { Label("Time It", systemImage: "play.fill").font(.footnote.weight(.semibold)).labelStyle(.titleAndIcon).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 46).background(Color.lifting.opacity(0.13), in: .rect(cornerRadius: 12)).foregroundStyle(Color.lifting).contentShape(.rect) }
            .buttonStyle(Press()).disabled(on || g.hold != nil).opacity(on ? 0 : 1)
    }

    private func field(_ text: String, _ f: LiftingSheet.Box.Field, under: String? = nil) -> some View {
        let me = LiftingSheet.Box(block: block.id, lift: lift.id, field: f), on = box == me
        return Button { box = on ? nil : me } label: {
            VStack(spacing: -1) {
                Text(text).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(lift.kind == .warmUp ? .secondary : .primary).contentTransition(.numericText())
                if let under { Text(under).font(.caption2.weight(.medium)).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(on ? Color.lifting.opacity(0.18) : lift.done != nil ? .clear : .well, in: .rect(cornerRadius: 12))
            .overlay { if on { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.lifting, lineWidth: 2) } }.contentShape(.rect)
        }
        .buttonStyle(Press()).accessibilityLabel(f == .weight ? "Weight, \(text == "–" ? "not set" : text)" : f == .reps ? "\(text) reps" : f == .far ? "Distance, \(text)" : "Time, \(text)")
    }
}

extension [String] {
    /// "80 kg × 8, 8, 7" instead of the weight three times over.
    var compacted: String {
        var out: [String] = [], last = ""
        for s in self {
            let parts = s.components(separatedBy: " × ")
            if parts.count == 2, parts[0] == last { out.append(parts[1]) } else { out.append(s); last = parts.count == 2 ? parts[0] : "" }
        }
        return out.joined(separator: ", ")
    }
}

// MARK: Over the sets

/// Counts the rest down over the sets, and on past zero, so you can see how late you are.
private struct RestStrip: View {
    @Environment(AppModel.self) private var model
    var rest: GymFloor.Rest
    var isBrief: Bool

    var body: some View {
        TimelineView(.periodic(from: rest.end, by: 1)) { t in
            let over = t.date.timeIntervalSince(rest.end), isOver = over >= 0
            VStack(spacing: 7) {
                HStack(spacing: 12) {
                    Button("−15") { model.gym.restLonger(-15) }.accessibilityLabel("15 seconds less").opacity(isOver ? 0 : 1).disabled(isOver)
                    VStack(spacing: 5) {
                        Text(isOver ? "+\(Show.clock(over.rounded(.down)))" : Show.clock((-over).rounded(.up))).font(.title2.weight(.heavy)).monospacedDigit().foregroundStyle(isOver ? Color.lifting : .primary).contentTransition(.numericText(countsDown: !isOver))
                        if isOver { Text("Rest is over").font(.caption.weight(.semibold)).foregroundStyle(.secondary) } else {
                            ProgressView(timerInterval: rest.start...max(rest.end, rest.start.addingTimeInterval(1)), countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() }).tint(.lifting)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Button("+15") { model.gym.restLonger(15) }.accessibilityLabel("15 seconds more")
                    Button(isOver ? "Hide" : "Skip") { withAnimation(.snappy) { model.gym.endRest() } }.foregroundStyle(Color.lifting)
                }
                if !isBrief, let next = model.gym.nextWords { Text("Next: \(next)").font(.footnote).fontWeight(.regular).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
            }
        }
        .font(.subheadline.weight(.bold)).monospacedDigit().buttonStyle(Press()).foregroundStyle(Color.primary)
        .padding(.horizontal, 20).padding(.vertical, 12).floating(in: .rect(cornerRadius: 28)).dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Times a plank or a hang. It may go on past the goal, and what's written down is how long it really was.
private struct HoldStrip: View {
    @Environment(AppModel.self) private var model
    var hold: GymFloor.Hold
    var name: String

    var body: some View {
        TimelineView(.periodic(from: hold.start, by: 1)) { t in
            let long = max(0, t.date.timeIntervalSince(hold.start)), part = min(1, long / max(1, hold.goal))
            HStack(spacing: 14) {
                Button("Cancel", systemImage: "xmark") { withAnimation(.snappy) { model.gym.dropHold() } }.labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 40, height: 40).contentShape(.rect)
                VStack(spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) { Text(Show.clock(long.rounded(.down))).font(.title.weight(.heavy)).monospacedDigit().foregroundStyle(part >= 1 ? Color.lifting : .primary).contentTransition(.numericText()); Text("of \(Show.clock(hold.goal))").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                    GeometryReader { b in Capsule().fill(Color.primary.opacity(0.1)); Capsule().fill(Color.lifting).frame(width: b.size.width * part).animation(.linear(duration: 1), value: part) }.frame(height: 5)
                }
                Button { withAnimation(.snappy) { model.gym.letDown() } } label: { Text("Stop").font(.headline).foregroundStyle(Color.onFill).padding(.horizontal, 22).frame(height: 46).background(Color.lifting, in: .capsule) }.buttonStyle(Press())
            }
        }
        .padding(.leading, 10).padding(.trailing, 14).padding(.vertical, 12).floating(in: .rect(cornerRadius: 28)).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain).accessibilityLabel("Timing \(name)")
    }
}

/// Comes down over the header when a set beats everything before it.
private struct NewsStrip: View {
    var news: GymFloor.News
    @State private var pops = false
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: news.title.hasPrefix("That’s") ? "checkmark.circle.fill" : "trophy.fill").font(.title2).symbolEffect(.bounce, value: pops)
            VStack(alignment: .leading, spacing: 1) { Text(news.title).font(.headline).lineLimit(1).minimumScaleFactor(0.8); Text(news.words).font(.subheadline).opacity(0.85).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8) }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.onFill).padding(.horizontal, 18).padding(.vertical, 12).background(Color.lifting, in: .rect(cornerRadius: 22)).shadow(color: .black.opacity(0.25), radius: 14, y: 5)
        .onAppear { pops = true }.accessibilityElement(children: .combine)
    }
}

// MARK: The keys

/// Numbers with big keys, one step up or down, which plates go on, and how many more you had in you.
private struct KeyPad: View {
    @Environment(AppModel.self) private var model
    var block: Block
    var lift: Lift
    var field: LiftingSheet.Box.Field
    var move: (LiftingSheet.Box?) -> Void
    /// Nil until the first key, so typing replaces what was there.
    @State private var typed: String?

    var body: some View {
        VStack(spacing: 10) {
            if field == .weight, block.exercise.usesBar { plates }
            if field == .reps, lift.kind != .warmUp { reserve }
            HStack(spacing: 8) {
                step("minus", -1); step("plus", 1)
                Button { next() } label: { Text(field == .weight ? block.exercise.kind == .time ? "Time" : block.exercise.kind == .distance ? "Distance" : "Reps" : lift.done == nil ? "Tick It" : "Done").frame(maxWidth: .infinity, minHeight: 50).background(Color.lifting, in: .rect(cornerRadius: 13)).foregroundStyle(Color.onFill).contentShape(.rect) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", field == .weight ? point : "", "0", "⌫"], id: \.self) { k in
                    if k.isEmpty { Button { move(nil) } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 50).contentShape(.rect) }.accessibilityLabel("Put the keys away") } else {
                        Button { press(k) } label: { Group { if k == "⌫" { Image(systemName: "delete.left") } else { Text(k) } }.font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 50).background(Color.card, in: .rect(cornerRadius: 13)).contentShape(.rect) }.accessibilityLabel(k == "⌫" ? "Delete" : k)
                    }
                }
            }
        }
        .font(.headline).buttonStyle(Press()).foregroundStyle(Color.primary)
        .padding(12).background { UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26).fill(Color.page).shadow(color: .black.opacity(0.18), radius: 16, y: -2).ignoresSafeArea() }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .sensoryFeedback(.selection, trigger: typed)
    }

    private var place: GymPlace { model.gym.place }
    private var point: String { Locale.current.decimalSeparator ?? "." }

    /// How many more would have gone. It's what the next targets go by, so it's one tap and never in the way.
    private var reserve: some View {
        HStack(spacing: 6) {
            Text("Reps you had left").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(0...4, id: \.self) { n in
                let on = lift.left == n
                Button { model.gym.change(block.id, lift.id) { $0.left = on ? nil : n } } label: { Text(n == 4 ? "4+" : "\(n)").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(on ? Color.onFill : .lifting).frame(width: 42, height: 38).background(on ? Color.lifting : .lifting.opacity(0.22 - Double(n) * 0.035), in: .rect(cornerRadius: 11)).contentShape(.rect) }
                    .accessibilityLabel(n == 0 ? "None left" : "\(n) left").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.leading, 4).sensoryFeedback(.selection, trigger: lift.left)
    }

    private func step(_ symbol: String, _ way: Double) -> some View {
        let by = field == .weight ? place.every(block.exercise) : 0
        return Button {
            typed = nil
            change { l in
                switch field {
                // Up from nothing starts at the empty bar.
                case .weight:
                    if way > 0, l.kilograms <= 0, block.exercise.usesBar { l.kilograms = place.near(0.1, block.exercise) } else { l.kilograms = way > 0 ? place.up(l.kilograms, block.exercise) ?? l.kilograms : place.down(l.kilograms, block.exercise) ?? 0 }
                case .reps: l.reps = max(0, l.reps + Int(way))
                case .time: l.seconds = max(0, (l.seconds ?? 0) + way * 5)
                case .far: l.meters = max(0, Show.stretched(((Show.metric ? l.meters ?? 0 : (l.meters ?? 0) / 0.9144) / 5).rounded() * 5 + way * 5))
                }
            }
        } label: { HStack(spacing: 4) { Image(systemName: symbol); Text(field == .weight ? by.formatted(.number.precision(.fractionLength(0...2))) + (place.isMetric == Show.kilos ? "" : place.isMetric ? " kg" : " lb") : field == .reps ? "1" : field == .time ? "5 s" : "5") }.frame(maxWidth: .infinity, minHeight: 50).background(Color.lifting.opacity(0.14), in: .rect(cornerRadius: 13)).foregroundStyle(Color.lifting).contentShape(.rect) }
            .buttonRepeatBehavior(.enabled).accessibilityLabel(way > 0 ? "More" : "Less")
    }

    private func press(_ k: String) {
        var t = typed ?? ""
        if k == "⌫" { t = typed == nil ? "" : String(t.dropLast()) } else if k == point { if t.contains(point) { return }; t += t.isEmpty ? "0" + point : point } else {
            guard t.count < 6, !(t.contains(point) && (t.split(separator: Character(point), omittingEmptySubsequences: false).last?.count ?? 0) >= 2) else { return }
            t = t == "0" ? k : t + k
        }
        typed = t
        let value = Double(t.replacing(point, with: ".")) ?? 0
        change { l in
            switch field {
            case .weight: l.kilograms = min(1000, Show.kilograms(value))
            case .reps: l.reps = min(999, Int(value))
            // Typed the way a clock reads: 130 is 1:30.
            case .time: l.seconds = Double(min(5999, Int(value) / 100 * 60 + Int(value) % 100))
            case .far: l.meters = Show.stretched(min(9999, value))
            }
        }
    }

    /// A new weight carries on to the sets after it that haven't been done.
    private func change(_ how: (inout Lift) -> Void) {
        let old = lift.kilograms
        model.gym.change(block.id) { b in
            guard let i = b.lifts.firstIndex(where: { $0.id == lift.id }) else { return }
            how(&b.lifts[i])
            guard field == .weight, b.lifts[i].kind == .working else { return }
            for j in b.lifts.indices where j > i && b.lifts[j].done == nil && b.lifts[j].kind == .working && b.lifts[j].kilograms == old { b.lifts[j].kilograms = b.lifts[i].kilograms }
        }
    }

    /// From the weight to the reps, and from there it's done.
    private func next() {
        if field == .weight { move(.init(block: block.id, lift: lift.id, field: block.exercise.kind == .time ? .time : block.exercise.kind == .distance ? .far : .reps)); return }
        move(nil)
        if lift.done == nil, lift.reps > 0 || [.time, .far].contains(field) { withAnimation(.snappy) { model.gym.tick(block.id, lift.id) } }
    }

    @ViewBuilder private var plates: some View {
        let p = place.load(lift.kilograms, block.exercise), bar = place.bar(block.exercise.equipment), unit = place.isMetric ? "kg" : "lb", shown = lift.kilograms * (place.isMetric ? 1 : Show.pounds)
        HStack(spacing: 8) {
            Text("Each side").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            if shown <= 0 { Text("Not set yet").font(.footnote.weight(.semibold)) } else if p.each.isEmpty { Text(shown < bar - 0.1 ? "Lighter than the bar" : "Just the bar").font(.footnote.weight(.semibold)) }
            HStack(spacing: 2.5) {
                ForEach(Array(p.each.enumerated()), id: \.offset) { _, w in
                    Text(w.formatted()).font(.caption2.weight(.heavy)).monospacedDigit().foregroundStyle(Color.onFill).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: 26, height: 22 + 18 * min(1, w / (place.plates.max() ?? 25))).background(Color.lifting.opacity(0.5 + 0.5 * min(1, w / (place.plates.max() ?? 25))), in: .rect(cornerRadius: 5)).accessibilityLabel("\(w.formatted()) \(unit)")
                }
            }
            Spacer(minLength: 0)
            Text(p.short > 0.05 ? "\(p.short.formatted(.number.precision(.fractionLength(0...2)))) \(unit) short" : "\(bar.formatted()) \(unit) bar").font(.footnote).foregroundStyle(.secondary)
        }
        .lineLimit(1).frame(height: 40).padding(.horizontal, 4)
    }
}

// MARK: Little pages

/// One note for today and one that stays with the exercise.
private struct NotePage: View {
    @Environment(AppModel.self) private var model
    let block: UUID

    var body: some View {
        let b = model.gym.block(block)
        Page(title: b?.exercise.name ?? "Notes") {
            if let b {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Always", systemImage: "pin.fill").font(.headline)
                    TextField("Seat at 4, elbows in…", text: Binding(get: { model.you.pins[b.exercise.id] ?? "" }, set: { model.you.pins[b.exercise.id] = $0.isEmpty ? nil : $0 }), axis: .vertical).lineLimit(2...6)
                    Text("Shows every time you do this exercise.").font(.footnote).foregroundStyle(.secondary)
                }
                .cardBox()
                VStack(alignment: .leading, spacing: 10) {
                    Label("Today", systemImage: "note.text").font(.headline)
                    TextField("Left shoulder felt tight…", text: Binding(get: { b.note }, set: { t in model.gym.change(block) { $0.note = t } }), axis: .vertical).lineLimit(2...6)
                    Text("Stays with this session.").font(.footnote).foregroundStyle(.secondary)
                }
                .cardBox()
            }
        }
        .tint(.lifting).presentationDetents([.medium, .large])
    }
}

/// Drags exercises into another order.
private struct OrderPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 8) {
            SheetHeader(title: "Order", close: { dismiss() }).padding(.horizontal, 16).padding(.top, 16)
            List {
                ForEach(model.gym.session?.blocks ?? []) { b in
                    HStack(spacing: 12) {
                        MoveIcon(exercise: b.exercise, size: 40, fill: .well)
                        VStack(alignment: .leading, spacing: 1) { Text(b.exercise.name).font(.body.weight(.semibold)); Text("\(b.lifts.count { $0.done != nil }) of \(Show.count(b.lifts.count, "set")) done").font(.footnote).foregroundStyle(.secondary) }
                    }
                    .listRowBackground(Color.card)
                }
                .onMove { from, to in var all = model.gym.session?.blocks ?? []; all.move(fromOffsets: from, toOffset: to); model.gym.arrange(all) }
                .onDelete { at in for i in at { if let b = model.gym.session?.blocks[i] { model.gym.remove(b.id) } } }
            }
            .environment(\.editMode, .constant(.active)).scrollContentBackground(.hidden)
        }
        .background(Color.page).presentationBackground(Color.page).presentationDragIndicator(.visible).presentationDetents([.medium, .large]).tint(.lifting)
    }
}

private struct EndSession: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var effort: Double?
    @State private var keeps = true
    @State private var tall: CGFloat = 260

    var body: some View {
        let g = model.gym, left = g.planned - g.done, changed = g.changed
        VStack(spacing: 16) {
            SheetHeader(title: "How hard was it?", detail: left > 0 ? "\(Show.count(left, "set")) not ticked will be left out" : nil, close: { dismiss() })
            EffortPicker(value: $effort, tint: .lifting)
            if let changed {
                let words = changed.old.changes(to: changed.new) { model.exercise($0)?.name ?? $0 }
                Toggle(isOn: $keeps) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Do it this way next time").font(.headline)
                        Text(words.prefix(3).joined(separator: ". ") + (words.count > 3 ? ", and \(words.count - 3) more" : "") + ".").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(.lifting).padding(14).background(Color.card, in: .rect(cornerRadius: 18))
            }
            Button("Save") { let e = effort, new = keeps ? changed?.new : nil; dismiss(); Task { try? await Task.sleep(for: .milliseconds(250)); g.finish(effort: e, keeping: new) } }.buttonStyle(WideStyle(tint: .lifting, filled: true))
        }
        .padding(16).padding(.top, 4)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        .presentationDetents([.height(tall)]).presentationBackground(Color.page).presentationDragIndicator(.visible)
    }
}
