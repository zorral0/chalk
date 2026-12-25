import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main struct ChalkWidgets: WidgetBundle {
    var body: some Widget { OnTheGoActivity() }
}

struct OnTheGoActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OnTheGo.self) { context in
            LockScreen(state: context.state, isRun: context.attributes.isRun, stale: context.isStale).activityBackgroundTint(.card).widgetURL(URL(string: "chalk://record"))
        } dynamicIsland: { context in
            let s = context.state, run = context.attributes.isRun, tint: Color = run ? .running : .lifting
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { HStack(spacing: 8) { Mark(state: s, isRun: run); Text(s.title).font(.headline).lineLimit(1) }.padding(.leading, 4).dynamicIsland(verticalPlacement: .belowIfTooWide) }
                DynamicIslandExpandedRegion(.trailing) { Clock(state: s).font(.title3.weight(.bold)).foregroundStyle(tint).padding(.trailing, 4) }
                DynamicIslandExpandedRegion(.bottom) { VStack(alignment: .leading, spacing: 10) { if !run { NextSet(state: s); RestBar(state: s, stale: context.isStale) } else { Strip(numbers: s.numbers); if let d = s.detail { Text(d).font(.footnote).foregroundStyle(.secondary).lineLimit(1) } } }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4) }
            } compactLeading: {
                Mark(state: s, isRun: run)
            } compactTrailing: {
                if let end = s.restEnd, end > .now { Text(timerInterval: Date.now...end, countsDown: true).monospacedDigit().foregroundStyle(tint).frame(width: 44) } else if run, let first = s.numbers.first { Text(first.value).monospacedDigit().foregroundStyle(tint) } else { Clock(state: s).foregroundStyle(tint).frame(width: 50) }
            } minimal: {
                Mark(state: s, isRun: run)
            }
            .keylineTint(tint).widgetURL(URL(string: "chalk://record"))
        }
    }
}

private struct LockScreen: View {
    let state: OnTheGo.ContentState
    let isRun, stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: isRun ? 12 : 10) {
            if stale, isRun { Label("Not updating. Open Chalk to check your run.", systemImage: "exclamationmark.triangle.fill").font(.subheadline.weight(.semibold)) } else {
                HStack(spacing: 8) {
                    Mark(state: state, isRun: isRun)
                    Text(state.title).font(.title3.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    Clock(state: state).font(.title2.weight(.bold)).foregroundStyle(isRun ? Color.running : .lifting)
                }
                if !isRun { NextSet(state: state); RestBar(state: state, stale: stale) }
            }
            if isRun { Strip(numbers: state.numbers).opacity(stale ? 0.6 : 1) }
            if isRun, !stale, let d = state.detail { Text(d).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
        }
        .padding(isRun ? 16 : 14)
    }
}

/// The set that's up, and the button that ticks it.
private struct NextSet: View {
    let state: OnTheGo.ContentState
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(state.next ?? "Every set is done").font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                Text(state.set ?? (state.next == nil ? state.numbers.map(\.value).joined(separator: ", ") : "Open to fill in")).font(.title2.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            if state.set != nil {
                Button(intent: TickNextSet()) { Image(systemName: "checkmark").font(.title3.weight(.heavy)).foregroundStyle(Color.onFill).frame(width: 60, height: 44).background(Color.lifting, in: .rect(cornerRadius: 13)) }.buttonStyle(.plain).accessibilityLabel("Tick this set")
            }
        }
    }
}

private struct Clock: View {
    let state: OnTheGo.ContentState
    var body: some View {
        Group { if let s = state.stopped { Text(Show.clock(s)) } else { Text(timerInterval: state.from...state.from.addingTimeInterval(86400), countsDown: false) } }
            .monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1)
    }
}

private struct RestBar: View {
    let state: OnTheGo.ContentState
    let stale: Bool
    var body: some View {
        if let a = state.restStart, let b = state.restEnd {
            HStack(spacing: 8) {
                if b > .now, !stale {
                    button("−15", "15 seconds less", ChangeRest(-15))
                    ProgressView(timerInterval: a...b, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() }).tint(.lifting)
                    Text(timerInterval: Date.now...b, countsDown: true).font(.title3.weight(.bold)).monospacedDigit().multilineTextAlignment(.center).frame(width: 58)
                    button("+15", "15 seconds more", ChangeRest(15))
                    button("Skip", "Skip the rest", SkipRest())
                } else {
                    // Counts on, so you see how long you've really stood there.
                    Text("Rest is over").font(.subheadline.weight(.semibold)).foregroundStyle(Color.lifting)
                    Spacer()
                    Text(timerInterval: a...a.addingTimeInterval(3600), countsDown: false).font(.subheadline.weight(.bold)).monospacedDigit().multilineTextAlignment(.trailing)
                }
            }
            .frame(height: 32)
        }
    }
    private func button(_ words: String, _ says: String, _ intent: some LiveActivityIntent) -> some View {
        Button(intent: intent) { Text(words).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(Color.lifting).padding(.horizontal, 10).frame(height: 32).background(Color.lifting.opacity(0.18), in: .capsule) }.buttonStyle(.plain).accessibilityLabel(says)
    }
}

private struct Strip: View {
    var numbers: [OnTheGo.Number]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(numbers.enumerated()), id: \.offset) { i, n in
                if i > 0 { Rectangle().fill(.quaternary).frame(width: 1, height: 30).padding(.horizontal, 12) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(n.value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 3) { Image(systemName: n.symbol).imageScale(.small).fontWeight(.semibold); Text(n.name) }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct Mark: View {
    let state: OnTheGo.ContentState
    let isRun: Bool
    var body: some View { Image(systemName: state.isPaused ? "pause.fill" : isRun ? "figure.run" : "dumbbell.fill").foregroundStyle(isRun ? Color.running : .lifting).accessibilityLabel(isRun ? "Running" : "In the gym") }
}
