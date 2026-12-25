import ChalkCore
import SwiftUI

// Colors and number formats for the iPhone, the Watch and the Lock Screen.

extension Color {
    /// A color that follows light and dark mode. The Watch is always dark.
    init(_ light: UInt32, _ dark: UInt32) {
        #if os(iOS)
        self.init(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
        #else
        self.init(hex: dark)
        #endif
    }
    init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }

    /// Running is green, lifting is violet and heart rate is red, everywhere, and nothing else is.
    static let running = Color(0x0B6E46, 0x43D392)
    static let lifting = Color(0x6A42D6, 0xA98CFF)
    static let beating = Color(0xD92F45, 0xFF6472)
    static let page = Color(0xE8EDEA, 0x101513)
    static let card = Color(0xFFFFFF, 0x1A211E)
    /// Boxes inside a card.
    static let well = Color(0xF2F5F3, 0x262F2B)
    /// Text on top of a filled button.
    static let onFill = Color(0xFFFFFF, 0x08120D)
}

extension Zone {
    /// One red, from pale to deep, because harder is more of the same thing.
    var color: Color {
        switch self {
        case .light: Color(0xF6CDD1, 0x5A2B31)
        case .easy: Color(0xEFA3AB, 0x8A3A44)
        case .steady: Color(0xE57482, 0xBC4756)
        case .hard: Color(0xD23B50, 0xF05F70)
        case .allOut: Color(0x9A1430, 0xFFA3AC)
        }
    }
    var name: String {
        switch self {
        case .light: "Light"
        case .easy: "Easy"
        case .steady: "Steady"
        case .hard: "Hard"
        case .allOut: "All out"
        }
    }
}

enum Show {
    /// Kilometers and meters, or miles and feet. Follows the phone until you choose.
    static var metric: Bool {
        switch UserDefaults.standard.string(forKey: "units") {
        case "metric": true
        case "imperial": false
        default: Locale.current.measurementSystem == .metric
        }
    }
    /// Kilograms or pounds. This is its own choice, since plenty of places run in kilometers and lift in pounds.
    static var kilos: Bool {
        switch UserDefaults.standard.string(forKey: "weights") {
        case "kg": true
        case "lb": false
        default: !["US", "CA"].contains(Locale.current.region?.identifier ?? "")
        }
    }
    /// Meters in one kilometer or mile.
    static var unit: Double { metric ? 1000 : 1609.344 }
    static var unitName: String { metric ? "km" : "mi" }
    static var weightName: String { kilos ? "kg" : "lb" }
    static let pounds = 2.2046226218

    /// "8.42 km"
    static func distance(_ meters: Double, places: Int = 2) -> String { number(meters / unit, places) + " " + unitName }
    /// "8.4 km", or "124 km" once decimals stop mattering.
    static func far(_ meters: Double) -> String { distance(meters, places: meters / unit >= 100 ? 0 : 1) }
    /// Seconds for each meter, as "5:12 /km".
    /// A whole number with a real minus, and no "−0".
    static func signless(_ x: Double) -> String { let n = Int(x.rounded()); return n < 0 ? "−\(-n)" : "\(n)" }
    /// Meters up to a kilometer, for a lap or a stretch.
    static func short(_ meters: Double) -> String { metric && meters < 995 ? "\(Int(meters.rounded())) m" : distance(meters) }
    static func pace(_ perMeter: Double) -> String { paceOnly(perMeter) + " /" + unitName }
    static func paceOnly(_ perMeter: Double) -> String {
        let s = (perMeter * unit).rounded()
        return perMeter > 0 && s < 3600 ? String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) : "–:––"
    }
    /// A difference in pace, as "8 s/km".
    static func gap(_ perMeter: Double) -> String { perMeter * unit >= 59.5 ? "\(clock(perMeter * unit))\u{00A0}/\(unitName)" : "\(Int((perMeter * unit).rounded()))\u{00A0}s\u{2060}/\u{2060}\(unitName)" }
    static func height(_ meters: Double) -> String { metric ? "\(Int(meters.rounded()).formatted()) m" : "\(Int((meters * 3.28084).rounded()).formatted()) ft" }
    /// "1:02:33" or "24:08"
    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds).rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// "1 h 12 min", with the narrowest space that still is one
    static func span(_ seconds: TimeInterval) -> String {
        let m = Int((max(0, seconds) / 60).rounded())
        return m >= 60 ? "\(m / 60)\u{202F}h \(m % 60)\u{202F}min" : "\(m)\u{202F}min"
    }
    /// The same inside a sentence: "1 h 12 min"
    static func lasted(_ seconds: TimeInterval) -> String {
        let m = Int((max(0, seconds) / 60).rounded())
        return m >= 60 ? "\(m / 60)\u{00A0}h\(m % 60 == 0 ? "" : "\u{00A0}\(m % 60)\u{00A0}min")" : "\(m)\u{00A0}min"
    }
    static func rate(_ perMinute: Double) -> String { "\(Int(perMinute.rounded())) bpm" }

    /// "82.5 kg"
    static func weight(_ kilograms: Double) -> String { weightOnly(kilograms) + " " + weightName }
    static func weightOnly(_ kilograms: Double) -> String { (kilos ? kilograms : kilograms * pounds).formatted(.number.precision(.fractionLength(0...(kilos ? 2 : 1))).grouping(.never)) }
    /// Tonnes of lifting read better without the decimals.
    /// A month or a year of lifting comes to so much that the last digits say nothing: "101k lb".
    static func volume(_ kilograms: Double) -> String {
        let n = kilos ? kilograms : kilograms * pounds
        if n >= 999_500 { return "\((n / 1e6).formatted(.number.precision(.fractionLength(n < 9.95e6 ? 1 : 0))))M \(weightName)" }
        return "\(n >= 100_000 ? "\(Int((n / 1000).rounded()))k" : Int(n.rounded()).formatted()) \(weightName)"
    }
    /// An estimate doesn't deserve decimals.
    static func rounded(_ kilograms: Double) -> String { "\(Int((kilos ? kilograms : kilograms * pounds).rounded())) \(weightName)" }
    /// From what somebody typed or turned, back to kilograms.
    static func kilograms(_ shown: Double) -> Double { kilos ? shown : shown / pounds }
    /// The smallest step on a bar: 2.5 kg or 5 lb.
    static var step: Double { kilos ? 2.5 : 5 / pounds }
    /// A weight worked out from the other unit lands between plates, so it's moved to the nearest one you could load. Anything already round stays put.
    static func loadable(_ kilograms: Double) -> Double {
        let shown = kilos ? kilograms : kilograms * pounds, part = kilos ? 1.25 : 2.5
        return abs(shown * 2 - (shown * 2).rounded()) < 0.05 || (kilos && abs(shown * 4 - (shown * 4).rounded()) < 0.02) ? kilograms : self.kilograms((shown / part).rounded() * part)
    }
    /// Dumbbells go up by 2 kg or 5 lb, and your own weight doesn't go up at all.
    static func step(_ e: Exercise) -> Double { switch e.kind { case .eachHand: kilos ? 2 : 5 / pounds; case .bodyweight, .time: 0; default: step } }

    static func number(_ x: Double, _ places: Int) -> String { x.formatted(.number.precision(.fractionLength(places))) }
    static func count(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n.formatted()) \(n == 1 ? one : many ?? one + "s")" }
    /// "1st", "2nd" and so on.
    static func nth(_ n: Int) -> String { let f = NumberFormatter(); f.numberStyle = .ordinal; f.locale = Locale(identifier: "en_US"); return f.string(from: n as NSNumber) ?? "\(n)" }
    /// Sets come in halves for helpers.
    static func sets(_ n: Double) -> String { n.formatted(.number.precision(.fractionLength(0...1))) }

    static func time(_ date: Date, _ zone: TimeZone = .current) -> String { var s = Date.FormatStyle.dateTime.hour().minute(); s.timeZone = zone; return date.formatted(s) }
    static func day(_ date: Date, _ zone: TimeZone = .current) -> String {
        var c = Calendar.current
        c.timeZone = zone
        if c.isDateInToday(date) { return "Today" }
        if c.isDateInYesterday(date) { return "Yesterday" }
        var s = Date.FormatStyle.dateTime.weekday(.wide).month(.abbreviated).day()
        if !c.isDate(date, equalTo: .now, toGranularity: .year) { s = Date.FormatStyle.dateTime.month(.abbreviated).day().year() }
        s.timeZone = zone
        return date.formatted(s)
    }
}
