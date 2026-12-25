import AVFoundation
import ChalkCore

/// Says splits and steps into your headphones. It never talks out of the watch itself, and music on the watch dips while it does.
@MainActor final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    private let mouth = AVSpeechSynthesizer()

    override private init() { super.init(); mouth.delegate = self }

    func say(_ words: String) {
        guard PhoneLink.shared.setup.speaks else { return }
        // Asking what's connected goes to another part of watchOS, so it's done away from the screen.
        Task {
            let hears = await Aside.ask { () -> Bool in
                let s = AVAudioSession.sharedInstance(), ears: [AVAudioSession.Port] = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .headphones]
                guard s.currentRoute.outputs.contains(where: { ears.contains($0.portType) }) else { return false }
                try? s.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
                return (try? s.setActive(true)) != nil
            }
            if hears { mouth.speak(AVSpeechUtterance(string: words)) }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard !self.mouth.isSpeaking else { return }
            _ = await Aside.ask { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        }
    }

    /// "5 minutes 12", as somebody beside you would say it.
    nonisolated static func time(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded()), h = s / 3600, m = s / 60 % 60, r = s % 60
        let parts = [h > 0 ? Show.count(h, "hour") : nil, m > 0 ? Show.count(m, "minute") : nil, r > 0 && h == 0 ? (m > 0 ? "\(r)" : Show.count(r, "second")) : nil]
        return parts.compactMap { $0 }.joined(separator: " ")
    }
}
