import Charts
import ChalkCore
import SwiftUI

extension Measure.Kind {
    var name: String { switch self { case .weight: "Weight"; case .fat: "Body fat"; default: rawValue.capitalized } }
    var unit: String { self == .weight ? Show.weightName : self == .fat ? "%" : Show.metric ? "cm" : "in" }
    func shown(_ v: Double) -> Double { self == .weight ? (Show.kilos ? v : v * Show.pounds) : isLength && !Show.metric ? v / 2.54 : v }
    func kept(_ v: Double) -> Double { self == .weight ? Show.kilograms(v) : isLength && !Show.metric ? v * 2.54 : v }
    func words(_ v: Double) -> String { "\(shown(v).formatted(.number.precision(.fractionLength(0...1)))) \(unit)" }
}

/// Your weight and measurements over time.
struct BodyPage: View {
    @Environment(AppModel.self) private var model
    @State private var kind = Measure.Kind.weight
    @State private var adds = false
    @State private var picked: Date?
    @State private var asking = false

    var body: some View {
        let all = model.you.measures.filter { $0.kind == kind }.sorted { $0.date < $1.date }
        Page(title: "Your Body") {
            Button("Add", systemImage: "plus") { adds = true }.buttonStyle(RoundStyle())
        } inside: {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Measure.Kind.allCases, id: \.self) { k in
                        let on = kind == k
                        Button(k.name) { withAnimation(.snappy) { kind = k; picked = nil } }.font(.subheadline.weight(.semibold)).foregroundStyle(on ? Color.onFill : .lifting).padding(.horizontal, 14).frame(height: 36).background(on ? Color.lifting : .lifting.opacity(0.13), in: .capsule).buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -16)
            if all.isEmpty {
                VStack(spacing: 16) {
                    Nothing(symbol: kind == .weight ? "scalemass" : "ruler", title: "Nothing Yet", words: kind == .weight ? "Add it now and then, at the same time of day, and the line shows where it’s really going." : "Measure in the same place each time, once a month or so.")
                    Button("Add \(kind.name)") { adds = true }.buttonStyle(WideStyle(tint: .lifting, filled: true))
                }
                .cardBox(20)
            } else { card(all) }
            if kind == .weight, Health.shared.isOn, !model.isSample {
                Button { Task { await bring() } } label: { Label(asking ? "Looking…" : "Bring In From Apple Health", systemImage: "heart.text.square") }.buttonStyle(WideStyle(tint: .lifting)).disabled(asking)
            }
            if !all.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(all.reversed().prefix(60).enumerated()), id: \.element.id) { i, m in
                        if i > 0 { Divider().padding(.leading, 16) }
                        HStack { Text(Show.day(m.date)); Spacer(); Text(kind.words(m.value)).fontWeight(.semibold); Button("Delete", systemImage: "minus.circle.fill") { withAnimation(.snappy) { model.you.measures.removeAll { $0.id == m.id } } }.labelStyle(.iconOnly).font(.title3).foregroundStyle(.tertiary).frame(width: 40, height: 44).contentShape(.rect) }
                            .font(.subheadline).monospacedDigit().padding(.leading, 16).padding(.trailing, 6)
                    }
                }
                .background(Color.card, in: .rect(cornerRadius: 22))
            }
        }
        .tint(.lifting)
        .sheet(isPresented: $adds) { AddMeasure(kind: kind, last: all.last?.value) { m in model.you.measures.append(m); if m.kind == .weight, Calendar.current.isDateInToday(m.date) { model.you.body.kilograms = m.value }; kind = m.kind }.own() }
    }

    private func card(_ all: [Measure]) -> some View {
        let line = kind == .weight ? Measure.smooth(all) : all.map { ($0.date, $0.value) }
        let at = picked.flatMap { p in line.min { abs($0.date.timeIntervalSince(p)) < abs($1.date.timeIntervalSince(p)) } } ?? line.last!
        let month = line.last { $0.date < (line.last?.date ?? .now).addingTimeInterval(-28 * 86400) } ?? line.first!, change = (line.last?.value ?? 0) - month.value
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) { Amount(text: kind.words((at.value * 10).rounded() / 10), style: .title); Spacer(); Text(Show.day(at.date)).font(.subheadline).foregroundStyle(.secondary) }
            if line.count > 1 {
                Chart {
                    if kind == .weight { ForEach(all) { PointMark(x: .value("Day", $0.date), y: .value(kind.name, kind.shown($0.value))).foregroundStyle(Color.lifting.opacity(0.3)).symbolSize(18) } }
                    ForEach(Array(line.enumerated()), id: \.offset) { _, d in LineMark(x: .value("Day", d.date), y: .value(kind.name, kind.shown(d.value))).foregroundStyle(Color.lifting).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)) }
                    PointMark(x: .value("Day", at.date), y: .value(kind.name, kind.shown(at.value))).foregroundStyle(Color.lifting).symbolSize(90)
                }
                .chartXSelection(value: $picked).chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.06)); AxisValueLabel(format: .dateTime.month(.abbreviated).day()) } }
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.06)); AxisValueLabel() } }
                .frame(height: 190).sensoryFeedback(.selection, trigger: at.date)
                Text("\(abs(change) < 0.05 ? "No change" : "\(change > 0 ? "Up" : "Down") \(kind.words(abs(change)))") since \(month.date.formatted(.dateTime.month(.abbreviated).day())).\(kind == .weight ? " The line is an average that leans on the last ten days or so, and the dots are what the scale said." : "")").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .cardBox()
    }

    /// One a day, and only days that aren't here yet.
    private func bring() async {
        asking = true
        let found = await Health.shared.weights(), cal = Calendar.current
        var have = Set(model.you.measures.filter { $0.kind == .weight }.map { cal.startOfDay(for: $0.date) }), new: [Measure] = []
        for w in found where have.insert(cal.startOfDay(for: w.time)).inserted { new.append(Measure(.weight, w.value, on: w.time)) }
        if !new.isEmpty { model.you.measures += new }
        asking = false
        model.say(new.isEmpty ? "Nothing new in Apple Health" : "\(Show.count(new.count, "weight")) came in")
    }
}

private struct AddMeasure: View {
    @Environment(\.dismiss) private var dismiss
    @State var kind: Measure.Kind
    var last: Double?
    var done: (Measure) -> Void
    @State private var text = ""
    @State private var date = Date.now
    @FocusState private var typing: Bool

    var body: some View {
        let value = Double(text.replacingOccurrences(of: ",", with: "."))
        VStack(spacing: 16) {
            SheetHeader(title: "Add", close: { dismiss() })
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField(last.map { kind.shown($0).formatted(.number.precision(.fractionLength(0...1))) } ?? "0", text: $text).keyboardType(.decimalPad).font(.system(size: 52, weight: .heavy, design: .default)).monospacedDigit().multilineTextAlignment(.trailing).focused($typing).fixedSize()
                Text(kind.unit).font(.title2.weight(.bold)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).contentShape(.rect).onTapGesture { typing = true }
            VStack(spacing: 0) {
                HStack { Text("What"); Spacer(); Picker("What", selection: $kind) { ForEach(Measure.Kind.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden() }.frame(minHeight: 48)
                Divider()
                DatePicker("When", selection: $date, in: ...Date.now, displayedComponents: .date).frame(minHeight: 48)
            }
            .padding(.horizontal, 16).background(Color.card, in: .rect(cornerRadius: 22))
            Button("Save") { if let value, value > 0 { done(Measure(kind, kind.kept(value), on: date)); dismiss() } }.buttonStyle(WideStyle(tint: .lifting, filled: true)).disabled((value ?? 0) <= 0)
            Spacer(minLength: 0)
        }
        .padding(16).tint(.lifting).background(Color.page).presentationBackground(Color.page).presentationDetents([.height(360)]).presentationDragIndicator(.visible).onAppear { typing = true }
    }
}
