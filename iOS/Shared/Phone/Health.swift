import ChalkCore
import CoreLocation
import HealthKit
import UIKit

extension HKUnit { static let beats = HKUnit.count().unitDivided(by: .minute()) }

/// Apple Health, both ways: past runs and gym sessions come in, and new ones go back. It does nothing, and asks for nothing, until it's turned on.
@MainActor @Observable final class Health {
    static let shared = Health()

    /// What Apple Health knows about you.
    struct Known: Sendable { var birthYear: Int?; var resting, kilograms: Double?; var isWoman: Bool? }
    enum Found: Sendable { case run(Run, [Fix], [Beat]), gym(GymSession) }

    private(set) var isOn = UserDefaults.standard.bool(forKey: "health")
    /// Whether runs recorded here are saved there too.
    var saves: Bool = UserDefaults.standard.object(forKey: "healthSaves") as? Bool ?? true { didSet { UserDefaults.standard.set(saves, forKey: "healthSaves") } }
    @ObservationIgnored private let store = HKHealthStore()

    static var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let writes: Set<HKSampleType> = [.workoutType(), HKSeriesType.workoutRoute(), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate), HKQuantityType(.workoutEffortScore)]
    private static let reads: Set<HKObjectType> = [.workoutType(), HKSeriesType.workoutRoute(), HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.bodyMass), HKQuantityType(.workoutEffortScore), HKQuantityType(.activeEnergyBurned), HKCharacteristicType(.dateOfBirth), HKCharacteristicType(.biologicalSex)]

    func turnOn() async throws {
        try await store.requestAuthorization(toShare: Self.writes, read: Self.reads)
        isOn = true
        UserDefaults.standard.set(true, forKey: "health")
    }
    func turnOff() { isOn = false; UserDefaults.standard.set(false, forKey: "health") }
    var maySave: Bool { store.authorizationStatus(for: .workoutType()) == .sharingAuthorized }

    // MARK: Reading

    func know() async -> Known {
        guard isOn else { return Known() }
        var out = Known(birthYear: (try? store.dateOfBirthComponents())?.year)
        switch try? store.biologicalSex().biologicalSex { case .female: out.isWoman = true; case .male: out.isWoman = false; default: break }
        let month = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-30 * 86400), end: nil)
        let rests = await quantities(.restingHeartRate, .beats, month)
        if !rests.isEmpty { out.resting = rests.map(\.value).sorted()[rests.count / 2] }
        out.kilograms = (await quantities(.bodyMass, .gramUnit(with: .kilo), nil, limit: 1)).first?.value
        return out
    }

    /// Every weight there is, the oldest first.
    func weights() async -> [(time: Date, value: Double)] { await quantities(.bodyMass, .gramUnit(with: .kilo), nil) }

    private func quantities(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ when: NSPredicate?, limit: Int? = nil) async -> [(time: Date, value: Double)] {
        let look = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: when)], sortDescriptors: [SortDescriptor(\.startDate, order: limit == nil ? .forward : .reverse)], limit: limit)
        return ((try? await look.result(for: store)) ?? []).map { ($0.startDate, $0.quantity.doubleValue(for: unit)) }
    }

    /// Heart rate from any watch, strap or AirPods that write to Apple Health.
    func heartRate(from start: Date, to end: Date) async -> [Beat] {
        guard isOn else { return [] }
        return await quantities(.heartRate, .beats, HKQuery.predicateForSamples(withStart: start, end: end)).map { Beat(time: $0.time.timeIntervalSince1970, rate: $0.value) }
    }

    /// Every run and gym session that isn't Chalk's own, oldest first.
    func workouts(since: Date?) async -> [HKWorkout] {
        guard isOn else { return [] }
        let look = HKSampleQueryDescriptor(predicates: [.workout(since.map { HKQuery.predicateForSamples(withStart: $0, end: nil) })], sortDescriptors: [SortDescriptor(\.startDate)])
        return ((try? await look.result(for: store)) ?? []).filter { w in
            [.running, .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining].contains(w.workoutActivityType)
                && (!w.sourceRevision.source.bundleIdentifier.hasPrefix("local.chalk") || Self.readsOwn) && w.duration > (Self.readsOwn ? 10 : 60)
        }
    }

    /// Only for trying out the import: Chalk's own workouts are normally left alone.
    private static var readsOwn: Bool {
        #if DEBUG
        CommandLine.arguments.contains("--read-own")
        #else
        false
        #endif
    }

    static func key(_ w: HKWorkout) -> String { "health:\(w.uuid.uuidString)" }

    /// One workout with everything that belongs to it.
    func open(_ w: HKWorkout) async -> Found {
        let id = Import.id(for: Self.key(w)), zone = (w.metadata?[HKMetadataKeyTimeZone] as? String) ?? TimeZone.current.identifier
        let effort = await effort(of: w)
        guard w.workoutActivityType == .running else {
            let name = w.workoutActivityType == .coreTraining ? "Core" : "Gym"
            return .gym(GymSession(id: id, name: name, start: w.startDate, end: w.endDate, effort: effort, note: "From \(w.sourceRevision.source.name)", key: Self.key(w)))
        }
        async let route = route(of: w)
        async let beats = heartRate(from: w.startDate, to: w.endDate)
        var pauses: [Span] = [], laps: [TimeInterval] = [], from: TimeInterval?
        let start = w.startDate.timeIntervalSince1970, end = w.endDate.timeIntervalSince1970
        for e in w.workoutEvents ?? [] {
            let t = e.dateInterval.start.timeIntervalSince1970
            switch e.type {
            case .pause, .motionPaused: from = from ?? t
            case .resume, .motionResumed: if let f = from { pauses.append(Span(f, t)); from = nil }
            case .lap: if e.dateInterval.end.timeIntervalSince1970 < end - 2 { laps.append(e.dateInterval.end.timeIntervalSince1970) }
            default: break
            }
        }
        // Paused and then ended without going on again.
        if let from, end > from { pauses.append(Span(from, end)) }
        let far = w.statistics(for: HKQuantityType(.distanceWalkingRunning)), meters = far?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
        let indoor = w.metadata?[HKMetadataKeyIndoorWorkout] as? Bool ?? false, zoned = TimeZone(identifier: zone) ?? .current
        var run = Run(id: id, name: Run.usualName(at: w.startDate, zone: zoned), start: w.startDate, zone: zone, source: .health, key: Self.key(w), effort: effort, isIndoor: indoor, pauses: pauses, laps: laps)
        let climb = (w.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())
        run.told = .init(distance: meters, moving: w.duration, elapsed: w.endDate.timeIntervalSince(w.startDate), climb: climb)
        var fixes = await route
        if let line = fixes.asLine(from: start, lasting: end - start, covering: meters) { fixes = line; run.isLine = !line.isEmpty }
        return await .run(run, fixes, beats)
    }

    /// Which of these are the same thing recorded by two apps, and so should be left out.
    func doubles(_ all: [HKWorkout]) async -> Set<UUID> {
        var out = Set<UUID>()
        for running in [true, false] {
            let these = all.filter { ($0.workoutActivityType == .running) == running }.sorted { $0.startDate < $1.startDate }
            var claims: [Import.Claim] = [], latest = Date.distantPast
            for (i, w) in these.enumerated() {
                var worth = w.statistics(for: HKQuantityType(.heartRate)) == nil ? 0 : 2
                // Whether there's a route takes asking, so only where it matters.
                if latest > w.startDate || (i + 1 < these.count && these[i + 1].startDate < w.endDate), await !route(of: w).isEmpty { worth += 1 }
                latest = max(latest, w.endDate)
                claims.append(.init(start: w.startDate.timeIntervalSince1970, end: w.endDate.timeIntervalSince1970, worth: worth))
            }
            out.formUnion(Import.doubles(claims).map { these[$0].uuid })
        }
        return out
    }

    private func route(of w: HKWorkout) async -> [Fix] {
        let look = HKSampleQueryDescriptor(predicates: [.sample(type: HKSeriesType.workoutRoute(), predicate: HKQuery.predicateForObjects(from: w))], sortDescriptors: [])
        var out: [Fix] = []
        for case let route as HKWorkoutRoute in (try? await look.result(for: store)) ?? [] {
            do {
                for try await l in HKWorkoutRouteQueryDescriptor(route).results(for: store) {
                    out.append(Fix(time: l.timestamp.timeIntervalSince1970, latitude: l.coordinate.latitude, longitude: l.coordinate.longitude, altitude: l.verticalAccuracy > 0 ? l.altitude : nil, accuracy: l.horizontalAccuracy))
                }
            } catch {}
        }
        return out.sorted { $0.time < $1.time }
    }

    private func effort(of w: HKWorkout) async -> Double? {
        let look = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.workoutEffortScore), predicate: HKQuery.predicateForWorkoutEffortSamplesRelated(workout: w, activity: nil))], sortDescriptors: [], limit: 1)
        return ((try? await look.result(for: store)) ?? []).first?.quantity.doubleValue(for: .appleEffortScore())
    }

    // MARK: Saving

    /// What still has to go to Apple Health, which takes nothing while the phone is locked.
    private(set) var owed: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "owedToHealth") ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: "owedToHealth") }
    }

    func save(_ run: Run, _ digest: Digest, fixes: [Fix], beats: [Beat]) async {
        guard isOn, saves, maySave, run.source == .phone else { return }
        let end = run.start.addingTimeInterval(max(1, digest.elapsed))
        let kind = HKWorkoutConfiguration()
        kind.activityType = .running
        kind.locationType = run.isIndoor ? .indoor : .outdoor
        await keep(run.id, kind, from: run.start, to: end, effort: run.effort) { [self] builder in
            var samples: [HKSample] = []
            if may(.distanceWalkingRunning), digest.distance > 0 { samples.append(HKQuantitySample(type: HKQuantityType(.distanceWalkingRunning), quantity: HKQuantity(unit: .meter(), doubleValue: digest.distance), start: run.start, end: end)) }
            if may(.heartRate) {
                var last = 0.0
                // A strap reports every second. Every five is what a watch keeps.
                for b in beats where b.time - last >= 5 && b.time >= run.start.timeIntervalSince1970 && b.time <= end.timeIntervalSince1970 {
                    last = b.time
                    let at = Date(timeIntervalSince1970: b.time)
                    samples.append(HKQuantitySample(type: HKQuantityType(.heartRate), quantity: HKQuantity(unit: .beats, doubleValue: b.rate), start: at, end: at))
                }
            }
            if !samples.isEmpty { try await builder.addSamples(samples) }
            let events = run.pauses.flatMap { [HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: Date(timeIntervalSince1970: $0.start), duration: 0), metadata: nil), HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: Date(timeIntervalSince1970: $0.end), duration: 0), metadata: nil)] }
            if !events.isEmpty { try await builder.addWorkoutEvents(events) }
            if digest.up > 0 { try await builder.addMetadata([HKMetadataKeyElevationAscended: HKQuantity(unit: .meter(), doubleValue: digest.up)]) }
        } after: { [self] saved in
            guard !run.isIndoor, fixes.count > 1, may(HKSeriesType.workoutRoute()) else { return }
            let builder = HKWorkoutRouteBuilder(healthStore: store, device: nil)
            let places = fixes.filter { $0.accuracy >= 0 }.map { CLLocation(coordinate: .init(latitude: $0.latitude, longitude: $0.longitude), altitude: $0.altitude ?? 0, horizontalAccuracy: $0.accuracy, verticalAccuracy: $0.altitude == nil ? -1 : 5, timestamp: Date(timeIntervalSince1970: $0.time)) }
            for i in stride(from: 0, to: places.count, by: 1000) { try await builder.insertRouteData(Array(places[i..<min(places.count, i + 1000)])) }
            try await builder.finishRoute(with: saved, metadata: nil)
        }
    }

    func save(_ session: GymSession) async {
        guard isOn, saves, maySave, session.key == nil, let end = session.end, end > session.start else { return }
        let kind = HKWorkoutConfiguration()
        kind.activityType = .traditionalStrengthTraining
        kind.locationType = .indoor
        await keep(session.id, kind, from: session.start, to: end, effort: session.effort) { _ in } after: { _ in }
    }

    private func may(_ id: HKQuantityTypeIdentifier) -> Bool { may(HKQuantityType(id)) }
    private func may(_ type: HKSampleType) -> Bool { store.authorizationStatus(for: type) == .sharingAuthorized }

    /// A rating given or changed after the run or session was already saved there.
    func rate(_ id: UUID, _ effort: Double?) async {
        guard isOn, saves, may(.workoutEffortScore), let w = try? await saved(id) else { return }
        let mine = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.workoutEffortScore), predicate: NSCompoundPredicate(andPredicateWithSubpredicates: [HKQuery.predicateForWorkoutEffortSamplesRelated(workout: w, activity: nil), HKQuery.predicateForObjects(from: .default())]))], sortDescriptors: [])
        let old = (try? await mine.result(for: store)) ?? []
        if !old.isEmpty { try? await store.delete(old) }
        if let effort { await relate(effort, to: w) }
    }

    private func relate(_ effort: Double, to w: HKWorkout) async {
        let score = HKQuantitySample(type: HKQuantityType(.workoutEffortScore), quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: effort), start: w.startDate, end: w.endDate)
        _ = try? await store.relateWorkoutEffortSample(score, with: w, activity: nil)
    }

    /// The workout Chalk saved for a run or session, if it's there.
    private func saved(_ id: UUID) async throws -> HKWorkout? {
        try await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [id.uuidString]))], sortDescriptors: [], limit: 1).result(for: store).first
    }

    /// Nothing more to send for this one, such as when it was deleted before it got there.
    func forgive(_ id: String) { owed.remove(id) }

    /// What's being saved right now, so trying again can't save it twice.
    @ObservationIgnored private var busy: Set<UUID> = []

    private func keep(_ id: UUID, _ kind: HKWorkoutConfiguration, from start: Date, to end: Date, effort: Double?, fill: @escaping (HKWorkoutBuilder) async throws -> Void, after: @escaping (HKWorkout) async throws -> Void) async {
        guard busy.insert(id).inserted else { return }
        defer { busy.remove(id) }
        owed.insert(id.uuidString)
        if !UIApplication.shared.isProtectedDataAvailable { for await _ in NotificationCenter.default.notifications(named: UIApplication.protectedDataDidBecomeAvailableNotification).map({ _ in () }) { break } }
        do {
            if try await saved(id) == nil {
                let builder = HKWorkoutBuilder(healthStore: store, configuration: kind, device: .local())
                try await builder.beginCollection(at: start)
                try await fill(builder)
                try await builder.addMetadata([HKMetadataKeyExternalUUID: id.uuidString])
                try await builder.endCollection(at: end)
                guard let saved = try await builder.finishWorkout() else { return }
                try? await after(saved)
                if let effort, may(.workoutEffortScore) { await relate(effort, to: saved) }
            }
            owed.remove(id.uuidString)
        } catch {}
    }
}
