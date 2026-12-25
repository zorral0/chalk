import ChalkCore
import SwiftUI

/// Where the start page can lead.
enum Door: Hashable { case goal, dial(isTime: Bool), race, mark(Double), ways, way(UUID), intervals, settings, pages, page(Screen.ID), field(Screen.ID, Int), alerts, stretches }

/// Everything there is to start, today's plan first.
struct StartBody: View {
    var today: [WatchNews.Day] = []
    var routines: [Routine] = []
    /// The next day of your program.
    var next: WatchNews.Coming?
    var week: WatchNews.Week?
    var problem: String?
    var waiting = 0
    var signal = RunRecorder.Signal.finding
    var hasMarks = true, hasWays = true
    var run: (RunPlan) -> Void = { _ in }
    var open: (Door) -> Void = { _ in }
    /// Nil for a session with nothing in it yet.
    var lift: (Routine?) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let problem { Text(problem).font(.system(size: 14)).padding(.bottom, 4) }
            if !today.isEmpty {
                Heading("Today")
                ForEach(today) { day in
                    let isRun = day.planned.isRun
                    Row(day.name, detail(day), isRun ? "figure.run" : "dumbbell.fill", isRun ? .running : .lifting, filled: true) {
                        if isRun { run(RunPlan(workout: day.planned.workout)) } else { lift(routine(day)) }
                    }
                }
                Heading("Something else").padding(.top, 4)
            }
            Row("Run", gps, "figure.run", .running, filled: today.isEmpty) { run(RunPlan()) }
            Row("Set a Goal", "Distance or time", "target", .running) { open(.goal) }
            if hasMarks { Row("Race Yourself", "Your best, or a pace", "stopwatch.fill", .running) { open(.race) } }
            if hasWays { Row("Routes", "Follow or beat one", "point.topleft.down.to.point.bottomright.curvepath.fill", .running) { open(.ways) } }
            Row("Intervals", "Build a workout", "repeat", .running) { open(.intervals) }
            Row("Treadmill", "From your steps", "figure.run.treadmill", .running) { run(RunPlan(isIndoor: true)) }
            Heading("Gym").padding(.top, 6)
            if let next, !today.contains(where: { $0.routine == next.id }) { Row(next.routine.name, next.words, "calendar", .lifting) { lift(next.routine) } }
            ForEach(routines) { r in Row(r.name, Show.count(r.items.count, "exercise"), "dumbbell.fill", .lifting) { lift(r) } }
            Row("Empty Session", "Pick as you go", "plus", .lifting) { lift(nil) }
            if let week { WeekCard(week: week).padding(.top, 6) }
            Row("Settings", "Pages, laps and alerts", "gearshape.fill", .white) { open(.settings) }.padding(.top, 6)
            if waiting > 0 {
                Label("\(waiting) waiting for your iPhone", systemImage: "iphone").labelStyle(Tight()).font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var gps: String {
        switch signal { case .good: "GPS is ready"; case .off: "Location is off"; default: "Finding GPS" }
    }

    private func detail(_ day: WatchNews.Day) -> String {
        if day.planned.isRun { return day.planned.distance > 0 ? Show.far(day.planned.distance) : "Run" }
        if let next, next.id == day.routine { return next.words }
        return routine(day).map { Show.count($0.items.count, "exercise") } ?? "Gym"
    }
    private func routine(_ day: WatchNews.Day) -> Routine? { next?.id == day.routine ? next?.routine : routines.first { $0.id == day.routine } }
}

struct Heading: View {
    var words: String
    init(_ words: String) { self.words = words }
    var body: some View { Text(words).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader) }
}

/// One thing to press, with an icon and a line about it.
struct Row: View {
    var name: String
    var detail: String
    var symbol: String?
    var tint: Color
    var filled = false
    var isOn = false
    var action: () -> Void

    init(_ name: String, _ detail: String = "", _ symbol: String? = nil, _ tint: Color = .running, filled: Bool = false, isOn: Bool = false, action: @escaping () -> Void) {
        self.name = name; self.detail = detail; self.symbol = symbol; self.tint = tint; self.filled = filled; self.isOn = isOn; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 24).foregroundStyle(filled ? Color.onFill : tint) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.system(size: 17, weight: .semibold)).foregroundStyle(filled ? Color.onFill : .white)
                    if !detail.isEmpty { Text(detail).font(.system(size: 13)).monospacedDigit().foregroundStyle(filled ? Color.onFill.opacity(0.75) : .secondary) }
                }
                .lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if isOn { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(tint) }
            }
            .padding(.horizontal, 10).frame(minHeight: detail.isEmpty ? 42 : 50)
            .background(filled ? tint : Color.card, in: .rect(cornerRadius: 16)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// This week so far, and how fit and rested you are.
struct WeekCard: View {
    var week: WatchNews.Week

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Heading("This week")
            HStack(alignment: .firstTextBaseline) {
                Figure(Show.number(week.distance / Show.unit, 1), Show.unitName, size: 28, tint: .running)
                Spacer(minLength: 4)
                if let goal = week.goal, goal > 0 { Text("of \((goal / Show.unit).formatted(.number.precision(.fractionLength(0...1)))) \(Show.unitName)").font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary) }
            }
            if let goal = week.goal, goal > 0 {
                Capsule().fill(Color.well).frame(height: 6).overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(Color.running).frame(width: max(6, g.size.width * min(1, week.distance / goal))) } }.accessibilityHidden(true)
            }
            Text([Show.count(week.runs, "run"), Show.count(week.lifts, "lift"), "load \(Int(week.load.rounded()))"].joined(separator: " · ")).font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Text("Fitness \(Int(week.fitness.rounded())), form \(week.form >= 0.5 ? "+" : "")\(Show.signless(week.form))").font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.card, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

// MARK: Goals

/// A distance or a time to reach.
struct GoalBody: View {
    var run: (RunPlan) -> Void = { _ in }
    var open: (Door) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Heading("Distance")
            ForEach(Self.distances, id: \.self) { d in Row(Self.name(d), action: { run(RunPlan(goal: .distance(d))) }) }
            Row("Another Distance") { open(.dial(isTime: false)) }
            Heading("Time").padding(.top, 4)
            ForEach([20, 30, 45, 60, 90], id: \.self) { m in Row("\(m) minutes", action: { run(RunPlan(goal: .time(Double(m) * 60))) }) }
            Row("Another Time") { open(.dial(isTime: true)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static var distances: [Double] { (Show.metric ? [3, 5, 8, 10, 15].map { $0 * 1000 } : [1, 2, 3].map { $0 * 1609.344 } + [5000, 10000]) + [21097.5, 42195] }
    static func name(_ d: Double) -> String { Mark(rawValue: d)?.name ?? Show.distance(d, places: 0) }
}

/// A goal of your own, set with the Crown.
struct DialPage: View {
    var isTime: Bool
    var run: (RunPlan) -> Void = { _ in }
    /// Minutes, or tenths of a kilometer or mile.
    @State private var turned: Double
    @FocusState private var isTurning: Bool

    init(isTime: Bool, run: @escaping (RunPlan) -> Void = { _ in }) { self.isTime = isTime; self.run = run; _turned = State(initialValue: isTime ? 40 : 65) }

    var body: some View {
        Fit { k in
            VStack(alignment: .leading, spacing: 0) {
                Text(isTime ? "How long?" : "How far?").font(.system(size: 18 * k, weight: .bold))
                Spacer(minLength: 0)
                Figure(isTime ? "\(Int(turned))" : Show.number(turned / 10, 1), isTime ? "min" : Show.unitName, size: 56 * k, tint: .running)
                Text("Turn the Crown to change it").font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button("Start") { run(RunPlan(goal: isTime ? .time(turned * 60) : .distance(turned / 10 * Show.unit))) }.buttonStyle(BigButton(filled: true, height: 42 * k))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .crown(turned, in: 1...(isTime ? 600 : 1000), quick: true) { turned = $0 }
            .focused($isTurning)
        }
        .onAppear { isTurning = true }
    }
}

/// The distances you've run, with your best over each.
struct RaceBody: View {
    var marks: [WatchNews.Mark]
    var open: (Door) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Pick a distance. You’ll see how far ahead or behind you are all the way.").font(.system(size: 13)).foregroundStyle(.secondary).padding(.bottom, 2)
            ForEach(marks) { m in Row(m.name, m.best.map { "Best \(Show.clock($0))" } ?? "Not run yet", "stopwatch.fill") { open(.mark(m.distance)) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Which time to beat over one distance.
struct MarkPage: View {
    var mark: WatchNews.Mark
    var run: (RunPlan) -> Void = { _ in }
    /// Seconds, five at a time.
    @State private var fives: Double
    @FocusState private var isTurning: Bool

    init(mark: WatchNews.Mark, run: @escaping (RunPlan) -> Void = { _ in }) {
        self.mark = mark; self.run = run
        _fives = State(initialValue: ((mark.best ?? mark.likely ?? mark.distance * 0.36) / 5).rounded(.down))
    }

    private var time: TimeInterval { fives * 5 }

    var body: some View {
        Fit { k in
            VStack(alignment: .leading, spacing: 0) {
                Text(mark.name).font(.system(size: 18 * k, weight: .bold))
                Figure(Show.clock(time), size: 50 * k, tint: .running).frame(height: 52 * k)
                Text("\(Show.paceOnly(time / mark.distance)) /\(Show.unitName)").font(.system(size: 16 * k, weight: .semibold)).monospacedDigit()
                Text(words).font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit().lineLimit(2).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Button("Start") { run(RunPlan(chase: Chase(name: "\(mark.name) in \(Show.clock(time))", distance: mark.distance, time: time))) }.buttonStyle(BigButton(filled: true, height: 40 * k))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .crown(fives, in: 6...8640, quick: true) { fives = $0 }
            .focused($isTurning)
        }
        .onAppear { isTurning = true }
    }

    private var words: String {
        if let best = mark.best {
            let gap = best - time
            return gap >= 1 ? "\(Show.clock(gap)) better than your best" : "Your best is \(Show.clock(best))"
        }
        return mark.likely.map { "Today you’d likely run \(Show.clock($0))" } ?? "Turn the Crown to change it"
    }
}

// MARK: Routes

struct WaysBody: View {
    var ways: [Way]
    var open: (Door) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(ways) { w in
                Button { open(.way(w.id)) } label: {
                    HStack(spacing: 10) {
                        Trace(path: w.path).stroke(Color.running, style: .init(lineWidth: 2.5, lineCap: .round, lineJoin: .round)).frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(w.name).font(.system(size: 16, weight: .semibold))
                            Text("\(Show.distance(w.distance, places: 1)) · \(w.times == 1 ? w.ran.formatted(.dateTime.month(.abbreviated).day()) : "\(w.times) times")").font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).frame(minHeight: 54).background(Color.card, in: .rect(cornerRadius: 16)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WayBody: View {
    var way: Way
    var run: (RunPlan) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Trace(path: way.path).stroke(Color.running, style: .init(lineWidth: 3.5, lineCap: .round, lineJoin: .round)).frame(height: 86).frame(maxWidth: .infinity).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline) { Figure(Show.number(way.distance / Show.unit, 1), Show.unitName, size: 24); Spacer(minLength: 4); Text(way.name).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7) }
            Row("Follow It", "On the map", "location.fill", filled: true) { run(RunPlan(way: way)) }
            Row("Beat Your Best", Show.clock(way.best.time), "stopwatch.fill") { run(RunPlan(chase: way.best, way: way)) }
            if way.times > 1, way.last != way.best { Row("Beat Last Time", Show.clock(way.last.time), "clock.arrow.circlepath") { run(RunPlan(chase: way.last, way: way)) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The shape of a way round, north up.
struct Trace: Shape {
    var path: [Place]
    func path(in r: CGRect) -> Path {
        guard let a = path.map(\.latitude).min(), let b = path.map(\.latitude).max(), let c = path.map(\.longitude).min(), let d = path.map(\.longitude).max() else { return Path() }
        // A degree east is shorter than a degree north everywhere but on the equator.
        let squash = cos((a + b) / 2 * .pi / 180), wide = max(1e-9, (d - c) * squash), tall = max(1e-9, b - a), scale = min(r.width / wide, r.height / tall)
        return Path { p in p.addLines(path.map { CGPoint(x: r.midX + (($0.longitude - (c + d) / 2) * squash) * scale, y: r.midY - ($0.latitude - (a + b) / 2) * scale) }) }
    }
}

// MARK: Intervals

/// A workout you put together on the watch.
struct Recipe: Codable, Hashable, Sendable {
    /// Seconds, or none.
    var warmUp = 600.0, coolDown = 300.0
    var times = 6
    var work = Step.Goal.distance(400), rest = Step.Goal.time(90)

    var workout: Workout {
        var sets: [Workout.Set] = []
        if warmUp > 0 { sets.append(.init(1, [Step(.warmUp, .time(warmUp))])) }
        // No rest after the last one, which goes straight to the cool down.
        if times > 1 { sets.append(.init(times - 1, [Step(.work, work), Step(.rest, rest)])) }
        sets.append(.init(1, [Step(.work, work)]))
        if coolDown > 0 { sets.append(.init(1, [Step(.coolDown, .time(coolDown))])) }
        return Workout(name: name, sets: sets)
    }
    var name: String { "\(times) × \(work.words)" }

    static let works: [Step.Goal] = [200, 300, 400, 600, 800, 1000, 1200, 1600, 2000, 3000].map { .distance($0) } + [30, 60, 90, 120, 180, 240, 300, 480, 600, 1200].map { .time($0) }
    static let rests: [Step.Goal] = [30, 45, 60, 75, 90, 120, 150, 180, 240, 300].map { .time($0) } + [100, 200, 400].map { .distance($0) } + [.open]
    static let warms: [Double] = [0, 300, 600, 900, 1200]
}

struct IntervalsBody: View {
    @Binding var recipe: Recipe
    var run: (RunPlan) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(recipe.name).font(.system(size: 26, weight: .heavy)).monospacedDigit().foregroundStyle(Color.running).lineLimit(1).minimumScaleFactor(0.6)
            Button("Start") { run(RunPlan(workout: recipe.workout)) }.buttonStyle(BigButton(filled: true, height: 40)).padding(.bottom, 4)
            Stepped("Repeats", "\(recipe.times)", down: recipe.times > 1, up: recipe.times < 40) { recipe.times += $0 }
            pick("Go", \.work, Recipe.works)
            pick("Recover", \.rest, Recipe.rests)
            warm("Warm up", \.warmUp)
            warm("Cool down", \.coolDown)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pick(_ name: String, _ part: WritableKeyPath<Recipe, Step.Goal>, _ all: [Step.Goal]) -> some View {
        let i = all.firstIndex(of: recipe[keyPath: part]) ?? 0
        return Stepped(name, recipe[keyPath: part].words, down: i > 0, up: i < all.count - 1) { recipe[keyPath: part] = all[i + $0] }
    }

    private func warm(_ name: String, _ part: WritableKeyPath<Recipe, Double>) -> some View {
        let i = Recipe.warms.firstIndex(of: recipe[keyPath: part]) ?? 0, seconds = recipe[keyPath: part]
        return Stepped(name, seconds > 0 ? Show.clock(seconds) : "None", down: i > 0, up: i < Recipe.warms.count - 1) { recipe[keyPath: part] = Recipe.warms[i + $0] }
    }
}

/// A value with a button on each side of it.
struct Stepped: View {
    var name: String, value: String
    var down: Bool, up: Bool
    var step: (Int) -> Void
    init(_ name: String, _ value: String, down: Bool, up: Bool, step: @escaping (Int) -> Void) { self.name = name; self.value = value; self.down = down; self.up = up; self.step = step }

    var body: some View {
        HStack(spacing: 4) {
            button("minus", down) { step(-1) }
            VStack(spacing: -1) {
                Text(value).font(.system(size: 18, weight: .bold)).monospacedDigit().frame(maxWidth: .infinity)
                Text(name).font(.system(size: 13)).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
            button("plus", up) { step(1) }
        }
        .padding(5).background(Color.card, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(value)
        .accessibilityAdjustableAction { if $0 == .increment, up { step(1) } else if $0 == .decrement, down { step(-1) } }
    }

    private func button(_ symbol: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(Color.running).frame(width: 42, height: 42).background(Color.well, in: .rect(cornerRadius: 12)).contentShape(.rect) }
            .buttonStyle(.plain).disabled(!on).opacity(on ? 1 : 0.35)
    }
}
