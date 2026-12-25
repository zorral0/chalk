import AppIntents

/// What the buttons on the Lock Screen can do in a gym session. The app says how when it opens.
enum GymDoor {
    enum Act: Sendable { case tick, rest(Double), skip }
    @MainActor static var act: (@MainActor (Act) async -> Void)?
}

/// These run inside the app, also when it isn't on screen.
struct TickNextSet: LiveActivityIntent {
    static let title: LocalizedStringResource = "Tick the Next Set"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await GymDoor.act?(.tick); return .result() }
}

struct ChangeRest: LiveActivityIntent {
    static let title: LocalizedStringResource = "Rest Longer or Shorter"
    static let isDiscoverable = false
    @Parameter(title: "Seconds") var seconds: Double
    init() { seconds = 15 }
    init(_ s: Double) { seconds = s }
    func perform() async throws -> some IntentResult { await GymDoor.act?(.rest(seconds)); return .result() }
}

struct SkipRest: LiveActivityIntent {
    static let title: LocalizedStringResource = "Skip the Rest"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await GymDoor.act?(.skip); return .result() }
}
