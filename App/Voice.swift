import AVFoundation
import ChalkCore
import UserNotifications
import UIKit

/// Says splits and workout steps out loud. Music dips while it talks and comes straight back.
@MainActor final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Voice()
    var isOn = true
    private let mouth = AVSpeechSynthesizer()

    override private init() { super.init(); mouth.delegate = self }

    func say(_ words: String) {
        guard isOn else { return }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? s.setActive(true)
        let u = AVSpeechUtterance(string: words)
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        mouth.speak(u)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in if !self.mouth.isSpeaking { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) } }
    }

    /// "5 minutes 12", the way somebody beside you would say it.
    nonisolated static func time(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded()), h = s / 3600, m = s / 60 % 60, r = s % 60
        let parts = [h > 0 ? "\(h) \(h == 1 ? "hour" : "hours")" : nil, m > 0 ? "\(m) \(m == 1 ? "minute" : "minutes")" : nil, r > 0 && h == 0 ? (m > 0 ? "\(r)" : "\(r) seconds") : nil]
        return parts.compactMap { $0 }.joined(separator: " ")
    }
}

extension Step {
    var spoken: String {
        let goal = switch self.goal {
        case .distance(let d): d < 1000 || !d.truncatingRemainder(dividingBy: 1000).isZero ? "\(Int(d)) meters" : "\(Int(d / 1000)) \(d == 1000 ? "kilometer" : "kilometers")"
        case .time(let t): Voice.time(t)
        case .open: "as long as you like"
        }
        let start = switch kind { case .warmUp: "Warm up"; case .work: "Go"; case .rest: "Recover"; case .coolDown: "Cool down" }
        return "\(start). \(goal)\(kind == .work ? pace.map { ", at \(Voice.time(($0.lowerBound + $0.upperBound) / 2 * Show.unit)) a \(Show.metric ? "kilometer" : "mile")" } ?? "" : "")."
    }
}

/// Messages while the app is out of sight: a rest that's over, or a recording that went quiet.
/// They're always set ahead of time, so they arrive even when iOS has closed the app.
@MainActor enum Notes {
    private static var center: UNUserNotificationCenter { .current() }

    static func ask() {
        guard !Rehearsal.on, UIApplication.shared.applicationState == .active else { return }
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func expect(minutes: Double) { send("quiet", "Is Chalk still recording?", "Nothing has come in for \(Int(minutes)) minutes. Open Chalk and it picks up where it stopped.", in: minutes * 60) }
    static func stopExpecting() { drop("quiet") }

    static func rest(over date: Date, next: String?, sound: Bool) {
        let wait = date.timeIntervalSinceNow
        if wait > 1 { send("rest", "Rest is over", next ?? "Time for the next set.", in: wait, sound: sound) }
    }
    static func dropRest() { drop("rest") }

    private static func send(_ id: String, _ title: String, _ body: String, in seconds: Double, sound: Bool = true) {
        let n = UNMutableNotificationContent()
        (n.title, n.body, n.sound) = (title, body, sound ? .default : nil)
        n.interruptionLevel = .active
        center.add(UNNotificationRequest(identifier: id, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)))
    }
    private static func drop(_ id: String) { center.removePendingNotificationRequests(withIdentifiers: [id]); center.removeDeliveredNotifications(withIdentifiers: [id]) }
}
