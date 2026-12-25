import ChalkCore
import Foundation
import WatchConnectivity

/// The phone's end of the link. It takes in what was recorded on the watch, tells the watch once each one is safely saved, and sends the watch your routines and plan.
@MainActor @Observable final class WatchInbox: NSObject {
    static let shared = WatchInbox()

    /// Each saves one thing and throws if it couldn't. It's asked again later when it throws, and the watch keeps its own copy until it doesn't.
    @ObservationIgnored var onRun: ((Run, [Fix], [Beat]) async throws -> Void)? { didSet { look() } }
    /// The watch changed how runs behave. Answers whether that was taken in, and it's asked again later if it wasn't.
    @ObservationIgnored var onSetup: ((Setup) -> Bool)? { didSet { look() } }
    @ObservationIgnored var onSession: ((GymSession) async throws -> Void)? { didSet { look() } }

    /// Whether there's a watch with Chalk on it.
    private(set) var hasWatch = false
    /// Whether there's a watch at all.
    private(set) var isPaired = false
    /// How many are here but couldn't be saved yet.
    private(set) var waiting = 0

    @ObservationIgnored private var news: WatchNews?
    @ObservationIgnored private var working = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var retry: Task<Void, Never>?
    nonisolated private static let folder = URL.documentsDirectory.appending(path: "FromWatch")
    private static let known = "savedFromWatch"
    nonisolated private static let setup = "setupFromWatch"

    /// Call it as the app launches, before there's anything on screen, since iOS also opens the app in the background to hand over a file.
    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Only the newest one counts, and the watch gets it the next time it's awake.
    func send(_ news: WatchNews) {
        self.news = news
        tell()
    }

    /// Tries again to save whatever is waiting. It does this by itself too.
    func look() {
        again = true
        guard !working else { return }
        working = true
        Task {
            while again { again = false; await empty() }
            working = false
        }
    }

    // MARK: Inside

    private func tell() {
        let session = WCSession.default
        guard let news, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled, let data = try? Wire.pack(news) else { return }
        try? session.updateApplicationContext([Wire.news: data])
    }

    private func empty() async {
        if let data = UserDefaults.standard.data(forKey: Self.setup), let onSetup {
            if (try? Wire.unpack(Setup.self, data)).map(onSetup) ?? true { UserDefaults.standard.removeObject(forKey: Self.setup) }
        }
        guard let onRun, let onSession else { return }
        var failed = 0
        for file in (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [] {
            guard let parcel = await Task.detached(operation: { try? Wire.unpack(WatchParcel.self, Data(contentsOf: file)) }).value else {
                // Damaged on the way. The watch still has it and sends it again.
                try? FileManager.default.removeItem(at: file)
                continue
            }
            // It comes twice when the watch never heard that the first one was saved. Saving it again would undo what you've changed since, or bring back what you deleted.
            if !seen.contains(parcel.id) {
                do {
                    switch parcel {
                    case .run(let run, let fixes, let beats): try await onRun(run, fixes, beats)
                    case .session(let session): try await onSession(session)
                    }
                    seen.append(parcel.id)
                } catch { failed += 1; continue }
            }
            try? FileManager.default.removeItem(at: file)
            WCSession.default.transferUserInfo([Wire.saved: parcel.id.uuidString])
        }
        waiting = failed
        retry?.cancel()
        guard failed > 0 else { return }
        retry = Task { try? await Task.sleep(for: .seconds(60)); if !Task.isCancelled { look() } }
    }

    private var seen: [UUID] {
        get { (UserDefaults.standard.stringArray(forKey: Self.known) ?? []).compactMap(UUID.init) }
        set { UserDefaults.standard.set(newValue.suffix(1000).map(\.uuidString), forKey: Self.known) }
    }

    private func changed() {
        isPaired = WCSession.default.activationState == .activated && WCSession.default.isPaired
        hasWatch = WCSession.default.activationState == .activated && WCSession.default.isPaired && WCSession.default.isWatchAppInstalled
        tell()
        look()
    }
}

extension WatchInbox: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // iOS deletes the file as soon as this returns, so it's moved first and read after.
        let name = (file.metadata?[Wire.id] as? String).flatMap(UUID.init) ?? UUID()
        let place = Self.folder.appending(path: name.uuidString)
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: place)
        try? FileManager.default.moveItem(at: file.fileURL, to: place)
        Task { @MainActor in self.look() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo info: [String: Any]) {
        guard let data = info[Wire.setup] as? Data else { return }
        // The app may only just be waking up in the background, so it's put aside first.
        UserDefaults.standard.set(data, forKey: Self.setup)
        Task { @MainActor in self.look() }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) { Task { @MainActor in self.changed() } }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { Task { @MainActor in self.changed() } }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    /// Happens when somebody switches to another watch.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
