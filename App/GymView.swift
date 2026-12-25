import Charts
import ChalkCore
import SwiftUI

/// The gym: what's next in your program, your routines, and how it's all going.
struct GymView: View {
    @Environment(AppModel.self) private var model
    @State private var finds = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                HStack(spacing: 10) {
                    Text("Gym").font(.largeTitle.weight(.heavy)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Exercises", systemImage: "magnifyingglass") { finds = true }.buttonStyle(RoundStyle())
                    Menu {
                        Button("New Routine", systemImage: "square.stack.3d.up") { model.modal = .routine(nil) }
                        Button("Make a Program", systemImage: "wand.and.stars") { model.modal = .builder }
                        Button("Ready-Made Programs", systemImage: "books.vertical") { model.modal = .shelf }
                    } label: { RoundLabel(name: "Add", symbol: "plus") }
                }
                if let m = model.muscle { MuscleCard(muscle: m) }
                if let p = model.program { ProgramCard(program: p) } else { offer }
                if !model.sessions.isEmpty { week }
                routines
                if !model.sessions.isEmpty { muscles; progress }
                more
                if !model.sessions.isEmpty { history }
            }
            .padding(.horizontal, 16).padding(.top, 20)
        }
        .modifier(Fading())
        .tint(.lifting)
        .sheet(isPresented: $finds) { ExercisePicker(title: "Exercises") { e in finds = false; if let e = e.first { Task { try? await Task.sleep(for: .milliseconds(350)); model.modal = .exercise(e.id) } } }.own() }
    }

    private var isBusy: Bool { model.gym.session != nil || model.recorder.phase != .idle }

    /// Before there's a program: what one would do for you, and two ways to get it.
    private var offer: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) { ForEach(["squat", "bench-press", "lat-pulldown", "romanian-deadlift", "lateral-raise"], id: \.self) { id in if let e = model.exercise(id) { MoveIcon(exercise: e, size: 50, fill: .well) } } }
            Text("Get a program").font(.title3.weight(.bold))
            Text("Say how many days you have, what you’re after and what your gym has. You get the exercises, a target for every set, and weeks that build up.").font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Make Mine") { model.modal = .builder }.buttonStyle(WideStyle(tint: .lifting, filled: true))
                Button("Ready-Made") { model.modal = .shelf }.buttonStyle(WideStyle(tint: .lifting))
            }
        }
        .cardBox()
    }

    private var week: some View {
        let start = AppModel.week(of: .now), mine = model.sessions.filter { $0.start >= start }, streak = Gym.streak(model.sessions)
        return Button { model.modal = .report } label: {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "This week", detail: streak > 1 ? "\(streak) weeks in a row" : nil, opens: true)
                StatStrip(stats: [Stat(value: "\(mine.count)", name: mine.count == 1 ? "Session" : "Sessions", symbol: "dumbbell.fill", tint: .lifting), Stat(value: "\(mine.reduce(0) { $0 + $1.sets })", name: "Sets", symbol: "checkmark.circle"), Stat(value: Show.span(mine.reduce(0) { $0 + $1.length }), name: "Time", symbol: "stopwatch"), Stat(value: Show.volume(mine.reduce(0) { $0 + $1.volume }), name: "Lifted", symbol: "scalemass")])
            }
            .cardBox().contentShape(.rect)
        }
        .buttonStyle(Press())
    }

    // MARK: Routines

    @ViewBuilder private var routines: some View {
        let loose = model.routines.filter { $0.folder == nil }
        VStack(spacing: 0) {
            CardTitle(title: "Routines").padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 4)
            ForEach(Array(loose.enumerated()), id: \.element.id) { i, r in if i > 0 { Divider().padding(.leading, 16) }; RoutineRow(routine: r, isBusy: isBusy) }
            if !loose.isEmpty { Divider() }
            Button { model.lift(nil) } label: { Label("Start With Nothing Planned", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect) }
                .foregroundStyle(Color.lifting).buttonStyle(Press()).disabled(isBusy)
        }
        .background(Color.card, in: .rect(cornerRadius: 22))
        ForEach(model.folders, id: \.self) { f in
            let all = model.routines.filter { $0.folder == f }, open = !model.you.folded.contains(f)
            VStack(spacing: 0) {
                Button { withAnimation(.snappy) { if open { model.you.folded.insert(f) } else { model.you.folded.remove(f) } } } label: {
                    HStack(spacing: 10) { Image(systemName: open ? "folder" : "folder.fill").foregroundStyle(Color.lifting); Text(f).font(.headline).lineLimit(1); Spacer(); Text("\(all.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit(); Image(systemName: "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(.tertiary).rotationEffect(.degrees(open ? 0 : -90)) }
                        .padding(.horizontal, 16).frame(minHeight: 52).contentShape(.rect)
                }
                .buttonStyle(Press()).accessibilityValue(open ? "Open" : "Closed")
                if open { ForEach(all) { r in Divider().padding(.leading, 16); RoutineRow(routine: r, isBusy: isBusy) } }
            }
            .background(Color.card, in: .rect(cornerRadius: 22))
        }
    }

    private var muscles: some View {
        let sets = Gym.sets(model.sessions.filter { $0.start > .now.addingTimeInterval(-7 * 86400) }), low = Muscle.allCases.filter { ![.forearms, .hips, .lowerBack].contains($0) && (sets[$0] ?? 0) < 4 }
        return Button { model.modal = .muscles } label: {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: "Muscles, last 7 days", opens: true)
                if sets.isEmpty { Text("No sets yet. Record what you lift here and this shows what got work.").font(.subheadline).foregroundStyle(.secondary) } else if low.isEmpty { Text("Every big muscle got at least 4 sets.").font(.subheadline).foregroundStyle(.secondary) } else {
                    Text("Under 4 sets: \(low.prefix(4).map { $0.name.lowercased() }.formatted(.list(type: .and))).").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .cardBox().contentShape(.rect)
        }
        .buttonStyle(Press())
    }

    /// The pages that aren't opened every day.
    private var more: some View {
        VStack(spacing: 0) {
            if !model.sessions.isEmpty { row("calendar", "Months and years", "What each one came to") { model.modal = .report }; Divider().padding(.leading, 54) }
            row("figure", "Your body", bodyWords) { model.modal = .body }
            Divider().padding(.leading, 54)
            row("mappin.and.ellipse", "Your gyms", model.you.gyms.isEmpty ? "What they have, and which plates" : model.you.gyms.map(\.name).formatted(.list(type: .and))) { model.modal = .gyms }
        }
        .background(Color.card, in: .rect(cornerRadius: 22))
    }
    private func row(_ symbol: String, _ title: String, _ words: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Color.lifting).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) { Text(title).font(.body.weight(.semibold)); Text(words).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 4); Chevron()
            }
            .padding(.horizontal, 16).frame(minHeight: 60).contentShape(.rect)
        }
        .buttonStyle(Press())
    }
    private var bodyWords: String {
        let w = model.you.measures.filter { $0.kind == .weight }.max { $0.date < $1.date }
        return w.map { "\(Show.weight(($0.value * 10).rounded() / 10)), \(Show.day($0.date).replacing("Today", with: "today").replacing("Yesterday", with: "yesterday"))" } ?? "Weight and measurements over time"
    }

    @ViewBuilder private var progress: some View {
        // The lifts you do most, with enough days to show a line.
        let top = model.over.lifts.filter { $0.value.compactMap(\.best).count >= 3 }.sorted { ($0.value.count, $0.key) > ($1.value.count, $1.key) }.prefix(4)
        if !top.isEmpty {
            VStack(spacing: 0) {
                CardTitle(title: "How your lifts are going", detail: "One-rep estimate").padding(16)
                ForEach(top, id: \.key) { id, days in
                    if let e = model.exercise(id) {
                        Divider().padding(.leading, 16)
                        Button { model.modal = .exercise(id) } label: {
                            let bests = days.compactMap(\.best), recent = Array(bests.suffix(16)), gain = (bests.last ?? 0) - (recent.first ?? 0)
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) { Text(e.name).font(.subheadline.weight(.semibold)).lineLimit(1); Text(Show.count(days.count, "session")).font(.footnote).foregroundStyle(.secondary) }
                                Spacer(minLength: 4)
                                Wipe { Spark(values: recent) }.frame(width: 84, height: 30)
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(Show.rounded(bests.last ?? 0)).font(.subheadline.weight(.bold)).monospacedDigit()
                                    Text(abs(gain) < 0.5 ? "same" : "\(gain > 0 ? "+" : "−")\(Show.rounded(abs(gain)))").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                }
                                .frame(width: 72, alignment: .trailing)
                                Chevron()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 11).contentShape(.rect)
                        }
                        .buttonStyle(Press()).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
                    }
                }
            }
            .background(Color.card, in: .rect(cornerRadius: 22))
        }
    }

    private var history: some View {
        VStack(spacing: 0) {
            CardTitle(title: "Lately").padding([.horizontal, .top], 16).padding(.bottom, 4)
            ForEach(Array(model.sessions.prefix(6).enumerated()), id: \.element.id) { i, s in if i > 0 { Divider().padding(.leading, 80) }; EntryRow(entry: .gym(s)) }
        }
        .background(Color.card, in: .rect(cornerRadius: 22))
    }
}

/// A routine with its pictures and a way to start it.
struct RoutineRow: View {
    @Environment(AppModel.self) private var model
    var routine: Routine
    var isBusy: Bool

    var body: some View {
        let r = routine
        HStack(spacing: 12) {
            Button { model.modal = .routine(r.id) } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) { Text(r.name).font(.headline).lineLimit(1); Chevron() }
                    HStack(spacing: 5) {
                        ForEach(r.items.prefix(5)) { i in if let e = model.exercise(i.exercise) { MoveIcon(exercise: e, size: 34, fill: .well) } }
                        if r.items.count > 5 { Text("+\(r.items.count - 5)").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit() }
                    }
                    Text("\(last(r)), about \(r.minutes) min").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(Press())
            Button("Start") { model.lift(r) }.font(.subheadline.weight(.bold)).foregroundStyle(Color.onFill).padding(.horizontal, 18).frame(height: 38).background(Color.lifting, in: .capsule).buttonStyle(Press()).disabled(isBusy).opacity(isBusy ? 0.4 : 1)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .contextMenu {
            Button("Edit", systemImage: "slider.horizontal.3") { model.modal = .routine(r.id) }
            Button("Copy", systemImage: "plus.square.on.square") { var c = r; c.id = UUID(); c.name += " Copy"; for i in c.items.indices { c.items[i].id = UUID() }; model.save(c) }
            Button("Delete", systemImage: "trash", role: .destructive) { withAnimation { model.delete(routine: r.id) } }
        }
    }

    private func last(_ r: Routine) -> String { model.sessions.first { $0.routine == r.id || ($0.routine == nil && $0.name == r.name) }.map { "Done \(Show.day($0.start).replacing("Today", with: "today").replacing("Yesterday", with: "yesterday"))" } ?? "Not done yet" }
}

struct Spark: View {
    var values: [Double]
    var tint = Color.lifting
    var body: some View {
        Canvas { c, size in
            guard values.count > 1, let lo = values.min(), let hi = values.max() else { return }
            let range = max(hi * 0.04, hi - lo)
            func at(_ i: Int) -> CGPoint { CGPoint(x: 2 + (size.width - 7) * CGFloat(i) / CGFloat(values.count - 1), y: size.height - 4 - (size.height - 8) * CGFloat((values[i] - lo) / range)) }
            var p = Path(); p.move(to: at(0)); for i in 1..<values.count { p.addLine(to: at(i)) }
            c.stroke(p, with: .color(tint), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            let e = at(values.count - 1); c.fill(Path(ellipseIn: CGRect(x: e.x - 3.5, y: e.y - 3.5, width: 7, height: 7)), with: .color(tint))
        }
        .accessibilityHidden(true)
    }
}

/// One muscle: this week, the weeks before, and what trains it.
struct MuscleCard: View {
    @Environment(AppModel.self) private var model
    var muscle: Muscle

    var body: some View {
        let weeks = (0..<8).reversed().map { back -> Double in
            let start = Calendar.current.date(byAdding: .weekOfYear, value: -back, to: AppModel.week(of: .now)) ?? .now, end = Calendar.current.date(byAdding: .weekOfYear, value: 1, to: start) ?? .now
            return Gym.sets(model.sessions.filter { $0.start >= start && $0.start < end })[muscle] ?? 0
        }
        let done = Set(model.sessions.prefix(20).flatMap { $0.blocks.filter { $0.exercise.main.contains(muscle) }.map(\.exercise) }).sorted { $0.name < $1.name }
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(muscle.name).font(.headline); Spacer(); Button("Close", systemImage: "xmark") { withAnimation(.snappy) { model.muscle = nil } }.buttonStyle(RoundStyle(size: 34, fill: .well)) }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(weeks.indices, id: \.self) { i in
                    VStack(spacing: 4) {
                        Text(weeks[i] > 0 ? Show.sets(weeks[i]) : "").font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                        RoundedRectangle(cornerRadius: 4).fill(weeks[i] > 0 ? Color.lifting.opacity(i == 7 ? 1 : 0.5) : .well).frame(height: max(4, 46 * weeks[i] / max(10, weeks.max() ?? 10)))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 68, alignment: .bottom)
            Text("Sets each week, this one last. Ten or more is what the research on growing muscle points to.").font(.footnote).foregroundStyle(.secondary)
            if !done.isEmpty { Text("You train it with \(done.prefix(4).map { $0.name.lowercased() }.formatted(.list(type: .and))).").font(.subheadline) }
        }
        .cardBox()
    }
}

struct MusclesPage: View {
    @Environment(AppModel.self) private var model
    @State private var weeks = 1
    @State private var picked: Muscle?

    var body: some View {
        let from = Date.now.addingTimeInterval(-Double(weeks) * 7 * 86400)
        let raw = Gym.sets(model.sessions.filter { $0.start > from }), sets = raw.mapValues { $0 / Double(weeks) }
        Page(title: "Muscles", detail: weeks == 1 ? "Sets in the last 7 days" : "Sets a week, on average") {
            Pills(options: [(1, "7 Days"), (4, "4 Weeks"), (12, "12 Weeks")], selection: $weeks, tint: .lifting)
            VStack(spacing: 12) {
                BodyFigure(sets: sets, picked: picked) { m in withAnimation(.snappy) { picked = picked == m ? nil : m } }.frame(height: 330)
                MuscleKey()
            }
            .cardBox()
            VStack(alignment: .leading, spacing: 11) {
                ForEach(Muscle.allCases.sorted { (sets[$0] ?? 0) > (sets[$1] ?? 0) }, id: \.self) { m in
                    let n = sets[m] ?? 0
                    HStack(spacing: 12) {
                        Text(m.name).font(.subheadline.weight(picked == m ? .bold : .medium)).frame(width: 96, alignment: .leading)
                        GeometryReader { b in
                            Capsule().fill(Color.well)
                            Capsule().fill(BodyFigure.color(max(1, BodyFigure.step(sets: n, full: 10)))).frame(width: n > 0 ? max(10, b.size.width * min(1, n / 20)) : 0)
                            Rectangle().fill(Color.primary.opacity(0.3)).frame(width: 1.5).offset(x: b.size.width / 2)
                        }
                        .frame(height: 12)
                        Text(Show.sets((n * 2).rounded() / 2)).font(.subheadline.weight(.semibold)).monospacedDigit().frame(width: 38, alignment: .trailing)
                    }
                    .contentShape(.rect).onTapGesture { withAnimation(.snappy) { picked = picked == m ? nil : m } }
                    .accessibilityElement(children: .combine)
                }
            }
            .cardBox()
            Text("The line marks 10 sets. An exercise counts as a whole set for the muscles it’s for and half a set for the ones that help. Warm-ups don’t count.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 10)
        }
    }
}
