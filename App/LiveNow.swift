import ActivityKit
import ChalkCore
import UIKit

/// Keeps the Lock Screen and the Dynamic Island up to date.
@MainActor final class LiveNow {
    static let shared = LiveNow()

    private var activity: Activity<OnTheGo>?
    private var sent: OnTheGo.ContentState?
    private var sentAt = Date.distantPast
    /// Swiping it away means "not this time".
    private var dismissed = false
    /// Being closed right now, so the next session doesn't take one of these over.
    private var closing: Set<String> = []

    func show(run r: Recorder) {
        guard r.phase != .idle else { return }
        var numbers = [OnTheGo.Number(value: Show.distance(r.distance), name: "Distance", symbol: "point.topleft.down.to.point.bottomright.curvepath"), .init(value: r.pace.map(Show.pace) ?? "–", name: "Pace", symbol: "speedometer")]
        if let rate = r.rate { numbers.append(.init(value: Show.rate(rate), name: "Heart rate", symbol: "heart.fill")) }
        let now = Date.now, clock = r.clock(at: now), step = r.coach?.step
        show(.init(title: r.phase == .paused ? "Paused" : step.map { "\($0.name), \($0.goalWords)" } ?? "Running", detail: r.coach?.next.map { "Then \($0.name.lowercased()), \($0.goalWords)" }, numbers: numbers, from: now.addingTimeInterval(-clock), stopped: r.phase == .paused ? clock : nil), run: true)
    }

    func show(gym g: GymFloor) {
        guard let s = g.session else { return }
        let next = g.next, held = g.hold != nil
        show(.init(title: s.name, numbers: [.init(value: "\(g.done) of \(g.planned)", name: "Sets", symbol: "checkmark.circle"), .init(value: Show.volume(s.volume), name: "Lifted", symbol: "scalemass")], from: s.start, restStart: g.rest?.start, restEnd: g.rest?.end, next: next.map { $0.block.exercise.name + (held ? ", holding" : "") }, set: next.flatMap { g.knows($0.block, $0.lift) ? $0.lift.words($0.block.exercise.kind) : nil }), run: false)
    }

    private func show(_ state: OnTheGo.ContentState, run: Bool) {
        guard !Rehearsal.on, ActivityAuthorizationInfo().areActivitiesEnabled, !dismissed else { return }
        // After a restart, take over the one that's already showing.
        if activity == nil { activity = Activity<OnTheGo>.activities.first { $0.attributes.isRun == run && !closing.contains($0.id) && [.active, .stale].contains($0.activityState) } }
        switch activity?.activityState {
        case .dismissed: (dismissed, activity) = (true, nil); return
        case .ended: activity = nil
        default: break
        }
        guard worthSending(state) else { return }
        // It says so if the app stops, so old numbers never pass for new ones.
        // In the gym, that's the moment the rest is over.
        let content = ActivityContent(state: state, staleDate: run ? (state.isPaused ? nil : .now + 300) : state.restEnd.flatMap { $0 > .now ? $0 : nil })
        if let activity { Task { await activity.update(content) } } else {
            // Only an open app may start one. Otherwise the next update from the foreground does it.
            guard UIApplication.shared.applicationState == .active, let new = try? Activity.request(attributes: OnTheGo(isRun: run), content: content) else { return }
            activity = new
        }
        (sent, sentAt) = (state, .now)
    }

    func end(run: Bool) {
        let showing = Activity<OnTheGo>.activities.filter { $0.attributes.isRun == run }
        (activity, sent, dismissed) = (nil, nil, false)
        closing.formUnion(showing.map(\.id))
        Task { for a in showing { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// The clock runs by itself, so only the numbers need sending, a few times a minute.
    private func worthSending(_ s: OnTheGo.ContentState) -> Bool {
        guard let sent, activity != nil else { return true }
        if s.title != sent.title || s.isPaused != sent.isPaused || s.restEnd != sent.restEnd || s.detail != sent.detail || s.next != sent.next || s.set != sent.set { return true }
        return s.numbers != sent.numbers && Date.now.timeIntervalSince(sentAt) > 8
    }
}
