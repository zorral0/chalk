import ChalkCore
import SwiftUI

/// What a finished run came to.
struct RunSummary: Equatable, Sendable {
    struct Record: Equatable, Sendable { var name: String; var time: TimeInterval; var before: TimeInterval? }
    var name: String
    var isIndoor = false
    var distance = 0.0
    var board = Board()
    var splits: [TimeInterval] = []
    var splitEvery = Show.unit
    /// Seconds ahead of what you ran against.
    var lead: Double?
    var chase: String?
    /// Your fastest over a distance, today included.
    var records: [Record] = []
    /// The final numbers, worked out from the whole recording the same way as on the phone.
    var moving, climb, rate: Double?

    init(name: String, isIndoor: Bool, distance: Double, board: Board, splits: SplitClock, plan: RunPlan) {
        (self.name, self.isIndoor, self.distance, self.board, self.splits, splitEvery) = (name, isIndoor, distance, board, splits.done, splits.unit)
        if let chase = plan.chase, plan.lead != nil || distance >= chase.distance * 0.98 {
            (lead, self.chase) = (plan.lead ?? chase.lead(distance: distance, time: chase.isEven ? board.now.clock : board.now.moving).seconds, chase.name)
        }
    }

    /// Goes over the whole recording again for the numbers that need all of it.
    mutating func finish(_ run: Run, fixes: [Fix], beats: [Beat], marks: [WatchNews.Mark]) {
        let d = Digest(run, track: Track(run.told == nil ? fixes : [], pauses: run.pauses), beats: beats)
        if d.distance > 0 { (distance, moving) = (d.distance, d.moving) }
        climb = run.told == nil ? d.up : nil
        rate = d.averageRate
        records = d.bests.compactMap { b in
            // Times over a distance you've never run aren't worth a cheer every time.
            guard let old = marks.first(where: { $0.distance == b.mark.rawValue })?.best, b.time < old else { return nil }
            return Record(name: b.mark.name, time: b.time, before: old)
        }
    }
}

/// Asks how hard it was. Nothing is filled in, so an answer is always a real one.
struct EffortPage: View {
    var tint: Color
    var save: (Double?) -> Void
    @State private var step: Int
    @FocusState private var isTurning: Bool

    init(tint: Color, step: Int = 0, save: @escaping (Double?) -> Void) { self.tint = tint; self.save = save; _step = State(initialValue: step) }

    var body: some View {
        Fit { k in
            VStack(spacing: 0) {
                Text("How hard did it feel?").font(.system(size: 16 * k, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Text(step > 0 ? "\(step)" : "–").font(.system(size: 62 * k, weight: .heavy)).monospacedDigit().foregroundStyle(step > 0 ? tint : .secondary).frame(height: 60 * k)
                Text(step > 0 ? HowHard.word(step) : "Turn the Crown").font(.system(size: 16 * k, weight: .semibold)).foregroundStyle(step > 0 ? .primary : .secondary).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                HStack(spacing: 3) { ForEach(1...10, id: \.self) { n in Capsule().fill(n <= step ? tint.opacity(0.4 + Double(n) * 0.06) : Color.well).frame(height: 8) } }
                Spacer(minLength: 8)
                Button(step > 0 ? "Save" : "Skip") { save(step > 0 ? Double(step) : nil) }.buttonStyle(BigButton(tint: step > 0 ? tint : .white, filled: step > 0, height: 42 * k)).handGestureShortcut(.primaryAction, isEnabled: step > 0)
            }
            .crown(Double(step), in: 0...10) { step = Int($0) }
            .focused($isTurning)
        }
        .onAppear { isTurning = true }
        .accessibilityElement(children: .contain)
    }
}

/// Lets a treadmill have the last word on distance.
struct CorrectPage: View {
    var isIndoor: Bool
    var done: (Double) -> Void
    /// Hundredths of a kilometer or mile.
    @State private var hundredths: Double
    @FocusState private var isTurning: Bool

    init(meters: Double, isIndoor: Bool, done: @escaping (Double) -> Void) { self.isIndoor = isIndoor; self.done = done; _hundredths = State(initialValue: (meters / Show.unit * 100).rounded()) }

    var body: some View {
        Fit { k in
            VStack(alignment: .leading, spacing: 0) {
                Text("How far was it?").font(.system(size: 18 * k, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Figure(Show.number(hundredths / 100, 2), Show.unitName, size: 52 * k, tint: .running)
                Text(isIndoor ? "Turn the Crown to match the treadmill." : "Counted from your steps. Turn the Crown to change it.").font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(3).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Button("Next") { done(hundredths / 100 * Show.unit) }.buttonStyle(BigButton(filled: true)).handGestureShortcut(.primaryAction)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .crown(hundredths, in: 0...10_000, quick: true) { hundredths = $0 }
            .focused($isTurning)
        }
        .onAppear { isTurning = true }
    }
}

/// The parts both summaries are made of.
enum SummaryBody {
    struct Item: Identifiable { var value: String, unit = "", name: String; var id: String { name } }

    static func cell(_ item: Item, _ size: CGFloat, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: -1) {
            Figure(item.value, item.unit, size: size, tint: tint)
            Text(item.name).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    static func heading(_ s: String) -> some View { Text(s).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 4).padding(.bottom, -4).accessibilityAddTraits(.isHeader) }

    static func note(_ symbol: String, _ title: String, _ detail: String, _ tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 0) { Text(title).font(.system(size: 15, weight: .semibold)); Text(detail).font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary) }.lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(8).background(Color.card, in: .rect(cornerRadius: 12)).accessibilityElement(children: .combine)
    }
}

/// Everything about the run that just ended, for the inside of a scroll view.
struct RunSummaryBody: View {
    var summary: RunSummary
    var place: String
    var isSent: Bool
    var close: () -> Void = {}

    var body: some View {
        let items = items
        VStack(alignment: .leading, spacing: 10) {
            Text(summary.name).font(.system(size: 20, weight: .bold)).lineLimit(2)
            SummaryBody.cell(.init(value: Show.number(summary.distance / Show.unit, 2), unit: Show.unitName, name: "Distance"), 44, .running)
            ForEach(summary.records, id: \.name) { r in
                SummaryBody.note("medal.fill", "Your fastest \(r.name)", "\(Show.clock(r.time))\(r.before.map { ", \(Show.clock(max(1, $0 - r.time))) better" } ?? "")", .running)
            }
            if let lead = summary.lead, let chase = summary.chase { SummaryBody.note(lead >= 0 ? "flag.checkered" : "flag", "\(Show.clock(abs(lead))) \(lead >= 0 ? "ahead" : "behind")", chase, .running) }
            ForEach(Array(stride(from: 0, to: items.count, by: 2)), id: \.self) { i in
                HStack(alignment: .top, spacing: 6) { ForEach(items[i..<min(i + 2, items.count)]) { SummaryBody.cell($0, 22, .white).frame(maxWidth: .infinity, alignment: .leading) } }
            }
            if summary.board.zones.reduce(0, +) > 30 { SummaryBody.heading("Heart rate zones"); ZoneBars(zones: summary.board.zones) }
            if !summary.board.laps.isEmpty {
                let last = summary.board.lapNow
                SummaryBody.heading("Laps")
                BarList(bars: BarsPage.bars(summary.board.laps + (last.time >= 3 ? [last] : [])))
            }
            if !summary.splits.isEmpty { SummaryBody.heading("Splits"); BarList(bars: BarsPage.bars(summary.splits, every: summary.splitEvery)) }
            Label(place, systemImage: isSent ? "checkmark" : "iphone").labelStyle(Tight()).font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 2)
            Button("Done", action: close).buttonStyle(BigButton(filled: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var items: [SummaryBody.Item] {
        let b = summary.board, moving = summary.moving ?? b.now.moving
        var out: [SummaryBody.Item] = [.init(value: Show.clock(moving), name: "Time")]
        func add(_ value: Double?, _ name: String, _ show: (Double) -> (String, String)) { if let value { let s = show(value); out.append(.init(value: s.0, unit: s.1, name: name)) } }
        func whole(_ unit: String) -> (Double) -> (String, String) { { ("\(Int($0.rounded()))", unit) } }
        if summary.distance > 0 { add(moving / summary.distance, "Pace") { (Show.paceOnly($0), "/" + Show.unitName) } }
        add(summary.rate ?? b.averageRate, "Heart rate", whole("bpm"))
        add(b.highestRate, "Highest", whole("bpm"))
        if !summary.isIndoor { add(summary.climb ?? b.now.climb, "Climb") { let h = Show.height($0).split(separator: " "); return (String(h.first ?? "0"), String(h.last ?? "")) } }
        if b.load >= 1 { add(b.load, "Load", whole("")) }
        add(b.now.energy, "Active", whole("cal"))
        add(b.averageCadence, "Cadence", whole("spm"))
        add(b.averagePower, "Power", whole("w"))
        add(b.averageStride, "Stride") { Show.metric ? (Show.number($0, 2), "m") : (Show.number($0 * 3.28084, 1), "ft") }
        return out
    }
}
