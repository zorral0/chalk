import WatchKit

/// Taps on the wrist. Each means one thing, so you can tell them apart without looking.
@MainActor enum Buzz {
    /// Something begins, or it's time to go hard.
    case go
    /// Time to ease off.
    case ease
    case stop
    /// One of the last three seconds.
    case tick
    case lap
    /// Your heart rate or pace is out of the range you set, or it's time to drink.
    case alert
    /// A kilometer or a mile.
    case split
    /// The rest is over.
    case rested
    case done

    func play() {
        let kind: WKHapticType = switch self {
        case .go: .start
        case .ease: .directionDown
        case .stop: .stop
        case .tick: .directionUp
        case .lap: .click
        case .alert: .retry
        case .split, .rested: .notification
        case .done: .success
        }
        WKInterfaceDevice.current().play(kind)
        // Easy to miss between sets, so it comes twice. A lap is two quick ones, like the taps that made it.
        if self == .rested || self == .lap { Task { try? await Task.sleep(for: .seconds(self == .lap ? 0.15 : 1)); WKInterfaceDevice.current().play(kind) } }
    }
}
