import Charts
import ChalkCore
import SwiftUI

struct TrainingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                HStack {
                    Text("Training").font(.largeTitle.weight(.heavy)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Goals", systemImage: "target") { model.modal = .goals }.buttonStyle(RoundStyle())
                }
                if model.over.weeks.isEmpty {
                    Nothing(symbol: "chart.line.uptrend.xyaxis", title: "Nothing to Add Up Yet", words: "After your first run or gym session, this shows how your training is building.").cardBox(24)
                } else {
                    LoadWeekCard()
                    FitnessCard()
                }
                PlanCard()
                if model.over.score != nil { PredictionsCard() }
                if !model.you.goals.isEmpty { GoalsCard() }
                if !model.over.weeks.isEmpty { more }
            }
            .padding(.horizontal, 16).padding(.top, 20)
        }
        .modifier(Fading())
    }

    private var more: some View {
        let year = Calendar.current.component(.year, from: .now), races = model.over.records[.k5]?.first
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            well(.records, races.map { Show.clock($0.time) } ?? "Records", races == nil ? "Your fastest times" : "Best 5 km", "trophy.fill")
            well(.balance, easy, "Easy running", "heart.fill")
            well(.routes, "\(model.over.routes.count)", model.over.routes.count == 1 ? "Repeated route" : "Repeated routes", "arrow.triangle.2.circlepath")
            well(.stretches, model.you.stretches.isEmpty ? "Stretches" : "\(model.you.stretches.count)", model.you.stretches.isEmpty ? "Time a hill or a mile" : model.you.stretches.count == 1 ? "Timed stretch" : "Timed stretches", "flag.checkered")
            well(.review(year), String(year), "Year so far", "sparkles")
        }
        .cardBox(12)
    }

    private var easy: String {
        let rates = model.runs.filter { $0.start > .now.addingTimeInterval(-28 * 86400) }.compactMap { model.digests[$0.id]?.rates }
        let z = rates.reduce(into: [Zone: Double]()) { sum, r in for (k, v) in Zone.times(r, highest: model.you.body.highest) { sum[k, default: 0] += v } }, all = z.values.reduce(0, +)
        return all > 0 ? "\(Int((((z[.light] ?? 0) + (z[.easy] ?? 0) + (z[.steady] ?? 0)) / all * 100).rounded()))%" : "Balance"
    }

    private func well(_ page: Modal, _ value: String, _ name: String, _ symbol: String) -> some View {
        Button { model.modal = page } label: { StatWell(stat: Stat(value: value, name: name, symbol: symbol), opens: true) }.buttonStyle(Press())
    }
}

/// This week against what's usual, said plainly.
struct LoadWeekCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let start = AppModel.week(of: .now), week = model.over.weeks.last { $0.start == start } ?? Overview.Week(start: start)
        let day = max(0, min(6, Calendar.current.dateComponents([.day], from: start, to: .now).day ?? 0)), usual = model.over.usual(before: start, day: day, skipping: model.you.weeksOff)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Load this week").font(.headline)
                    Text(words(week, usual)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Amount(text: "\(Int(week.load.rounded()))", style: .largeTitle, counts: true)
            }
            LoadBar(week: week, usual: usual)
            HStack(spacing: 16) {
                key(.running, "Running \(Int(week.runLoad.rounded()))"); key(.lifting, "Lifting \(Int(week.liftLoad.rounded()))")
                Spacer()
                if usual != nil { HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.16)).frame(width: 16, height: 10); Text("Usual") }.lineLimit(1).minimumScaleFactor(0.6) }
            }
            .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
        }
        .cardBox()
        .accessibilityElement(children: .combine)
    }

    private func key(_ c: Color, _ s: String) -> some View { HStack(spacing: 6) { Circle().fill(c).frame(width: 9, height: 9); Text(s) }.lineLimit(1).minimumScaleFactor(0.6) }

    private func words(_ w: Overview.Week, _ usual: (range: ClosedRange<Double>, byNow: Double)?) -> String {
        guard let usual else {
            let have = model.over.weeks.filter { $0.start < w.start && $0.load > 0 }.count, left = max(1, 3 - have)
            return "\(Show.count(left, "more full week")) until it can say what’s usual for you."
        }
        switch Standard.of(w.load, usual.range) {
        case .muchMore: return "Much more than your last four weeks. A good time for easy days."
        case .more: return "More than your last four weeks."
        case .usual: return "In the range of your last four weeks."
        case .less:
            if usual.byNow < 1 { return "Just getting started, as usual by now." }
            return w.load >= usual.byNow * 0.85 ? "On track: you’re usually at \(Int(usual.byNow.rounded())) by now." : "Lighter so far: you’re usually at \(Int(usual.byNow.rounded())) by now."
        }
    }
}

private struct LoadBar: View {
    var week: Overview.Week
    var usual: (range: ClosedRange<Double>, byNow: Double)?

    var body: some View {
        let top = max(week.load * 1.08, (usual?.range.upperBound ?? 0) * 1.15, 60)
        GeometryReader { b in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.well).frame(height: 18)
                if let r = usual?.range { RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.13)).frame(width: b.size.width * (r.upperBound - r.lowerBound) / top, height: 34).offset(x: b.size.width * r.lowerBound / top) }
                Wipe {
                    HStack(spacing: 2) {
                        if week.runLoad > 0 { Rectangle().fill(Color.running).frame(width: b.size.width * week.runLoad / top) }
                        if week.liftLoad > 0 { Rectangle().fill(Color.lifting).frame(width: b.size.width * week.liftLoad / top) }
                    }
                    .frame(height: 18).clipShape(.capsule)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 34).accessibilityHidden(true)
    }
}

struct FitnessCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let s = model.over.standings, now = s.last
        Button { model.modal = .fitness } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Fitness").font(.headline)
                    Spacer()
                    if s.count >= 42, let now { Text(Form.word(now.form, now.fitness)).font(.subheadline).foregroundStyle(.secondary) }
                    Chevron()
                }
                HStack(alignment: .bottom, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Amount(text: "\(Int((now?.fitness ?? 0).rounded()))", style: .largeTitle, counts: true)
                        Text(change(s)).font(.footnote).foregroundStyle(.secondary).fixedSize()
                    }
                    Wipe { FitnessLine(points: Array(s.suffix(120))) }.frame(height: 64)
                }
                if s.count < 42 { Text("Still learning. It takes about six weeks of training before this number means much.").font(.footnote).foregroundStyle(.secondary) }
            }
            .cardBox().contentShape(.rect)
        }
        .buttonStyle(Press()).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    private func change(_ s: [Standing]) -> String {
        guard s.count > 28, let now = s.last else { return "so far" }
        let gap = Int((now.fitness - s[s.count - 29].fitness).rounded())
        return gap == 0 ? "steady for 4 weeks" : "\(gap > 0 ? "up" : "down") \(abs(gap)) in 4 weeks"
    }
}

enum Form {
    /// As a share of fitness, since 10 points mean more to somebody who trains less.
    static func word(_ form: Double, _ fitness: Double) -> String {
        guard fitness > 5 else { return "Just starting" }
        let x = form / fitness
        return x > 0.25 ? "Very rested" : x > 0.05 ? "Fresh" : x > -0.15 ? "Steady" : x > -0.4 ? "Building" : "Tired"
    }
}

private struct FitnessLine: View {
    var points: [Standing]
    var body: some View {
        Canvas { c, size in
            guard points.count > 1, let top = points.map(\.fitness).max(), let low = points.map(\.fitness).min() else { return }
            let floor = max(0, low - (top - low) * 0.4), range = max(1, top - floor)
            func at(_ i: Int) -> CGPoint { CGPoint(x: (size.width - 5) * CGFloat(i) / CGFloat(points.count - 1), y: size.height - 3 - (size.height - 8) * CGFloat((points[i].fitness - floor) / range)) }
            var line = Path(); line.move(to: at(0)); for i in 1..<points.count { line.addLine(to: at(i)) }
            var area = line; area.addLine(to: CGPoint(x: size.width - 5, y: size.height)); area.addLine(to: CGPoint(x: 0, y: size.height)); area.closeSubpath()
            c.fill(area, with: .linearGradient(Gradient(colors: [.accentColor.opacity(0.28), .accentColor.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            c.stroke(line, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            let end = at(points.count - 1)
            c.fill(Path(ellipseIn: CGRect(x: end.x - 4.5, y: end.y - 4.5, width: 9, height: 9)), with: .color(.accentColor))
        }
        .accessibilityHidden(true)
    }
}

/// Fitness, fatigue and form, day by day.
struct FitnessPage: View {
    @Environment(AppModel.self) private var model
    @State private var days = 90
    @State private var picked: Date?

    var body: some View {
        let all = model.over.standings, shown = Array(all.suffix(days == 0 ? all.count : days)), at = picked.flatMap { p in shown.min { abs(model.over.date(of: $0.day).timeIntervalSince(p)) < abs(model.over.date(of: $1.day).timeIntervalSince(p)) } } ?? shown.last
        Page(title: "Fitness") {
            Pills(options: [(30, "1M"), (90, "3M"), (180, "6M"), (365, "1Y"), (0, "All")], selection: $days)
            if let at {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(Show.day(model.over.date(of: at.day))).font(.headline)
                        Spacer()
                        Text(Form.word(at.form, at.fitness)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    StatStrip(stats: [Stat(value: "\(Int(at.fitness.rounded()))", name: "Fitness", symbol: "chart.line.uptrend.xyaxis", tint: .accentColor), Stat(value: "\(Int(at.fatigue.rounded()))", name: "Fatigue", symbol: "battery.25percent"), Stat(value: signed(at.form), name: "Form", symbol: "figure.run"), Stat(value: "\(Int(at.load.rounded()))", name: "Load", symbol: "bolt.fill")])
                    chart(shown, at)
                    HStack(spacing: 16) { key(.accentColor, "Fitness", dashed: false); key(.secondary, "Fatigue", dashed: true); Spacer() }.font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                }
                .cardBox()
                sessions(on: model.over.date(of: at.day))
            }
            if all.count < 42 { Label("Still learning. Your first six weeks are always a climb, because it starts from zero.", systemImage: "hourglass").font(.subheadline).foregroundStyle(.secondary).cardBox() }
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "What these mean")
                line("Fitness", "The average load of your last six weeks, with recent days counting most. It rises slowly and falls slowly.")
                line("Fatigue", "The same, over one week. It jumps after hard days and drops after a few easy ones.")
                line("Form", "Fitness less fatigue. Above zero you’re fresh. Below it you’re building.")
                Text("This adds up training. It can’t see sleep, stress or illness, and higher isn’t always better.").font(.subheadline).foregroundStyle(.secondary)
            }
            .cardBox()
            if let lift = model.over.liftFitness.last, let now = all.last, now.fitness > 1 {
                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(title: "Where it comes from")
                    GeometryReader { b in HStack(spacing: 2) { Rectangle().fill(Color.running); if lift > 0.5 { Rectangle().fill(Color.lifting).frame(width: b.size.width * lift / now.fitness) } }.clipShape(.capsule) }.frame(height: 14)
                    HStack { Text("Running \(Int((now.fitness - lift).rounded()))").foregroundStyle(Color.running); Spacer(); Text("Lifting \(Int(lift.rounded()))").foregroundStyle(Color.lifting) }.font(.subheadline.weight(.semibold))
                }
                .cardBox()
            }
        }
    }

    private func chart(_ shown: [Standing], _ at: Standing) -> some View {
        Chart {
            ForEach(shown, id: \.day) { s in
                let d = model.over.date(of: s.day)
                AreaMark(x: .value("Day", d), y: .value("Fitness", s.fitness)).foregroundStyle(LinearGradient(colors: [.accentColor.opacity(0.25), .accentColor.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Day", d), y: .value("Fitness", s.fitness), series: .value("", "fitness")).foregroundStyle(Color.accentColor).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                LineMark(x: .value("Day", d), y: .value("Fatigue", s.fatigue), series: .value("", "fatigue")).foregroundStyle(Color.secondary.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            if picked != nil {
                RuleMark(x: .value("Day", model.over.date(of: at.day))).foregroundStyle(Color.primary.opacity(0.4)).lineStyle(StrokeStyle(lineWidth: 1.5))
                PointMark(x: .value("Day", model.over.date(of: at.day)), y: .value("Fitness", at.fitness)).foregroundStyle(Color.accentColor).symbolSize(70)
            }
        }
        .chartXSelection(value: $picked).chartLegend(.hidden).chartXScale(range: .plotDimension(endPadding: 6))
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.06)); AxisValueLabel(format: days == 30 ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated)) } }
        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.06)); AxisValueLabel() } }
        .frame(height: 220).sensoryFeedback(.selection, trigger: at.day)
    }

    @ViewBuilder private func sessions(on day: Date) -> some View {
        let found = model.entries.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
        if picked != nil || !found.isEmpty {
            VStack(spacing: 0) {
                if found.isEmpty { Text("No sessions that day").font(.subheadline).foregroundStyle(.secondary).padding(16) }
                ForEach(found) { EntryRow(entry: $0) }
            }
            .frame(maxWidth: .infinity).background(Color.card, in: .rect(cornerRadius: 22))
        }
    }

    private func key(_ c: Color, _ s: String, dashed: Bool) -> some View {
        HStack(spacing: 6) { Line().stroke(c, style: StrokeStyle(lineWidth: 2.5, dash: dashed ? [4, 3] : [])).frame(width: 18, height: 3); Text(s) }
    }
    private struct Line: Shape { func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: 0, y: r.midY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } } }
    private func line(_ a: String, _ b: String) -> some View { VStack(alignment: .leading, spacing: 2) { Text(a).font(.subheadline.weight(.bold)); Text(b).font(.subheadline).foregroundStyle(.secondary) } }
    private func signed(_ x: Double) -> String { let n = Int(x.rounded()); return n > 0 ? "+\(n)" : n < 0 ? "−\(-n)" : "0" }
}

// MARK: Races and records

struct PredictionsCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.modal = .predictions } label: {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "If you raced today", opens: true)
                HStack(spacing: 0) {
                    ForEach([Mark.k5, .k10, .half, .marathon], id: \.self) { m in
                        VStack(spacing: 3) {
                            Text(model.over.guess(m.rawValue).map { Show.clock($0.guess.likely) } ?? "–").font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                            Text(m == .half ? "Half" : m.name).font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .cardBox().contentShape(.rect)
        }
        .buttonStyle(Press()).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}

struct PredictionsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Page(title: "Race Times", detail: "On a flat course, on a good day") {
            if model.over.score == nil { Nothing(symbol: "flag.checkered", title: "Nothing to Go By Yet", words: "Run 1.5 km or more as fast as you can, or bring in an old race.").cardBox(24) }
            ForEach([Mark.mile, .k5, .k10, .half, .marathon], id: \.self) { m in
                if let g = model.over.guess(m.rawValue) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(m.name).font(.headline)
                            Spacer()
                            Amount(text: Show.clock(g.guess.likely), style: .title2)
                        }
                        HStack {
                            Text("\(Show.clock(g.guess.quick)) to \(Show.clock(g.guess.slow))")
                            Spacer()
                            Text(Show.pace(g.guess.likely / m.rawValue))
                        }
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        if let best = model.over.records[m]?.first { HStack { Text("Your fastest so far"); Spacer(); Text(Show.clock(best.time)).monospacedDigit() }.font(.subheadline).foregroundStyle(.secondary) }
                    }
                    .cardBox()
                }
            }
            if let g = model.over.guess(10000), let run = model.run(g.run) {
                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(title: "Where this comes from")
                    Text("Your \(Show.clock(g.guess.from.time)) over \(Show.distance(g.guess.from.distance, places: 1)) counts most.").font(.subheadline).foregroundStyle(.secondary)
                    if let d = model.digests[run.id] { EntryRow(entry: .run(run, d)).background(Color.well, in: .rect(cornerRadius: 16)) }
                    Button("That Run Is Wrong, Leave It Out") { var r = run; r.countsForRecords = false; model.change(r); model.say("Left out. Your times were worked out again.") }.buttonStyle(WideStyle())
                    Text("Worked out with Daniels and Gilbert’s formulas from your best efforts of the last four months. The marathon is the least sure, since it depends on long runs a short effort can’t show.").font(.footnote).foregroundStyle(.secondary)
                }
                .cardBox()
            }
            if let score = model.over.score {
                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(title: "Paces to train at")
                    ForEach(Effortful.allCases, id: \.self) { e in
                        let p = e.pace(score)
                        HStack { VStack(alignment: .leading, spacing: 1) { Text(e.name).font(.subheadline.weight(.semibold)); Text(e.words).font(.footnote).foregroundStyle(.secondary) }; Spacer(); Text("\(Show.paceOnly(p.lowerBound))–\(Show.pace(p.upperBound))").font(.subheadline.weight(.semibold)).monospacedDigit() }
                    }
                }
                .cardBox()
            }
        }
    }
}

extension Effortful {
    var name: String { switch self { case .easy: "Easy"; case .marathon: "Marathon"; case .threshold: "Threshold"; case .interval: "Intervals"; case .fast: "Fast" } }
    var words: String {
        switch self {
        case .easy: "You can talk in full sentences"
        case .marathon: "Steady, for long runs"
        case .threshold: "What you could hold for an hour"
        case .interval: "Three to five minutes at a time"
        case .fast: "A minute or so, with full rests"
        }
    }
}

struct RecordsPage: View {
    @Environment(AppModel.self) private var model
    @State private var year = 0

    var body: some View {
        let years = Set(model.runs.map { Calendar.current.component(.year, from: $0.start) }).sorted(by: >).prefix(3)
        Page(title: "Records") {
            Pills(options: [(0, "Ever")] + years.map { ($0, String($0)) }, selection: $year)
            let marks = Mark.allCases.filter { !(model.over.records[$0] ?? []).isEmpty }
            if marks.isEmpty { Nothing(symbol: "trophy", title: "No Records Yet", words: "Your fastest 400 m and longer show up here after your first run.").cardBox(24) }
            ForEach(marks, id: \.self) { m in
                let found = (model.over.records[m] ?? []).filter { year == 0 || Calendar.current.component(.year, from: $0.date) == year }
                if let best = found.first {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(m.name).font(.headline)
                            Spacer()
                            Amount(text: Show.clock(best.time), style: .title2)
                        }
                        if found.count > 2 { RecordDots(records: found).frame(height: 44) }
                        ForEach(Array(found.prefix(3).enumerated()), id: \.element.id) { i, r in
                            Button { model.modal = nil; model.card = .run(r.run) } label: {
                                HStack {
                                    Text("\(i + 1)").foregroundStyle(.secondary).frame(width: 18, alignment: .leading)
                                    Text(Show.clock(r.time)).fontWeight(.semibold)
                                    Text(Show.pace(r.time / m.rawValue)).foregroundStyle(.secondary)
                                    Spacer()
                                    Text(r.date.formatted(.dateTime.month(.abbreviated).day().year())).foregroundStyle(.secondary)
                                    Chevron()
                                }
                                .font(.subheadline).monospacedDigit().frame(minHeight: 30).contentShape(.rect)
                            }
                            .buttonStyle(Press())
                        }
                    }
                    .cardBox()
                }
            }
            let far = model.runs.max { (model.digests[$0.id]?.distance ?? 0) < (model.digests[$1.id]?.distance ?? 0) }, high = model.runs.max { (model.digests[$0.id]?.up ?? 0) < (model.digests[$1.id]?.up ?? 0) }
            if let far, let d = model.digests[far.id], year == 0 {
                VStack(spacing: 0) {
                    CardTitle(title: "Longest and highest").padding([.horizontal, .top], 16)
                    EntryRow(entry: .run(far, d), showsDate: true)
                    if let high, high.id != far.id, let h = model.digests[high.id] { Divider().padding(.leading, 80); EntryRow(entry: .run(high, h), showsDate: true) }
                }
                .background(Color.card, in: .rect(cornerRadius: 22))
            }
            Text("The clock keeps going at red lights, as it would in a race. Only a short pause you pressed yourself is left out, up to 2% of the time. Treadmill runs and any run marked as left out don’t count here.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 12)
        }
    }
}

/// Every time over one distance, left to right by date, faster ones higher.
private struct RecordDots: View {
    var records: [Overview.Record]
    var body: some View {
        Canvas { c, size in
            guard let first = records.map(\.date).min(), let last = records.map(\.date).max(), let quick = records.map(\.time).min() else { return }
            let slow = min(records.map(\.time).max() ?? quick, quick * 1.6), days = max(1, last.timeIntervalSince(first))
            for r in records.reversed() {
                let x = 5 + (size.width - 10) * r.date.timeIntervalSince(first) / days, y = 5 + (size.height - 10) * min(1, (r.time - quick) / max(1, slow - quick)), best = r.time == quick, s: CGFloat = best ? 9 : 5
                c.fill(Path(ellipseIn: CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s)), with: .color(best ? .running : .running.opacity(0.35)))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Routes

struct RoutesPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Page(title: "Your Routes", detail: "The ones you’ve run more than once") {
            if model.over.routes.isEmpty { Nothing(symbol: "arrow.triangle.2.circlepath", title: "No Repeats Yet", words: "Run the same way twice and it’s compared here by itself.").cardBox(24) }
            ForEach(model.over.routes) { r in
                let best = r.runs.compactMap { model.digests[$0]?.pace() }.min() ?? 0
                Button { model.modal = .route(r.id) } label: {
                    HStack(spacing: 14) {
                        RouteMark(path: r.path)
                        VStack(alignment: .leading, spacing: 3) { Text(Show.distance(r.distance, places: 1)).font(.headline); Text(Show.count(r.runs.count, "run")).font(.subheadline).foregroundStyle(.secondary) }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) { Text(Show.pace(best)).font(.headline).monospacedDigit(); Text("Best").font(.subheadline).foregroundStyle(.secondary) }
                        Chevron()
                    }
                    .cardBox(12).contentShape(.rect)
                }
                .buttonStyle(Press())
            }
        }
    }
}

struct RoutePage: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    @State private var picked: Date?

    var body: some View {
        if let route = model.over.routes.first(where: { $0.id == id }) {
            let runs = route.runs.compactMap { id in model.run(id).flatMap { r in model.digests[id].map { (r, $0) } } }.sorted { $0.0.start < $1.0.start }
            let paces = runs.map { $0.1.pace() }, best = paces.min() ?? 0, usual = Array(paces.suffix(10).sorted())[min(10, paces.count) / 2]
            Page(title: "Same Route", detail: "\(Show.distance(route.distance, places: 1)), \(Show.count(runs.count, "time"))") {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        RouteShape(path: route.path).stroke(Color.running, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)).frame(width: 96, height: 96)
                        StatStrip(stats: [Stat(value: Show.pace(best), name: "Best", symbol: "trophy.fill", tint: .running), Stat(value: Show.pace(usual), name: "Usual", symbol: "equal.circle")])
                    }
                    Chart {
                        ForEach(Array(runs.enumerated()), id: \.offset) { i, r in
                            LineMark(x: .value("Date", r.0.start), y: .value("Pace", -paces[i])).foregroundStyle(Color.running.opacity(0.3)).lineStyle(StrokeStyle(lineWidth: 2)).interpolationMethod(.monotone)
                            PointMark(x: .value("Date", r.0.start), y: .value("Pace", -paces[i])).foregroundStyle(Color.running).symbolSize(paces[i] == best ? 110 : 44)
                        }
                    }
                    .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) { v in AxisGridLine().foregroundStyle(Color.primary.opacity(0.06)); AxisValueLabel { if let x = v.as(Double.self) { Text(Show.paceOnly(-x)) } } } }
                    .chartYScale(domain: .automatic(includesZero: false)).chartXScale(range: .plotDimension(startPadding: 6, endPadding: 12))
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.06)); AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
                    .frame(height: 180)
                    if let r = trend(runs.map { ($0.0.start, $0.1) }) { Text(r).font(.subheadline).foregroundStyle(.secondary) }
                }
                .cardBox()
                VStack(spacing: 0) { ForEach(Array(runs.reversed().enumerated()), id: \.element.0.id) { i, r in if i > 0 { Divider().padding(.leading, 80) }; EntryRow(entry: .run(r.0, r.1)) } }.background(Color.card, in: .rect(cornerRadius: 22))
            }
        } else { Page(title: "Same Route") { Nothing(symbol: "arrow.triangle.2.circlepath", title: "Not a Repeat Any More", words: "The runs on it have changed.").cardBox() } }
    }

    /// Pace for each heartbeat, which gets better as you get fitter even when you aren't trying.
    private func trend(_ runs: [(Date, Digest)]) -> String? {
        let with = runs.compactMap { r in r.1.averageRate.map { (r.1.flat / max(1, r.1.moving)) / $0 } }
        guard with.count >= 6 else { return nil }
        let third = with.count / 3, a = with.prefix(third).reduce(0, +) / Double(third), b = with.suffix(third).reduce(0, +) / Double(third), gain = Int(((b / a - 1) * 100).rounded())
        return abs(gain) < 2 ? "You cover about the same ground for each heartbeat as when you started." : "You cover \(abs(gain))% \(gain > 0 ? "more" : "less") ground for each heartbeat than in your first runs here."
    }
}

// MARK: Balance

struct BalancePage: View {
    @Environment(AppModel.self) private var model
    @State private var days = 28

    var body: some View {
        let runs = model.runs.filter { $0.start > .now.addingTimeInterval(-Double(days) * 86400) }, rates = runs.compactMap { model.digests[$0.id]?.rates }.reduce(into: [Int: Double]()) { s, r in s.merge(r, uniquingKeysWith: +) }
        let z = Zone.times(rates, highest: model.you.body.highest), all = z.values.reduce(0, +), easy = ((z[.light] ?? 0) + (z[.easy] ?? 0) + (z[.steady] ?? 0)) / max(1, all)
        Page(title: "Easy and Hard") {
            Pills(options: [(7, "7 Days"), (28, "4 Weeks"), (91, "3 Months"), (182, "6 Months")], selection: $days)
            if all < 60 { Nothing(symbol: "heart", title: "No Heart Rate Here", words: "Wear your watch or a strap on a run and its zones add up here.").cardBox(24) } else {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) { Amount(text: "\(Int((easy * 100).rounded()))%", style: .largeTitle); Text("easy enough to talk").font(.headline).foregroundStyle(.secondary) }
                    GeometryReader { b in HStack(spacing: 2) { ForEach(Zone.allCases, id: \.self) { x in if let t = z[x], t > 0 { Rectangle().fill(x.color).frame(width: max(2, (b.size.width - 8) * t / all)) } } }.clipShape(.capsule) }.frame(height: 20)
                    Text(advice(easy)).font(.subheadline).foregroundStyle(.secondary)
                }
                .cardBox()
                ZonesCard(times: Zone.times(rates, highest: model.you.body.highest), title: "Time in each zone")
                Text("Gym sessions aren’t counted, since lifting moves your heart rate in a different way.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 12).multilineTextAlignment(.center)
            }
        }
    }

    private func advice(_ e: Double) -> String { e >= 0.75 ? "Most good endurance training looks like this: mostly easy, and a little that’s really hard." : e >= 0.6 ? "A fair amount of hard running. Slowing down your easy days would leave more for the hard ones." : "Much of this was hard. Easy runs may be going faster than they need to." }
}
