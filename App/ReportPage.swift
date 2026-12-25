import ChalkCore
import SwiftUI

/// What a month or a year in the gym came to, next to the one before.
struct ReportPage: View {
    @Environment(AppModel.self) private var model
    @State private var unit = Calendar.Component.month
    @State private var at = Date.now

    var body: some View {
        let cal = Calendar.current, r = GymReport(model.sessions, containing: at, unit), first = model.sessions.last?.start ?? .now
        Page(title: "Months and Years") {
            Pills(options: [(Calendar.Component.month, "Month"), (.year, "Year")], selection: $unit, tint: .lifting)
            HStack {
                Button("Before", systemImage: "chevron.left") { go(-1) }.buttonStyle(RoundStyle(size: 40)).disabled(r.map { $0.span.start <= first } ?? true)
                Spacer()
                Text(unit == .month ? at.formatted(.dateTime.month(.wide).year()) : at.formatted(.dateTime.year())).font(.title3.weight(.bold)).contentTransition(.numericText())
                Spacer()
                Button("After", systemImage: "chevron.right") { go(1) }.buttonStyle(RoundStyle(size: 40)).disabled(cal.isDate(at, equalTo: .now, toGranularity: unit))
            }
            if let r, r.now.sessions > 0 {
                VStack(alignment: .leading, spacing: 12) {
                    StatStrip(stats: [Stat(value: "\(r.now.sessions)", name: r.now.sessions == 1 ? "Session" : "Sessions", symbol: "dumbbell.fill", tint: .lifting), Stat(value: r.now.sets.formatted(), name: "Sets", symbol: "checkmark.circle"), Stat(value: Show.span(r.now.time), name: "Time", symbol: "stopwatch"), Stat(value: Show.volume(r.now.volume), name: "Lifted", symbol: "scalemass")])
                    if r.before.sessions > 0 { Text(compared(r)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                .cardBox()
                if unit == .month { days(r, cal) } else { months(r, cal) }
                muscles(r)
                if !r.records.isEmpty { records(r) }
                if !r.top.isEmpty { top(r) }
            } else { Nothing(symbol: "dumbbell", title: "Nothing Lifted", words: "No gym sessions in this \(unit == .month ? "month" : "year").").cardBox(24) }
        }
        .tint(.lifting)
    }

    private func go(_ n: Int) { withAnimation(.snappy) { at = min(.now, Calendar.current.date(byAdding: unit, value: n, to: at) ?? at) } }

    private func compared(_ r: GymReport) -> String {
        let name = unit == .month ? r.span.start.addingTimeInterval(-3600).formatted(.dateTime.month(.wide)) : r.span.start.addingTimeInterval(-3600).formatted(.dateTime.year())
        let d = r.now.sessions - r.before.sessions, v = r.before.volume > 0 ? (r.now.volume / r.before.volume - 1) * 100 : 0
        let running = Calendar.current.isDate(at, equalTo: .now, toGranularity: unit)
        return "\(d == 0 ? "As many sessions as" : "\(abs(d)) \(d > 0 ? "more" : "fewer") session\(abs(d) == 1 ? "" : "s") than") \(name)\(abs(v) >= 1 ? ", and \(Int(abs(v).rounded()))% \(v > 0 ? "more" : "less") weight lifted" : "")\(running ? " so far" : "")."
    }

    private func days(_ r: GymReport, _ cal: Calendar) -> some View {
        let count = cal.range(of: .day, in: .month, for: r.span.start)?.count ?? 30, lead = (cal.component(.weekday, from: r.span.start) - cal.firstWeekday + 7) % 7
        let names = (0..<7).map { cal.veryShortStandaloneWeekdaySymbols[($0 + cal.firstWeekday - 1) % 7] }
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: "Days", detail: "\(r.days.count) of \(count)")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(names.indices, id: \.self) { Text(names[$0]).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                ForEach(0..<(lead + count), id: \.self) { i in
                    if i < lead { Color.clear.frame(height: 34) } else {
                        let day = cal.date(byAdding: .day, value: i - lead, to: r.span.start) ?? r.span.start, on = r.days.contains(cal.startOfDay(for: day)), s = model.sessions.first { cal.isDate($0.start, inSameDayAs: day) }
                        Button { if let s { model.modal = nil; model.card = .session(s.id) } } label: { Text("\(i - lead + 1)").font(.subheadline.weight(on ? .bold : .regular)).monospacedDigit().foregroundStyle(on ? Color.onFill : day > .now ? Color.secondary.opacity(0.5) : .primary).frame(width: 34, height: 34).background(on ? Color.lifting : .clear, in: .circle) }.buttonStyle(Press()).disabled(!on)
                    }
                }
            }
        }
        .cardBox()
    }

    private func months(_ r: GymReport, _ cal: Calendar) -> some View {
        let per = (0..<12).map { m in r.days.count { cal.component(.month, from: $0) == m + 1 } }, most = max(1, per.max() ?? 1), names = cal.veryShortStandaloneMonthSymbols
        return VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: "Days each month")
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<12, id: \.self) { m in
                    VStack(spacing: 4) {
                        Text(per[m] > 0 ? "\(per[m])" : "").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                        RoundedRectangle(cornerRadius: 4).fill(per[m] > 0 ? Color.lifting : .well).frame(height: max(4, 74 * Double(per[m]) / Double(most)))
                        Text(names[m]).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).accessibilityElement().accessibilityLabel("\(cal.standaloneMonthSymbols[m]): \(Show.count(per[m], "day"))")
                }
            }
        }
        .cardBox()
    }

    private func muscles(_ r: GymReport) -> some View {
        // Only the weeks that have been, so a month that's just begun isn't thinned out.
        let weeks = max(1, min(r.span.end, .now).timeIntervalSince(r.span.start) / (7 * 86400)), sets = r.muscles.mapValues { $0 / weeks }, rows = r.muscles.sorted { ($0.value, $1.key.name) > ($1.value, $0.key.name) }.prefix(7)
        return VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: "Muscles", detail: "Sets a week")
            HStack(spacing: 18) {
                BodyBadge(sets: sets, full: 10, height: 160)
                VStack(alignment: .leading, spacing: 5) { ForEach(rows, id: \.key) { m, _ in HStack { Text(m.name); Spacer(); Text(Show.sets(((sets[m] ?? 0) * 2).rounded() / 2)).fontWeight(.semibold).monospacedDigit() }.font(.subheadline) } }
            }
        }
        .cardBox()
    }

    private func records(_ r: GymReport) -> some View {
        VStack(spacing: 0) {
            CardTitle(title: "New bests", detail: "\(r.records.count)").padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 4)
            ForEach(r.records.prefix(12)) { x in
                Button { model.modal = .exercise(x.exercise.id) } label: {
                    HStack(spacing: 12) {
                        MoveIcon(exercise: x.exercise, size: 42, fill: .well)
                        VStack(alignment: .leading, spacing: 1) { Text(x.exercise.name).font(.body.weight(.semibold)).lineLimit(1); Text("\(x.feat.title), \(x.feat.amount)").font(.footnote).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8) }
                        Spacer(minLength: 4); Text(x.date.formatted(.dateTime.month(.abbreviated).day())).font(.footnote).foregroundStyle(.secondary); Chevron()
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8).contentShape(.rect)
                }
                .buttonStyle(Press())
            }
        }
        .padding(.bottom, 6).background(Color.card, in: .rect(cornerRadius: 22))
    }

    private func top(_ r: GymReport) -> some View {
        VStack(spacing: 0) {
            CardTitle(title: "What you did most").padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 4)
            ForEach(r.top.prefix(8)) { x in
                Button { model.modal = .exercise(x.id) } label: {
                    HStack(spacing: 12) {
                        MoveIcon(exercise: x.exercise, size: 42, fill: .well)
                        VStack(alignment: .leading, spacing: 1) { Text(x.exercise.name).font(.body.weight(.semibold)).lineLimit(1); Text(Show.count(x.sets, "set")).font(.footnote).foregroundStyle(.secondary).monospacedDigit() }
                        Spacer(minLength: 4)
                        if let g = x.gain { VStack(alignment: .trailing, spacing: 1) { Text(Show.rounded(x.best ?? 0)).font(.subheadline.weight(.bold)); Text(abs(g) < 0.5 ? "same best" : "\(g > 0 ? "+" : "−")\(Show.rounded(abs(g)))").font(.footnote).foregroundStyle(.secondary) }.monospacedDigit() }
                        Chevron()
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8).contentShape(.rect)
                }
                .buttonStyle(Press())
            }
            Text("The weight on the right is what you could lift once at your best, next to the best before.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.bottom, 6).background(Color.card, in: .rect(cornerRadius: 22))
    }
}
