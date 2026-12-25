import ChalkCore
import SwiftUI

/// Something in the log: a run or a gym session.
enum Entry: Identifiable {
    case run(Run, Digest), gym(GymSession)
    var id: UUID { switch self { case .run(let r, _): r.id; case .gym(let g): g.id } }
    var start: Date { switch self { case .run(let r, _): r.start; case .gym(let g): g.start } }
    var card: Card { switch self { case .run(let r, _): .run(r.id); case .gym(let g): .session(g.id) } }
    var words: String { switch self { case .run(let r, _): "\(r.name) \(r.note)"; case .gym(let g): "\(g.name) \(g.blocks.map(\.exercise.name).joined(separator: " "))" } }
}

extension AppModel {
    var entries: [Entry] {
        (runs.compactMap { r in digests[r.id].map { .run(r, $0) } } + sessions.map(Entry.gym)).sorted { $0.start > $1.start }
    }
}

struct LogView: View {
    @Environment(AppModel.self) private var model
    @State private var kind = Kind.all
    @State private var search = ""
    @State private var searching = false
    @FocusState private var typing: Bool
    /// Weeks on show. More come as you scroll.
    @State private var shown = 8

    enum Kind: String, CaseIterable { case all = "All", runs = "Runs", gym = "Gym" }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14, pinnedViews: []) {
                header
                if model.ready {
                    if model.runs.isEmpty && model.sessions.isEmpty { Welcome() } else {
                        if model.isSample { sampleNote }
                        if !searching { WeekCard(); TodayCard() }
                        list
                    }
                } else { ProgressView().padding(.top, 60) }
            }
            .padding(.horizontal, 16).padding(.top, 20)
        }
        .modifier(Fading())
        .scrollDismissesKeyboard(.immediately)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Log").font(.largeTitle.weight(.heavy)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Search", systemImage: searching ? "xmark" : "magnifyingglass") { withAnimation(.snappy) { searching.toggle(); search = ""; kind = .all }; typing = searching }.buttonStyle(RoundStyle()).contentTransition(.symbolEffect(.replace))
            Button("Calendar", systemImage: "calendar") { model.modal = .calendar }.buttonStyle(RoundStyle())
            Button("Settings", systemImage: "gearshape.fill") { model.modal = .settings }.buttonStyle(RoundStyle())
        }
    }

    private var sampleNote: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles.rectangle.stack").font(.title3).foregroundStyle(.secondary)
            Text("These runs and lifts are made up, so you can look around.").font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button("Leave") { Task { await model.showSample(false) } }.font(.subheadline.weight(.bold))
        }
        .cardBox(14)
    }

    @ViewBuilder private var list: some View {
        if searching {
            TextField("Name, exercise or note", text: $search).focused($typing).submitLabel(.search).autocorrectionDisabled()
                .padding(.horizontal, 14).frame(height: 46).background(Color.card, in: .rect(cornerRadius: 14))
            Pills(options: Kind.allCases.map { ($0, $0.rawValue) }, selection: $kind)
        }
        let weeks = grouped
        if weeks.isEmpty { Nothing(symbol: "magnifyingglass", title: "Nothing Found", words: "Try a shorter word.").cardBox() }
        ForEach(weeks.prefix(shown), id: \.start) { week in
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title(week.start)).font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(totals(week.entries)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                .padding(.horizontal, 4).padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(Array(week.entries.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { Divider().padding(.leading, 80) }
                        EntryRow(entry: e)
                    }
                }
                .background(Color.card, in: .rect(cornerRadius: 22))
            }
        }
        if weeks.count > shown { ProgressView().padding().onAppear { shown += 12 } }
    }

    private var grouped: [(start: Date, entries: [Entry])] {
        let all = model.entries.filter { e in
            let fits = switch (kind, e) { case (.all, _), (.runs, .run), (.gym, .gym): true; default: false }
            return fits && (search.isEmpty || search.split(separator: " ").allSatisfy { e.words.localizedCaseInsensitiveContains($0) })
        }
        return Dictionary(grouping: all) { AppModel.week(of: $0.start) }.map { ($0.key, $0.value) }.sorted { $0.start > $1.start }
    }

    private func title(_ week: Date) -> String {
        let now = AppModel.week(of: .now), c = Calendar.current
        if week == now { return "This week" }
        if let last = c.date(byAdding: .weekOfYear, value: -1, to: now), week == last { return "Last week" }
        let end = c.date(byAdding: .day, value: 6, to: week) ?? week
        return (week..<end).formatted(.interval.month(.abbreviated).day())
    }

    private func totals(_ entries: [Entry]) -> String {
        var far = 0.0, lifts = 0
        for e in entries { switch e { case .run(_, let d): far += d.distance; case .gym: lifts += 1 } }
        return [far > 0 ? Show.far(far) : nil, lifts > 0 ? Show.count(lifts, "lift") : nil].compactMap { $0 }.joined(separator: " · ")
    }
}

struct EntryRow: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    var showsDate = false

    var body: some View {
        Button { model.modal = nil; model.card = entry.card } label: {
            HStack(spacing: 14) {
                switch entry {
                case .run(let run, let d):
                    if d.path.count > 1 { RouteMark(path: d.path) } else { mark("figure.run", .running) }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(run.name).font(.headline).lineLimit(1)
                            if run.isRace { Image(systemName: "flag.checkered").font(.caption.weight(.bold)).foregroundStyle(.secondary).accessibilityLabel("Race") }
                        }
                        Text(when(run.start, run.timeZone)).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 3) {
                        Amount(text: Show.distance(d.distance), style: .headline)
                        Text(Show.pace(d.pace(race: run.isRace))).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                case .gym(let g):
                    mark("dumbbell.fill", .lifting)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(g.name).font(.headline).lineLimit(1)
                        Text(when(g.start, .current)).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 3) {
                        // One from another app has no sets to tell of.
                        Amount(text: g.sets > 0 ? Show.count(g.sets, "set") : Show.span(g.length), style: .headline)
                        let under = g.volume > 0 ? Show.volume(g.volume) : g.sets > 0 ? Show.span(g.length) : g.effort.map { "Felt \(Int($0)) of 10" }
                        if let under { Text(under).font(.footnote).foregroundStyle(.secondary).monospacedDigit() }
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10).contentShape(.rect)
        }
        .buttonStyle(Press())
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive) { switch entry { case .run(let r, _): model.delete(run: r.id); case .gym(let g): model.delete(session: g.id) } }
        }
    }

    private func when(_ date: Date, _ zone: TimeZone) -> String { "\(Show.day(date, zone)), \(Show.time(date, zone))" }
    private func mark(_ symbol: String, _ tint: Color) -> some View {
        Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(tint).frame(width: 54, height: 54).background(tint.opacity(0.1), in: .rect(cornerRadius: 14)).accessibilityHidden(true)
    }
}

/// The seven days of this week, running and lifting together.
struct WeekCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let start = AppModel.week(of: .now), week = model.over.weeks.last { $0.start == start } ?? Overview.Week(start: start), last = model.over.weeks.last { $0.start < start }
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    let day = Calendar.current.date(byAdding: .day, value: i, to: start) ?? start
                    DayDot(day: day, ran: model.runs.contains { Calendar.current.isDate($0.start, inSameDayAs: day) }, lifted: model.sessions.contains { Calendar.current.isDate($0.start, inSameDayAs: day) }, planned: model.planned(on: day))
                        .frame(maxWidth: .infinity)
                }
            }
            StatStrip(stats: [
                Stat(value: Show.far(week.distance), name: "Running", symbol: "figure.run", tint: .running),
                Stat(value: week.sets == 0 && week.lifts > 0 ? Show.count(week.lifts, "time") : Show.count(week.sets, "set"), name: "Lifting", symbol: "dumbbell.fill", tint: .lifting),
                Stat(value: Show.span(week.time), name: "Time", symbol: "clock"),
                Stat(value: "\(Int(week.load.rounded()))", name: "Load", symbol: "bolt.fill"),
            ], counts: true)
            if let last, last.load > 0 { Text(compare(week, last)).font(.subheadline).foregroundStyle(.secondary) }
        }
        .cardBox()
    }

    /// Against the same days of last week, so a Monday isn't called a bad week.
    private func compare(_ this: Overview.Week, _ last: Overview.Week) -> String {
        let day = max(0, min(6, Calendar.current.dateComponents([.day], from: this.start, to: .now).day ?? 0))
        let then = last.days.prefix(day + 1).reduce(0, +), gap = this.load - then
        if this.load < 1, then >= 1 { return "Nothing yet this week. You’d started by now last week." }
        if then < 1 { return this.load < 1 ? "Nothing yet, the same as this time last week." : "Ahead of this time last week." }
        let share = Int((abs(gap) / then * 100).rounded())
        return share < 8 ? "About the same as this time last week." : gap > 0 ? "\(share)% more than this time last week." : "\(share)% less than this time last week."
    }
}

private struct DayDot: View {
    var day: Date
    var ran, lifted: Bool
    var planned: [Planned]

    var body: some View {
        let today = Calendar.current.isDateInToday(day), later = day > .now
        VStack(spacing: 7) {
            Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption.weight(.semibold)).foregroundStyle(today ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            ZStack {
                Circle().fill(Color.well)
                if ran || lifted {
                    // Both on one day share the circle.
                    if ran { Circle().fill(Color.running).mask { Half(left: true, whole: !lifted) } }
                    if lifted { Circle().fill(Color.lifting).mask { Half(left: false, whole: !ran) } }
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.onFill)
                } else if later || today, let first = planned.first {
                    Circle().strokeBorder(first.isRun ? Color.running : .lifting, style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                    Text(day.formatted(.dateTime.day())).font(.footnote.weight(.semibold)).monospacedDigit()
                } else { Text(day.formatted(.dateTime.day())).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(later ? .tertiary : .secondary) }
                if today { Circle().strokeBorder(Color.primary.opacity(0.55), lineWidth: 2).padding(-4) }
            }
            .frame(width: 34, height: 34)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).day())): \(ran && lifted ? "run and lift" : ran ? "run" : lifted ? "lift" : planned.isEmpty ? "nothing" : "planned \(planned.map(\.title).joined(separator: " and "))")")
    }

    private struct Half: View {
        var left, whole: Bool
        var body: some View { GeometryReader { b in Rectangle().frame(width: whole ? b.size.width : b.size.width / 2 - 0.75).frame(maxWidth: .infinity, alignment: left ? .leading : .trailing) } }
    }
}

/// What the plan has for today.
struct TodayCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let day = Calendar.current.startOfDay(for: .now), plans = model.planned(on: .now).filter { p in
            !(p.isRun ? model.runs.contains { $0.start >= day } : model.sessions.contains { $0.start >= day })
        }
        ForEach(plans) { PlannedRow(plan: $0, isToday: true).cardBox(12) }
    }
}

extension Planned {
    var title: String {
        switch kind {
        case .easy: "Easy run"
        case .long: "Long run"
        case .tempo: "Tempo run"
        case .intervals: "Intervals"
        case .race: "Race"
        case .legs: "Legs"
        case .upper: "Upper body"
        case .fullBody: "Full body"
        case .rest: "Rest"
        }
    }
    var symbol: String { kind == .race ? "flag.checkered" : isRun ? "figure.run" : isLift ? "dumbbell.fill" : "moon.zzz.fill" }
    @MainActor func detail(_ model: AppModel) -> String {
        if isLift { return model.routine(for: kind).map { Show.count($0.items.count, "exercise") } ?? "Gym" }
        return [Show.far(distance), workout.map(\.name).flatMap { $0 == "Tempo" ? nil : $0 }].compactMap { $0 }.joined(separator: " · ")
    }
}

struct PlannedRow: View {
    @Environment(AppModel.self) private var model
    var plan: Planned
    var isToday = false

    var body: some View {
        let tint: Color = plan.isRun ? .running : .lifting
        HStack(spacing: 14) {
            Image(systemName: plan.symbol).font(.title3.weight(.semibold)).foregroundStyle(tint).frame(width: 48, height: 48).background(tint.opacity(0.1), in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                Text(isToday ? "Today: \(plan.title)" : plan.title).font(.headline)
                Text(plan.detail(model)).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if isToday { Button("Start") { model.start(plan) }.font(.subheadline.weight(.bold)).foregroundStyle(Color.onFill).padding(.horizontal, 18).frame(height: 38).background(tint, in: .capsule).buttonStyle(Press()) }
            else if plan.workout != nil { Chevron() }
        }
        .contentShape(.rect)
        .onTapGesture { if let w = plan.workout { model.modal = .workout(w) } }
    }
}

extension AppModel {
    func start(_ plan: Planned) {
        modal = nil
        if plan.isRun { recorder.workout = plan.workout; recorder.indoor = false; card = .start } else { lift(routine(for: plan.kind)) }
    }
}

/// The first thing somebody sees: three ways to fill the log.
private struct Welcome: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your running and lifting, in one place").font(.title2.weight(.heavy))
                Text("Bring in what you’ve already done, or press + and start now. Everything stays on this phone.").foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                Button { model.modal = .health } label: { Label("Bring In From Apple Health", systemImage: "heart.fill") }.buttonStyle(WideStyle(filled: true))
                Button { model.modal = .bring } label: { Label("Bring In a Strava Export or a File", systemImage: "tray.and.arrow.down.fill") }.buttonStyle(WideStyle())
                Button { Task { await model.showSample(true) } } label: { Label("Look Around With Made-Up Runs", systemImage: "sparkles.rectangle.stack") }.buttonStyle(WideStyle())
            }
        }
        .cardBox(20)
    }
}
