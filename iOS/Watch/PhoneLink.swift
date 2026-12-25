import ChalkCore
import Foundation
import WatchConnectivity

/// The watch's end of the link. It sends finished recordings and keeps each one here until the phone says it has saved it, and it remembers what the phone last said.
@MainActor @Observable final class PhoneLink: NSObject {
    static let shared = PhoneLink()

    private(set) var news: WatchNews
    /// How runs behave. The newest change counts, whether it was made here or on the phone.
    private(set) var setup: Setup
    /// How many recordings the phone doesn't have yet.
    private(set) var waiting = 0

    /// What the phone last said, and what you've lifted here since.
    private(set) var fresh = WatchNews()

    @ObservationIgnored private var sent: [UUID: Date] = [:]
    @ObservationIgnored private var working = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var retry: Task<Void, Never>?
    private static let kept = URL.documentsDirectory.appending(path: "news")

    override private init() {
        let kept = (try? Wire.unpack(WatchNews.self, Data(contentsOf: Self.kept))) ?? WatchNews()
        (news, setup) = (kept, Self.load() ?? kept.setup ?? Setup())
        fresh = kept
        super.init()
        useUnits()
    }

    func start() {
        count()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Sends whatever hasn't gone yet. It's safe to ask again and again.
    func send() {
        count()
        again = true
        guard !working else { return }
        working = true
        Task {
            while again { again = false; await deliver() }
            working = false
        }
    }

    /// watchOS woke the app because the phone has something for it.
    func takeIn() async {
        if WCSession.default.activationState != .activated { start() }
        for _ in 0..<20 where WCSession.default.activationState != .activated || WCSession.default.hasContentPending { try? await Task.sleep(for: .milliseconds(500)) }
    }

    // MARK: Inside

    private func deliver() async {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let onTheWay = Set(session.outstandingFileTransfers.compactMap { $0.file.metadata?[Wire.id] as? String })
        // Once it has arrived the phone usually answers within seconds. If it doesn't, the answer or the file got lost.
        for r in Recording.all() where r.about.isFinished && !onTheWay.contains(r.id.uuidString) && (sent[r.id]?.timeIntervalSinceNow ?? -.infinity) < -15 * 60 {
            let about = r.about
            guard let file = await Task.detached(operation: { try? r.packed(about) }).value else { continue }
            sent[r.id] = .now
            session.transferFile(file, metadata: [Wire.id: r.id.uuidString])
        }
        retry?.cancel()
        guard waiting > 0 else { return }
        retry = Task { try? await Task.sleep(for: .seconds(120)); if !Task.isCancelled { send() } }
    }

    private func count() {
        let mine = Recording.all().filter(\.about.isFinished)
        waiting = mine.count
        var new = news
        for s in mine.compactMap(\.about.session).sorted(by: { $0.start < $1.start }) { new.take(s) }
        if new != fresh { fresh = new }
    }

    private func letGo(_ id: UUID) {
        try? FileManager.default.removeItem(at: Recording.folder.appending(path: id.uuidString))
        sent[id] = nil
        count()
    }

    private func hear(_ data: Data) {
        guard let new = try? Wire.unpack(WatchNews.self, data) else { return }
        try? data.write(to: Self.kept, options: .atomic)
        guard new != news else { return }
        news = new
        count()
        if let theirs = new.setup, theirs.changed > setup.changed { setup = theirs; Self.keep(theirs) }
        useUnits()
    }

    /// Changes how runs behave, and tells the phone.
    func change(_ change: (inout Setup) -> Void) {
        var new = setup
        change(&new)
        guard new != setup else { return }
        new.changed = .now
        setup = new
        Self.keep(new)
        guard WCSession.default.activationState == .activated, let data = try? Wire.pack(new) else { return }
        // Only the last change matters, so ones still waiting to go are dropped.
        for old in WCSession.default.outstandingUserInfoTransfers where old.userInfo[Wire.setup] != nil { old.cancel() }
        WCSession.default.transferUserInfo([Wire.setup: data])
    }

    private static let setupFile = URL.documentsDirectory.appending(path: "setup.json")
    private static func load() -> Setup? { (try? Data(contentsOf: setupFile)).flatMap { try? JSONDecoder().decode(Setup.self, from: $0) } }
    private static func keep(_ setup: Setup) { try? JSONEncoder().encode(setup).write(to: setupFile, options: .atomic) }

    private func useUnits() { if let metric = news.metric { UserDefaults.standard.set(metric ? "metric" : "imperial", forKey: "units") }; if let kilos = news.kilos { UserDefaults.standard.set(kilos ? "kg" : "lb", forKey: "weights") } }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let data = session.receivedApplicationContext[Wire.news] as? Data
        Task { @MainActor in
            if let data { self.hear(data) }
            self.send()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let data = context[Wire.news] as? Data else { return }
        Task { @MainActor in self.hear(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo info: [String: Any]) {
        guard let id = (info[Wire.saved] as? String).flatMap(UUID.init) else { return }
        Task { @MainActor in self.letGo(id) }
    }

    nonisolated func session(_ session: WCSession, didFinish transfer: WCSessionFileTransfer, error: Error?) {
        guard error != nil, let id = (transfer.file.metadata?[Wire.id] as? String).flatMap(UUID.init) else { return }
        // It didn't arrive, so it goes again with the next try instead of waiting for an answer that won't come.
        Task { @MainActor in self.sent[id] = nil }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) { if session.isReachable { Task { @MainActor in self.send() } } }
}
