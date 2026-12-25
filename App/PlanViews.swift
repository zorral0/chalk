import ChalkCore
import SwiftUI

struct PlanCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.you.planned {
            VStack(alignment: .leading, spacing: 10) {
                Button { model.modal = .plan } label: { CardTitle(title: "This week’s plan", opens: true).contentShape(.rect) }.buttonStyle(Press())
                PlanWeek(ahead: 0)
            }
            .cardBox()
        } else {
            Button { model.modal = .plan } label: {
                HStack(spacing: 14) {
                    Image(systemName: "calendar.badge.plus").font(.title2.weight(.semibold)).foregroundStyle(Color.accentColor).frame(width: 48, height: 48).background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 2) { Text("Plan your week").font(.headline); Text("Runs and lifts together, so heavy legs never land the day before a hard run.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                    Spacer(minLength: 0)
                    Chevron()
                }
                .cardBox().contentShape(.rect)
            }
            .buttonStyle(Press())
        }
    }
}

/// Seven days with what each one is for.
struct PlanWeek: View {
    @Environment(AppModel.self) private var model
    var ahead: Int

    var body: some View {
        let start = Calendar.current.date(byAdding: .weekOfYear, value: ahead, to: AppModel.week(of: .now)) ?? .now, plans = model.plan(weeksAhead: ahead)
        VStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let day = Calendar.current.date(byAdding: .day, value: i, to: start) ?? start, on = plans.filter { $0.weekday == Calendar.current.component(.weekday, from: day) }, today = Calendar.current.isDateInToday(day)
                if i > 0 { Divider() }
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) { Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption.weight(.bold)); Text(day.formatted(.dateTime.day())).font(.headline).monospacedDigit() }
                        .foregroundStyle(today ? Color.accentColor : .primary).frame(width: 40)
                    VStack(alignment: .leading, spacing: 8) {
                        if on.isEmpty { Text("Rest").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading) }
                        ForEach(on) { p in
                            let done = p.isRun ? model.runs.contains { Calendar.current.isDate($0.start, inSameDayAs: day) } : model.sessions.contains { Calendar.current.isDate($0.start, inSameDayAs: day) }
                            Button { if let w = p.workout { model.modal = .workout(w) } } label: {
                                HStack(spacing: 10) {
                                    Capsule().fill(p.isRun ? Color.running : .lifting).frame(width: 4, height: 32)
                                    VStack(alignment: .leading, spacing: 0) { Text(p.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary); Text(p.detail(model)).font(.footnote).foregroundStyle(.secondary) }
                                    Spacer(minLength: 0)
                                    if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(p.isRun ? Color.running : .lifting).accessibilityLabel("Done") } else if p.workout != nil { Chevron() }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(Press()).disabled(p.workout == nil)
                        }
                    }
                }
                .padding(.vertical, 9)
            }
        }
    }
}

struct PlanPage: View {
    @Environment(AppModel.self) private var model
    @State private var ahead = 0

    var body: some View {
        @Bindable var model = model
        let h = $model.you.habits, count = weeks
        Page(title: "Your Plan") {
            VStack(alignment: .leading, spacing: 4) {
                Stepper("\(Show.count(model.you.habits.runs, "run")) a week", value: h.runs, in: 1...6).frame(minHeight: 44)
                Divider()
                Stepper(model.you.habits.lifts == 0 ? "No lifting" : "\(Show.count(model.you.habits.lifts, "lift")) a week", value: h.lifts, in: 0...4).frame(minHeight: 44)
                Divider()
                HStack { Text("Long run on"); Spacer(); Picker("Long run on", selection: h.longDay) { ForEach(1...7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) } }.labelsHidden() }.frame(minHeight: 44)
                Divider()
                Toggle("Training for a race", isOn: Binding(get: { model.you.habits.race != nil }, set: { model.you.habits.race = $0 ? Calendar.current.date(byAdding: .weekOfYear, value: 10, to: .now) : nil; model.you.habits.raceDistance = $0 ? 10000 : nil })).frame(minHeight: 44)
                if let race = model.you.habits.race {
                    DatePicker("Race day", selection: Binding(get: { race }, set: { model.you.habits.race = $0 }), in: Date.now..., displayedComponents: .date).frame(minHeight: 44)
                    HStack { Text("Distance"); Spacer(); Picker("Distance", selection: Binding(get: { model.you.habits.raceDistance ?? 10000 }, set: { model.you.habits.raceDistance = $0 })) { ForEach([Mark.k5, .k10, .half, .marathon], id: \.rawValue) { Text($0.name).tag($0.rawValue) } }.labelsHidden() }.frame(minHeight: 44)
                }
            }
            .cardBox()
            if model.you.planned {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Button("Earlier", systemImage: "chevron.left") { withAnimation { ahead -= 1 } }.disabled(ahead == 0).buttonStyle(RoundStyle(size: 38, fill: .well))
                        Spacer()
                        VStack(spacing: 1) { Text(ahead == 0 ? "This week" : ahead == 1 ? "Next week" : "In \(ahead) weeks").font(.headline); Text(total).font(.footnote).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Later", systemImage: "chevron.right") { withAnimation { ahead += 1 } }.disabled(ahead >= count - 1).buttonStyle(RoundStyle(size: 38, fill: .well))
                    }
                    PlanWeek(ahead: ahead)
                }
                .cardBox()
                Button("Stop Following a Plan") { withAnimation { model.you.planned = false } }.buttonStyle(WideStyle())
            } else {
                Button("Make My Plan") { withAnimation { model.you.planStart = AppModel.week(of: .now); model.you.planned = true } }.buttonStyle(WideStyle(filled: true))
            }
            Text("Distance starts from your last four weeks and grows by 7% at most, with an easier week every fourth. Hard runs never land on neighboring days. If something hurts, rest: a plan can’t feel that.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 10)
        }
    }

    private var weeks: Int { max(1, min(16, (model.you.habits.race.flatMap { Calendar.current.dateComponents([.weekOfYear], from: AppModel.week(of: .now), to: $0).weekOfYear } ?? 7) + 1)) }
    private var total: String { let p = model.plan(weeksAhead: ahead); return [Show.far(p.map(\.distance).reduce(0, +)), p.contains(where: \.isLift) ? Show.count(p.filter(\.isLift).count, "lift") : nil].compactMap { $0 }.joined(separator: " · ") }
}

/// The steps of a workout, before you run it.
struct WorkoutPage: View {
    @Environment(AppModel.self) private var model
    var workout: Workout

    var body: some View {
        let easy = Effortful.easy.pace(model.over.score ?? 38)
        Page(title: workout.name, detail: "About \(Show.far(workout.distance(easy: (easy.lowerBound + easy.upperBound) / 2)))") {
            ForEach(Array(workout.sets.enumerated()), id: \.offset) { _, s in
                VStack(alignment: .leading, spacing: 10) {
                    if s.times > 1 { Text("\(s.times) times").font(.headline).foregroundStyle(Color.running) }
                    ForEach(Array(s.steps.enumerated()), id: \.offset) { _, step in StepRow(step: step) }
                }
                .cardBox()
            }
            Button { model.modal = nil; model.recorder.workout = workout; model.recorder.indoor = false; model.card = .start } label: { Label("Run This", systemImage: "figure.run") }.buttonStyle(WideStyle(filled: true)).disabled(model.recorder.phase != .idle)
            Text("Paces come from the fastest you’ve run lately. The steps stay on screen while you run, and are called out if sound is on.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 10)
        }
    }
}

extension Step {
    var name: String { switch kind { case .warmUp: "Warm up"; case .work: "Go"; case .rest: "Recover"; case .coolDown: "Cool down" } }
    var goalWords: String {
        switch goal {
        case .distance(let d): d < 1000 || !d.truncatingRemainder(dividingBy: 1000).isZero ? "\(Int(d)) m" : "\(Int(d / 1000)) km"
        case .time(let t): Show.clock(t)
        case .open: "As long as you like"
        }
    }
}

struct StepRow: View {
    var step: Step
    var body: some View {
        HStack(spacing: 12) {
            Capsule().fill(step.kind == .work ? Color.running : Color.running.opacity(0.3)).frame(width: 5, height: 38)
            VStack(alignment: .leading, spacing: 1) { Text(step.name).font(.subheadline.weight(.semibold)); if let p = step.pace { Text("\(Show.paceOnly(p.lowerBound))–\(Show.pace(p.upperBound))").font(.footnote).foregroundStyle(.secondary).monospacedDigit() } }
            Spacer()
            Text(step.goalWords).font(.headline).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Goals

extension Goal {
    /// From when it counts, and to when.
    var span: DateInterval { Calendar.current.dateInterval(of: period == .week ? .weekOfYear : period == .month ? .month : .year, for: .now) ?? DateInterval(start: .now, duration: 1) }
    @MainActor func done(_ model: AppModel) -> Double {
        let s = span, runs = model.runs.filter { s.contains($0.start) }, lifts = model.sessions.filter { s.contains($0.start) }
        return switch kind {
        case .distance: runs.reduce(0) { $0 + (model.digests[$1.id]?.distance ?? 0) }
        case .time: runs.reduce(0) { $0 + (model.digests[$1.id]?.moving ?? 0) } + lifts.reduce(0) { $0 + $1.length }
        case .runs: Double(runs.count)
        case .lifts: Double(lifts.count)
        }
    }
    func show(_ x: Double) -> String { switch kind { case .distance: Show.far(x); case .time: Show.span(x); case .runs: Show.count(Int(x), "run"); case .lifts: Show.count(Int(x), "lift") } }
    var tint: Color { kind == .lifts ? .lifting : .running }
}

struct GoalRow: View {
    @Environment(AppModel.self) private var model
    var goal: Goal

    var body: some View {
        let done = goal.done(model), part = min(1, done / max(1, goal.target)), s = goal.span, gone = min(1, max(0, Date.now.timeIntervalSince(s.start) / s.duration)), days = max(1, Int(s.end.timeIntervalSinceNow / 86400) + 1)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(goal.show(goal.target)) \(goal.period == .week ? "this week" : goal.period == .month ? "this month" : "this year")").font(.subheadline.weight(.semibold))
                Spacer()
                Text(goal.show(done)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            GeometryReader { b in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.well)
                    Wipe { Capsule().fill(goal.tint).frame(width: max(part > 0 ? 12 : 0, b.size.width * part)).frame(maxWidth: .infinity, alignment: .leading) }
                    // Where you'd be if you went at it evenly.
                    if part < 1 { Capsule().fill(Color.primary.opacity(0.55)).frame(width: 3, height: 18).offset(x: b.size.width * gone - 1.5) }
                }
            }
            .frame(height: 12).padding(.vertical, 2)
            Text(part >= 1 ? "Done, with \(Show.count(days, "day")) to spare." : "\(goal.show(goal.target - done)) to go in \(Show.count(days, "day")).").font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct GoalsCard: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button { model.modal = .goals } label: { VStack(alignment: .leading, spacing: 16) { CardTitle(title: "Goals", opens: true); ForEach(model.you.goals) { GoalRow(goal: $0) } }.cardBox().contentShape(.rect) }.buttonStyle(Press())
    }
}

struct GoalsPage: View {
    @Environment(AppModel.self) private var model
    @State private var kind = Goal.Kind.distance
    @State private var period = Goal.Period.week
    @State private var amount = 30.0

    var body: some View {
        Page(title: "Goals") {
            ForEach(model.you.goals) { g in
                HStack(alignment: .top, spacing: 8) {
                    GoalRow(goal: g)
                    Menu { Button("Remove", systemImage: "trash", role: .destructive) { withAnimation { model.you.goals.removeAll { $0.id == g.id } } } } label: { Image(systemName: "ellipsis").foregroundStyle(Color(.secondaryLabel)).frame(width: 34, height: 28).contentShape(.rect) }.accessibilityLabel("Change")
                }
                .cardBox()
            }
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "New goal")
                Pills(options: [(.distance, "Distance"), (.time, "Time"), (.runs, "Runs"), (.lifts, "Lifts")], selection: $kind)
                Pills(options: [(.week, "Week"), (.month, "Month"), (.year, "Year")], selection: $period)
                HStack {
                    Button("Less", systemImage: "minus") { amount = max(step, amount - step) }.buttonStyle(RoundStyle(fill: .well)).buttonRepeatBehavior(.enabled)
                    Spacer()
                    Amount(text: new.show(new.target), style: .largeTitle).contentTransition(.numericText())
                    Spacer()
                    Button("More", systemImage: "plus") { amount += step }.buttonStyle(RoundStyle(fill: .well)).buttonRepeatBehavior(.enabled)
                }
                if let was = lately { Text(was).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
                Button("Add Goal") { withAnimation { model.you.goals.append(new) } }.buttonStyle(WideStyle(filled: true))
            }
            .cardBox()
        }
        .onChange(of: kind, initial: true) { reset() }.onChange(of: period) { reset() }
        .sensoryFeedback(.selection, trigger: amount)
    }

    private var new: Goal { Goal(kind: kind, period: period, target: kind == .distance ? amount * Show.unit : kind == .time ? amount * 3600 : amount) }
    private var step: Double { kind == .distance ? (period == .week ? 5 : period == .month ? 10 : 50) : kind == .time ? (period == .week ? 0.5 : period == .month ? 2 : 10) : period == .year ? 5 : 1 }
    private var weeks: Double { period == .week ? 1 : period == .month ? 4.35 : 52 }
    private var usual: Double {
        let w = model.over.weeks.dropLast().suffix(4)
        guard !w.isEmpty else { return 0 }
        let sum: Double = switch kind { case .distance: w.reduce(0) { $0 + $1.distance / Show.unit }; case .time: w.reduce(0) { $0 + $1.time / 3600 }; case .runs: w.reduce(0) { $0 + Double($1.runs) }; case .lifts: w.reduce(0) { $0 + Double($1.lifts) } }
        return sum / Double(w.count)
    }
    /// Starts a little above what you already do.
    private func reset() { let base = usual * weeks * 1.1; amount = max(step, (base > 0 ? base : (kind == .distance ? 15 : kind == .time ? 2 : 2) * weeks) / step).rounded(.up) * step }
    private var lately: String? { usual > 0 ? "You’ve been doing about \(Goal(kind: kind, period: .week, target: 1).show(kind == .distance ? usual * Show.unit : kind == .time ? usual * 3600 : usual.rounded())) a week." : nil }
}

// MARK: Calendar

struct CalendarPage: View {
    @Environment(AppModel.self) private var model
    @State private var size = Size.load
    enum Size: String, CaseIterable { case load = "Load", distance = "Distance", time = "Time" }

    var body: some View {
        let weeks = Array(model.over.weeks.reversed())
        Page(title: "Calendar") {
            Pills(options: Size.allCases.map { ($0, $0.rawValue) }, selection: $size)
            if weeks.isEmpty { Nothing(symbol: "calendar", title: "Nothing Yet", words: "Each day you train gets a circle, bigger for more.").cardBox(24) }
            let days = Dictionary(grouping: model.entries) { Calendar.current.startOfDay(for: $0.start) }, top = days.values.map { $0.map(amount).reduce(0, +) }.sorted().dropLast(days.count / 20).last ?? 1
            LazyVStack(spacing: 0) {
                if !weeks.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in Text((Calendar.current.date(byAdding: .day, value: i, to: AppModel.week(of: .now)) ?? .now).formatted(.dateTime.weekday(.narrow))).frame(maxWidth: .infinity) }
                        Text(size.rawValue).frame(width: 62, alignment: .trailing)
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                ForEach(weeks) { w in
                    if let label = month(w.start) { Text(label).font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 6) }
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in
                            let day = Calendar.current.date(byAdding: .day, value: i, to: w.start) ?? w.start, on = days[Calendar.current.startOfDay(for: day)] ?? []
                            cell(day, on, top)
                        }
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(total(w)).font(.footnote.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                            if model.you.weeksOff.contains(w.start) { Text("Off").font(.caption2).foregroundStyle(.secondary) }
                        }
                        .frame(width: 62, alignment: .trailing)
                        .contentShape(.rect)
                        .contextMenu { Button(model.you.weeksOff.contains(w.start) ? "Count This Week" : "I Was Away or Ill", systemImage: "bed.double") { model.you.weeksOff.formSymmetricDifference([w.start]) } }
                    }
                    .frame(height: 50)
                }
            }
            .cardBox()
            Text("Hold a week’s total to mark it as away or ill, so it doesn’t change what counts as usual.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 12)
        }
    }

    private func amount(_ e: Entry) -> Double {
        switch (size, e) {
        case (.load, _): model.over.scores[e.id]?.load ?? 0
        case (.distance, .run(_, let d)): d.distance
        case (.distance, .gym): 0
        case (.time, .run(_, let d)): d.moving
        case (.time, .gym(let g)): g.length
        }
    }
    private func total(_ w: Overview.Week) -> String { switch size { case .load: "\(Int(w.load.rounded()))"; case .distance: Show.far(w.distance); case .time: Show.span(w.time) } }
    private func month(_ start: Date) -> String? {
        let c = Calendar.current, end = c.date(byAdding: .day, value: 6, to: start) ?? start
        // Weeks run backwards here, so a month's name goes above the week it ends in.
        let next = c.date(byAdding: .day, value: 7, to: end) ?? end
        return start == model.over.weeks.last?.start || c.component(.month, from: end) != c.component(.month, from: next) ? end.formatted(.dateTime.month(.wide).year()) : nil
    }

    @ViewBuilder private func cell(_ day: Date, _ on: [Entry], _ top: Double) -> some View {
        let sum = on.map(amount).reduce(0, +), d = 11 + 23 * sqrt(min(1, sum / max(1, top)))
        let run = on.filter { if case .run = $0 { true } else { false } }.map(amount).reduce(0, +)
        Menu {
            ForEach(on) { e in Button { model.modal = nil; model.card = e.card } label: { switch e { case .run(let r, let d): Label("\(r.name), \(Show.far(d.distance))", systemImage: "figure.run"); case .gym(let g): Label(g.name, systemImage: "dumbbell") } } }
        } label: {
            ZStack {
                if on.isEmpty { Text(day.formatted(.dateTime.day())).font(.caption2).monospacedDigit().foregroundStyle(day > .now ? .quaternary : .tertiary) } else {
                    // The violet part is lifting's share.
                    Circle().fill(Color.lifting).overlay(alignment: .top) { Color.running.frame(height: sum > 0 ? d * run / sum : d) }.clipShape(.circle).frame(width: d, height: d)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 50).contentShape(.rect)
        }
        .disabled(on.isEmpty)
        .accessibilityLabel("\(day.formatted(.dateTime.month().day())): \(on.isEmpty ? "nothing" : Show.count(on.count, "session"))")
    }
}

// MARK: The year

struct ReviewPage: View {
    @Environment(AppModel.self) private var model
    let year: Int
    @State private var shown: Int?

    var body: some View {
        let years = Set(model.entries.map { Calendar.current.component(.year, from: $0.start) }).sorted(by: >), y = shown ?? year
        let runs = model.runs.filter { Calendar.current.component(.year, from: $0.start) == y }, lifts = model.sessions.filter { Calendar.current.component(.year, from: $0.start) == y }, d = runs.compactMap { model.digests[$0.id] }, far = d.map(\.distance).reduce(0, +)
        Page(title: String(y), detail: y == Calendar.current.component(.year, from: .now) ? "So far" : nil) {
            if years.count > 1 { Pills(options: years.prefix(4).map { ($0, String($0)) }, selection: Binding(get: { y }, set: { shown = $0 })) }
            VStack(alignment: .leading, spacing: 4) {
                Amount(text: Show.distance(far, places: 0), style: .largeTitle, counts: true).foregroundStyle(Color.running).id(y)
                Text(compare(far)).font(.subheadline).foregroundStyle(.secondary)
                Months(values: (1...12).map { m in runs.filter { Calendar.current.component(.month, from: $0.start) == m }.reduce(0) { $0 + (model.digests[$1.id]?.distance ?? 0) } }).frame(height: 96).padding(.top, 12)
            }
            .cardBox(20)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                StatWell(stat: Stat(value: "\(runs.count)", name: "Runs", symbol: "figure.run")); StatWell(stat: Stat(value: Show.span(d.map(\.moving).reduce(0, +)), name: "On your feet", symbol: "clock"))
                StatWell(stat: Stat(value: Show.height(d.map(\.up).reduce(0, +)), name: "Climbed", symbol: "arrow.up.right")); StatWell(stat: Stat(value: d.map(\.distance).max().map { Show.far($0) } ?? "–", name: "Longest", symbol: "arrow.left.and.right"))
                StatWell(stat: Stat(value: "\(lifts.count)", name: "Gym sessions", symbol: "dumbbell.fill")); let sets = lifts.map(\.sets).reduce(0, +); StatWell(stat: sets > 0 || lifts.isEmpty ? Stat(value: sets.formatted(), name: "Sets", symbol: "checkmark.circle") : Stat(value: Show.span(lifts.map(\.length).reduce(0, +)), name: "In the gym", symbol: "clock"))
            }
            .cardBox(12)
            let bests = [Mark.k1, .mile, .k5, .k10, .half].compactMap { m in model.over.records[m]?.first { r in Calendar.current.component(.year, from: r.date) == y }.map { (m, $0) } }
            if !bests.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(title: "Fastest this year")
                    ForEach(bests, id: \.0) { m, r in
                        HStack { Text(m.name); if model.over.records[m]?.first?.run == r.run { Text("Best ever").font(.caption.weight(.bold)).foregroundStyle(Color.running).padding(.horizontal, 8).padding(.vertical, 3).background(Color.running.opacity(0.13), in: .capsule) }; Spacer(); Text(Show.clock(r.time)).fontWeight(.semibold).monospacedDigit() }.font(.subheadline)
                    }
                }
                .cardBox()
            }
            if !lifts.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(title: "What you trained")
                    BodyFigure(sets: Gym.sets(lifts), full: max(10, Gym.sets(lifts).values.max() ?? 10)).frame(height: 230)
                    if let most = Gym.sets(lifts).max(by: { $0.value < $1.value }) { Text("\(most.key.name) most, with \(Show.sets(most.value)) sets.").font(.subheadline).foregroundStyle(.secondary) }
                }
                .cardBox()
            }
        }
    }

    private func compare(_ m: Double) -> String { let x = m / 42195; return x < 1 ? "Running" : "Running, or \(Show.number(x, x < 10 ? 1 : 0)) marathons" }
}

private struct Months: View {
    var values: [Double]
    var body: some View {
        let top = max(1, values.max() ?? 1), now = Calendar.current.component(.month, from: .now)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(values.indices, id: \.self) { i in
                VStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 4).fill(values[i] > 0 ? Color.running.opacity(values[i] == top ? 1 : 0.55) : .well).frame(height: max(4, 72 * values[i] / top))
                    Text(Calendar.current.veryShortMonthSymbols[i]).font(.caption2.weight(i + 1 == now ? .bold : .medium)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .accessibilityElement().accessibilityLabel("Distance each month")
    }
}
