import ChalkCore
import CoreLocation
import HealthKit

/// Apple Health's part in a workout. It keeps the app awake with the wrist down, measures heart rate and steps, and keeps a copy of the workout.
/// Everything still records without it.
@MainActor final class Vitals: NSObject {
    static let shared = Vitals()

    /// Whichever recording is going on listens here.
    struct Ears {
        var beat: (Beat) -> Void = { _ in }
        /// Meters from your steps since the start.
        var steps: (Double) -> Void = { _ in }
        /// How you're running right now. Only what just came in is filled in.
        var form: (Run.Form) -> Void = { _ in }
        /// Paused or carried on from outside the app.
        var paused: (Bool) -> Void = { _ in }
        /// The crown and the side button pressed together.
        var toggle: () -> Void = {}
    }

    var ears = Ears()
    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    /// What the app itself last asked for, so its own pause isn't taken for one from outside.
    private var asked: HKWorkoutSessionState?
    private var hasBegun = false
    /// Closing the workout takes a moment, and it can't be saved before that's done.
    private var closing: Task<Void, Never>?

    /// What was true the last time it asked. It asks before every recording.
    private var isAllowed = UserDefaults.standard.bool(forKey: "healthIsAllowed")

    /// Asked when the app is first opened, so the question doesn't come up in the middle of a run.
    func ask() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        _ = try? await store.requestAuthorization(
            toShare: [.workoutType(), HKSeriesType.workoutRoute(), HKQuantityType(.workoutEffortScore)],
            read: Set([HKQuantityType(.heartRate), HKQuantityType(.distanceWalkingRunning)] + Self.form.map { HKQuantityType($0) }))
        isAllowed = await Aside.ask { [store] in store.authorizationStatus(for: .workoutType()) == .sharingAuthorized }
        UserDefaults.standard.set(isAllowed, forKey: "healthIsAllowed")
    }

    /// True the first time something is recorded without Apple Health, so the app says so once and not every day.
    func shouldSayItIsOff() -> Bool {
        let said = UserDefaults.standard.bool(forKey: "saidHealthIsOff"), off = !isAllowed
        UserDefaults.standard.set(off, forKey: "saidHealthIsOff")
        return off && !said
    }

    /// Wakes the heart rate sensor during the countdown.
    func warm(_ activity: HKWorkoutActivityType, indoors: Bool) {
        guard session == nil, isAllowed else { return }
        let kind = HKWorkoutConfiguration()
        kind.activityType = activity
        kind.locationType = indoors ? .indoor : .outdoor
        guard let new = try? HKWorkoutSession(healthStore: store, configuration: kind) else { return }
        attach(new, kind)
        new.prepare()
    }

    func begin(at date: Date) {
        hasBegun = true
        session?.startActivity(with: date)
        Task { [builder] in try? await builder?.beginCollection(at: date) }
    }

    /// Picks a workout back up after watchOS closed the app in the middle of it.
    func recover() async -> Bool {
        guard session == nil, let old = try? await store.recoverActiveWorkoutSession() else { return false }
        attach(old, old.workoutConfiguration)
        hasBegun = true
        return true
    }

    func pause() { asked = .paused; session?.pause() }
    func resume() { asked = .running; session?.resume() }

    /// Stops counting but keeps the app awake while it asks how that felt.
    func stop(at date: Date) {
        session?.stopActivity(with: date)
        closing = Task { [builder] in try? await builder?.endCollection(at: date) }
    }

    /// - Parameter effort: how hard it felt, 1 to 10, which Apple Health counts the same way.
    func save(_ id: UUID, start: Date, end: Date, route: [Fix] = [], effort: Double?) async {
        let (old, made, closing) = (session, builder, closing)
        letGo()
        await closing?.value
        if let made {
            try? await made.addMetadata([HKMetadataKeyExternalUUID: id.uuidString])
            // Without permission this fails, and Chalk's own recording is unaffected.
            if let workout = try? await made.finishWorkout() {
                await attach(route, to: workout)
                if let effort {
                    let sample = HKQuantitySample(type: HKQuantityType(.workoutEffortScore), quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: effort), start: start, end: end)
                    _ = try? await store.relateWorkoutEffortSample(sample, with: workout, activity: nil)
                }
            }
        }
        old?.end()
    }

    func discard() {
        if hasBegun { builder?.discardWorkout() }
        session?.end()
        letGo()
    }

    // MARK: Inside

    /// What the watch can measure about how you run, besides your heart.
    private nonisolated static let form: [HKQuantityTypeIdentifier] = [.activeEnergyBurned, .runningPower, .runningStrideLength, .runningGroundContactTime, .runningVerticalOscillation]

    private func letGo() { (session, builder, asked, hasBegun, closing, ears) = (nil, nil, nil, false, nil, Ears()) }

    private func attach(_ new: HKWorkoutSession, _ kind: HKWorkoutConfiguration) {
        session = new
        builder = new.associatedWorkoutBuilder()
        let source = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: kind)
        if kind.activityType == .running { for f in Self.form { source.enableCollection(for: HKQuantityType(f), predicate: nil) } }
        builder?.dataSource = source
        builder?.delegate = self
        new.delegate = self
    }

    private func attach(_ route: [Fix], to workout: HKWorkout) async {
        let places = route.filter { $0.accuracy >= 0 && $0.accuracy <= 50 }.map {
            CLLocation(coordinate: .init(latitude: $0.latitude, longitude: $0.longitude), altitude: $0.altitude ?? 0, horizontalAccuracy: $0.accuracy, verticalAccuracy: $0.altitude == nil ? -1 : 5, timestamp: Date(timeIntervalSince1970: $0.time))
        }
        guard places.count > 1 else { return }
        let line = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        for from in stride(from: 0, to: places.count, by: 500) { try? await line.insertRouteData(Array(places[from..<min(from + 500, places.count)])) }
        _ = try? await line.finishRoute(with: workout, metadata: nil)
    }
}

extension Vitals: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(_ session: HKWorkoutSession, didChangeTo to: HKWorkoutSessionState, from: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            guard session === self.session, to == .paused || (to == .running && from == .paused) else { return }
            if let asked = self.asked { if asked == to { self.asked = nil }; return }
            self.ears.paused(to == .paused)
        }
    }

    /// Another app's workout took over, or Apple Health refused. The heart rate goes quiet and the recording carries on.
    nonisolated func workoutSession(_ session: HKWorkoutSession, didFailWithError error: Error) {}

    nonisolated func workoutSession(_ session: HKWorkoutSession, didGenerate event: HKWorkoutEvent) {
        guard event.type == .pauseOrResumeRequest else { return }
        Task { @MainActor in self.ears.toggle() }
    }

    nonisolated func workoutBuilder(_ builder: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        var beat: Beat?, meters: Double?
        let heart = HKQuantityType(.heartRate), steps = HKQuantityType(.distanceWalkingRunning)
        if types.contains(heart), let seen = builder.statistics(for: heart), let latest = seen.mostRecentQuantity() {
            beat = Beat(time: (seen.mostRecentQuantityDateInterval()?.end ?? .now).timeIntervalSince1970, rate: latest.doubleValue(for: .count().unitDivided(by: .minute())))
        }
        if types.contains(steps) { meters = builder.statistics(for: steps)?.sumQuantity()?.doubleValue(for: .meter()) }
        func latest(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit) -> Double? { types.contains(HKQuantityType(id)) ? builder.statistics(for: HKQuantityType(id))?.mostRecentQuantity()?.doubleValue(for: unit) : nil }
        let form = Run.Form(power: latest(.runningPower, .watt()), stride: latest(.runningStrideLength, .meter()), contact: latest(.runningGroundContactTime, .secondUnit(with: .milli)),
                            bounce: latest(.runningVerticalOscillation, .meterUnit(with: .centi)),
                            energy: types.contains(HKQuantityType(.activeEnergyBurned)) ? builder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) : nil)
        Task { @MainActor [beat, meters] in
            guard builder === self.builder else { return }
            if let beat { self.ears.beat(beat) }
            if let meters { self.ears.steps(meters) }
            if !form.isEmpty { self.ears.form(form) }
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ builder: HKLiveWorkoutBuilder) {}
}
