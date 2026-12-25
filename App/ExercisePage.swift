import Charts
import ChalkCore
import SwiftUI

/// Everything about one exercise: how it's done, how it's going, and every time you did it.
struct ExercisePage: View {
    @Environment(AppModel.self) private var model
    let id: String
    @State private var part: Part?
    @State private var shows = Shows.best
    @State private var picked: Date?
    @State private var asks = false
    enum Part: String, CaseIterable { case how = "How To", progress = "Progress", history = "History" }
    enum Shows: String, CaseIterable { case best = "One-Rep", heaviest = "Heaviest", volume = "Volume", reps = "Reps" }

    var body: some View {
        if let e = model.exercise(id) {
            let days = model.over.lifts[id] ?? [], part = part ?? (Rehearsal.value("--part").flatMap { x in Part.allCases.first { $0.rawValue.hasPrefix(x) } } ?? (days.isEmpty ? .how : .progress))
            Page(title: e.name, detail: "\(e.main.map(\.name).joined(separator: ", ")) · \(e.equipment == .none ? "No equipment" : e.equipment.name)") {
                if model.ownExercises.contains(where: { $0.id == id }) {
                    Menu { Button("Delete", systemImage: "trash", role: .destructive) { asks = true } } label: { RoundLabel(name: "More", symbol: "ellipsis") }
                        .confirmationDialog("Delete this exercise?", isPresented: $asks, titleVisibility: .visible) { Button("Delete", role: .destructive) { model.modal = nil; model.delete(exercise: id) } } message: { Text("Sessions you did it in keep it.") }
                }
            } inside: {
                if !days.isEmpty { Pills(options: Part.allCases.map { ($0, $0.rawValue) }, selection: Binding(get: { part }, set: { self.part = $0 }), tint: .lifting) }
                switch part {
                case .how: how(e)
                case .progress: progress(e, days)
                case .history: history(e)
                }
            }
            .tint(.lifting)
        }
    }

    // MARK: How it's done

    @ViewBuilder private func how(_ e: Exercise) -> some View {
        if Mover(e, t: 0) != nil { MovePlayer(exercise: e, inset: 14).frame(height: 250).frame(maxWidth: .infinity).background(Color.card, in: .rect(cornerRadius: 22)) }
        if !e.steps.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(e.steps.enumerated()), id: \.offset) { n, s in
                    HStack(alignment: .firstTextBaseline, spacing: 12) { Text("\(n + 1)").font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(Color.lifting).frame(width: 14); Text(s).font(.body).fixedSize(horizontal: false, vertical: true) }
                }
                if let mind = e.mind {
                    Divider()
                    VStack(alignment: .leading, spacing: 3) { Text("What often goes wrong").font(.subheadline.weight(.semibold)); Text(mind).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .cardBox()
        }
        HStack(spacing: 16) {
            BodyBadge(sets: Dictionary(e.main.map { ($0, 10.0) } + e.helpers.map { ($0, 4.0) }, uniquingKeysWith: max), height: 120)
            VStack(alignment: .leading, spacing: 6) {
                Text("For \(e.main.map { $0.name.lowercased() }.formatted(.list(type: .and)))").font(.subheadline.weight(.semibold))
                if !e.helpers.isEmpty { Text("Helped by \(e.helpers.map { $0.name.lowercased() }.formatted(.list(type: .and)))").font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .cardBox()
        note(e)
        let near = Array(e.similar(in: model.exercises, having: model.you.gyms.isEmpty ? nil : model.place.gear.union([.none])).prefix(6))
        if !near.isEmpty {
            VStack(spacing: 0) {
                CardTitle(title: "Instead of this").padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 4)
                ForEach(Array(near.enumerated()), id: \.element.id) { i, x in
                    if i > 0 { Divider().padding(.leading, 74) }
                    Button { withAnimation(.smooth) { model.modal = .exercise(x.id) } } label: { ExerciseRow(exercise: x) { Chevron() } }.buttonStyle(Press())
                }
            }
            .background(Color.card, in: .rect(cornerRadius: 22))
        }
    }

    private func note(_ e: Exercise) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "Your note")
            TextField("Seat at 4, elbows in…", text: Binding(get: { model.you.pins[id] ?? "" }, set: { model.you.pins[id] = $0.isEmpty ? nil : $0 }), axis: .vertical).lineLimit(1...6)
        }
        .cardBox()
    }

    // MARK: How it's going

    @ViewBuilder private func progress(_ e: Exercise, _ days: [Overview.LiftDay]) -> some View {
        let options: [Shows] = switch e.kind { case .weight, .eachHand: [.best, .heaviest, .volume]; case .bodyweight: [.reps, .heaviest]; default: [] }, on = options.contains(shows) ? shows : options.first ?? .reps
        if !options.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Pills(options: options.map { ($0, $0.rawValue) }, selection: Binding(get: { on }, set: { shows = $0 }), tint: .lifting)
                chart(days, on)
                if on == .best { Text("What you could probably lift once, worked out from sets of 10 or fewer (Brzycki’s formula). Good for seeing which way it’s going, not for loading the bar.").font(.footnote).foregroundStyle(.secondary) }
            }
            .cardBox()
        }
        if let s = Gym.stall(days.compactMap { d in d.best.map { (d.date, $0) } }) { stuck(s) }
        next(e)
        bests(e)
        note(e)
    }

    /// What a coach would try, in order.
    private func stuck(_ s: Gym.Stall) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: "Stuck for \(Show.count(s.sessions, "session"))")
            Text("Your best is still \(Show.rounded(s.best)) from \(s.since.formatted(.dateTime.month(.abbreviated).day())). One of these usually gets it going again:").font(.subheadline).foregroundStyle(.secondary)
            ForEach(["Take a tenth off the weight and build back up over three weeks.", "Do it first, while you’re fresh, and rest a minute longer between sets.", "Change the reps for a month: sets of 4 to 6 if you’ve been doing 8 to 12, or the other way round."], id: \.self) { w in
                HStack(alignment: .firstTextBaseline, spacing: 9) { Circle().fill(Color.lifting).frame(width: 6, height: 6).offset(y: -2); Text(w).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .cardBox()
    }

    @ViewBuilder private func chart(_ days: [Overview.LiftDay], _ shows: Shows) -> some View {
        let inUnit = shows != .reps, shown = days.compactMap { d -> (Date, Double)? in switch shows { case .best: d.best.map { (d.date, $0) }; case .heaviest: (d.date, d.heaviest); case .volume: (d.date, d.volume); case .reps: (d.date, Double(d.mostReps)) } }.map { ($0.0, Show.kilos || !inUnit ? $0.1 : $0.1 * Show.pounds) }
        let at = picked.flatMap { p in shown.min { abs($0.0.timeIntervalSince(p)) < abs($1.0.timeIntervalSince(p)) } } ?? shown.last
        if let at {
            HStack(alignment: .firstTextBaseline) { Amount(text: inUnit ? "\(Int(at.1.rounded()).formatted()) \(Show.weightName)" : Show.count(Int(at.1), "rep"), style: .title); Spacer(); Text(Show.day(at.0)).font(.subheadline).foregroundStyle(.secondary) }
        }
        Chart {
            ForEach(shown, id: \.0) { d in
                LineMark(x: .value("Day", d.0), y: .value("Amount", d.1)).foregroundStyle(Color.lifting).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Day", d.0), y: .value("Amount", d.1)).foregroundStyle(Color.lifting).symbolSize(d.0 == at?.0 ? 90 : 16)
            }
        }
        .chartXSelection(value: $picked).chartYScale(domain: .automatic(includesZero: shows == .volume)).chartXScale(range: .plotDimension(startPadding: 6, endPadding: 10))
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.06)); AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.06)); AxisValueLabel() } }
        .frame(height: 190).sensoryFeedback(.selection, trigger: at?.0)
    }

    /// The same targets the next session will fill in.
    @ViewBuilder private func next(_ e: Exercise) -> some View {
        let all = model.routines + (model.program?.days ?? []), item = all.lazy.flatMap(\.items).first { $0.exercise == id }, ask = item.map(Ask.init) ?? Ask()
        if let last = Gym.lastBlock(id, in: model.sessions) {
            let sets = Gym.targets(e, ask, sets: item?.sets ?? max(1, last.block.sets), last: last.block.lifts, at: model.place)
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(title: "Next time")
                Text(sets.map { $0.words(e.kind) }.compacted).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(Color.lifting).fixedSize(horizontal: false, vertical: true)
                if [.weight, .eachHand].contains(e.kind) { Text("A rep more in every set, up to \(ask.high). Then the next weight your gym has, once your reps say you can do it at least \(ask.low) times.").font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            .cardBox()
        }
    }

    @ViewBuilder private func bests(_ e: Exercise) -> some View {
        let sets = model.sessions.flatMap { s in s.blocks.filter { $0.exercise.id == id }.flatMap(\.working).map { ($0, s.start) } }
        let rows = [1, 3, 5, 8, 10, 12, 15].compactMap { n -> (Int, Lift, Date)? in sets.filter { $0.0.reps >= n && $0.0.kilograms > 0 }.max { ($0.0.kilograms, $1.1) < ($1.0.kilograms, $0.1) }.map { (n, $0.0, $0.1) } }
        if rows.count > 1, e.kind != .assisted {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: "Heaviest for each count")
                ForEach(rows, id: \.0) { n, l, d in
                    HStack { Text(n == 1 ? "1 rep or more" : "\(n) reps or more"); Spacer(); Text(Show.weight(l.kilograms)).fontWeight(.semibold); Text(d.formatted(.dateTime.month(.abbreviated).day())).foregroundStyle(.secondary).frame(width: 62, alignment: .trailing) }.font(.subheadline).monospacedDigit()
                }
            }
            .cardBox()
        }
    }

    @ViewBuilder private func history(_ e: Exercise) -> some View {
        ForEach(model.sessions.filter { $0.blocks.contains { $0.exercise.id == id } }.prefix(40)) { s in
            let blocks = s.blocks.filter { $0.exercise.id == id }
            VStack(alignment: .leading, spacing: 8) {
                Button { model.modal = nil; model.card = .session(s.id) } label: { CardTitle(title: Show.day(s.start), detail: s.name, opens: true).contentShape(.rect) }.buttonStyle(Press())
                Text(blocks.flatMap(\.working).map { $0.words(e.kind) }.compacted).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                ForEach(blocks.map(\.note).filter { !$0.isEmpty }, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
            }
            .cardBox()
        }
    }
}

/// An exercise in a list, with its picture.
struct ExerciseRow<Trailing: View>: View {
    var exercise: Exercise
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 12) {
            MoveIcon(exercise: exercise, size: 46, fill: .well)
            VStack(alignment: .leading, spacing: 2) { Text(exercise.name).font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.85); Text(exercise.main.map(\.name).joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, 16).padding(.vertical, 8).contentShape(.rect)
    }
}

// MARK: Choosing

/// Every exercise, by name, muscle or equipment, with a way to add your own.
struct ExercisePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var title = "Add Exercises"
    /// Shows what trains the same thing first.
    var near: Exercise?
    /// Lets you take several at once.
    var many = false
    var pick: ([Exercise]) -> Void
    @State private var search = ""
    @State private var muscle: Muscle?
    @State private var gear: Gear?
    @State private var here = true
    @State private var taken: [Exercise] = []
    @State private var makes = false

    var body: some View {
        let often = Dictionary(grouping: model.sessions.prefix(30).flatMap { $0.blocks.map(\.exercise.id) }) { $0 }.mapValues(\.count)
        let mine = here && !model.you.gyms.isEmpty ? model.place.gear.union([.none]) : nil
        let fits = model.exercises.filter { e in
            (muscle.map { e.main.contains($0) } ?? true) && (gear.map { e.equipment == $0 } ?? true) && (mine.map { $0.contains(e.equipment) || e.equipment == .other } ?? true)
                && (search.isEmpty || search.split(separator: " ").allSatisfy { w in e.name.localizedCaseInsensitiveContains(w) || e.equipment.name.localizedCaseInsensitiveContains(w) || e.main.contains { $0.name.localizedCaseInsensitiveContains(w) } })
        }
        let isPlain = search.isEmpty && muscle == nil && gear == nil, close = isPlain ? near?.similar(in: fits) ?? [] : []
        let used = isPlain && near == nil ? fits.filter { often[$0.id] != nil }.sorted { (often[$0.id] ?? 0, $1.name) > (often[$1.id] ?? 0, $0.name) }.prefix(8).map { $0 } : [], rest = fits.filter { e in !used.contains(e) && !close.prefix(12).contains(e) && e != near }
        ZStack(alignment: .bottom) {
            VStack(spacing: 12) {
                SheetHeader(title: title, close: { dismiss() }) { Button("Make Your Own", systemImage: "plus") { makes = true }.buttonStyle(RoundStyle()) }.padding(.horizontal, 16).padding(.top, 16)
                HStack(spacing: 10) {
                    HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField("Name, muscle or equipment", text: $search).autocorrectionDisabled(); if !search.isEmpty { Button("Clear", systemImage: "xmark.circle.fill") { search = "" }.labelStyle(.iconOnly).foregroundStyle(.tertiary) } }
                        .padding(.horizontal, 14).frame(height: 46).background(Color.card, in: .rect(cornerRadius: 14))
                    Menu {
                        Picker("Equipment", selection: $gear) { Text("Any Equipment").tag(Gear?.none); ForEach(Gear.allCases.filter { g in g != .other && model.exercises.contains { $0.equipment == g } }, id: \.self) { Text($0.name).tag(Gear?.some($0)) } }
                        if !model.you.gyms.isEmpty { Toggle("Only What \(model.place.name) Has", isOn: $here) }
                    } label: { Image(systemName: "line.3.horizontal.decrease").font(.headline).foregroundStyle(gear != nil ? Color.onFill : .primary).frame(width: 46, height: 46).background(gear != nil ? Color.lifting : .card, in: .rect(cornerRadius: 14)).contentShape(.rect) }.accessibilityLabel("Equipment")
                }
                .padding(.horizontal, 16)
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Muscle.allCases, id: \.self) { m in
                            let on = muscle == m
                            Button(m.name) { withAnimation(.snappy) { muscle = on ? nil : m } }.font(.subheadline.weight(.semibold)).foregroundStyle(on ? Color.onFill : .lifting).padding(.horizontal, 14).frame(height: 36).background(on ? Color.lifting : .lifting.opacity(0.13), in: .capsule).buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if let near, !close.isEmpty { list("Closest to \(near.name)", Array(close.prefix(12)), often) }
                        if !used.isEmpty { list("What you do", used, often) }
                        list(used.isEmpty && close.isEmpty ? nil : "All of them", rest, often)
                        if fits.isEmpty { Nothing(symbol: "dumbbell", title: "Not Here", words: "Press + to add your own.").cardBox(24) }
                    }
                    .padding(.horizontal, 16).padding(.bottom, taken.isEmpty ? 24 : 96)
                }
                .scrollDismissesKeyboard(.immediately)
            }
            if !taken.isEmpty {
                Button("Add \(taken.count == 1 ? taken[0].name : "\(taken.count) Exercises")") { pick(taken) }.buttonStyle(WideStyle(tint: .lifting, filled: true)).lineLimit(1).padding(.horizontal, 16).padding(.bottom, 12)
                    .background { LinearGradient(colors: [.page.opacity(0), .page], startPoint: .top, endPoint: .center).padding(.top, -30).ignoresSafeArea() }.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: taken.isEmpty)
        .background(Color.page).presentationBackground(Color.page).presentationDragIndicator(.visible).tint(.lifting)
        .sheet(isPresented: $makes) { MakeExercise(name: search) { e in model.save(e); makes = false; if many { taken.append(e) } else { pick([e]) } }.own() }
    }

    @ViewBuilder private func list(_ name: String?, _ all: [Exercise], _ often: [String: Int]) -> some View {
        if !all.isEmpty {
            LazyVStack(spacing: 0) {
                if let name { CardTitle(title: name).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4) }
                ForEach(all) { e in
                    let n = taken.firstIndex(of: e)
                    Button { if many { if let n { taken.remove(at: n) } else { taken.append(e) } } else { pick([e]) } } label: {
                        ExerciseRow(exercise: e) {
                            if many { ZStack { Circle().strokeBorder(Color.primary.opacity(n == nil ? 0.2 : 0), lineWidth: 2); if let n { Circle().fill(Color.lifting); Text("\(n + 1)").font(.footnote.weight(.heavy)).monospacedDigit().foregroundStyle(Color.onFill) } }.frame(width: 26, height: 26) } else if let c = often[e.id] { Text("\(c)×").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                        }
                    }
                    .buttonStyle(Press()).accessibilityAddTraits(n != nil ? .isSelected : [])
                    if e.id != all.last?.id { Divider().padding(.leading, 74) }
                }
            }
            .background(Color.card, in: .rect(cornerRadius: 22))
        }
    }
}

private struct MakeExercise: View {
    @State var name: String
    var done: (Exercise) -> Void
    @State private var kind = Exercise.Kind.weight
    @State private var gear = Gear.other
    @State private var main: Set<Muscle> = []
    @State private var helpers: Set<Muscle> = []

    var body: some View {
        Page(title: "Your Own Exercise") {
            TextField("Name", text: $name).font(.headline).padding(.horizontal, 14).frame(height: 50).background(Color.card, in: .rect(cornerRadius: 14))
            VStack(spacing: 0) {
                HStack { Text("What you count"); Spacer(); Picker("What you count", selection: $kind) { ForEach(Exercise.Kind.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden() }.frame(minHeight: 48)
                Divider()
                HStack { Text("What you use"); Spacer(); Picker("What you use", selection: $gear) { ForEach(Gear.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden() }.frame(minHeight: 48)
            }
            .padding(.horizontal, 16).background(Color.card, in: .rect(cornerRadius: 22))
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: "What it trains", detail: "Tap again if it only helps")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                    ForEach(Muscle.allCases, id: \.self) { m in
                        let state = main.contains(m) ? 2 : helpers.contains(m) ? 1 : 0
                        Button(m.name) { if state == 0 { main.insert(m) } else if state == 2 { main.remove(m); helpers.insert(m) } else { helpers.remove(m) } }
                            .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(state == 2 ? Color.onFill : state == 1 ? .lifting : .primary).frame(maxWidth: .infinity, minHeight: 40)
                            .background(state == 2 ? Color.lifting : state == 1 ? .lifting.opacity(0.2) : .well, in: .rect(cornerRadius: 11)).buttonStyle(Press()).accessibilityValue(["Not used", "Helps", "Main"][state])
                    }
                }
            }
            .cardBox()
            Button("Add It") { done(Exercise(id: "own-\(UUID().uuidString)", name: name.trimmingCharacters(in: .whitespaces), kind: kind, gear: gear, main: Muscle.allCases.filter(main.contains), helpers: Muscle.allCases.filter(helpers.contains))) }
                .buttonStyle(WideStyle(tint: .lifting, filled: true)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || main.isEmpty)
        }
        .tint(.lifting)
    }
}
