import ChalkCore

// The words for everything you can put on the watch, the same on the phone where you choose them.

extension Field {
    /// What it's called where you choose it.
    var name: String {
        switch self {
        case .distance: "Distance"
        case .time: "Time"
        case .movingTime: "Moving time"
        case .dayTime: "Time of day"
        case .battery: "Watch battery"
        case .pace: "Pace now"
        case .averagePace: "Average pace"
        case .rollingPace: Show.metric ? "Pace, last km" : "Pace, last mile"
        case .flatPace: "Flat pace now"
        case .averageFlatPace: "Average flat pace"
        case .rate: "Heart rate"
        case .averageRate: "Average heart rate"
        case .highestRate: "Highest heart rate"
        case .zone: "Zone"
        case .zoneTime: "Time in this zone"
        case .share: "Share of your highest"
        case .lapPace: "Lap pace"
        case .lapTime: "Lap time"
        case .lapDistance: "Lap distance"
        case .lapRate: "Lap heart rate"
        case .lapBefore: "Last lap’s pace"
        case .splitPace: "Split pace"
        case .splitTime: "Split time"
        case .cadence: "Cadence"
        case .averageCadence: "Average cadence"
        case .stride: "Stride"
        case .power: "Power"
        case .averagePower: "Average power"
        case .contact: "Ground contact"
        case .bounce: "Bounce"
        case .climb: "Climb"
        case .height: "Height"
        case .slope: "Slope"
        case .climbRate: "Climb an hour"
        case .energy: "Active calories"
        case .load: "Load"
        case .lead: "Ahead or behind"
        case .left: "Distance to go"
        case .finish: "Likely finish"
        case .home: "Back to the start"
        }
    }

    /// Two short lines beside the number.
    var label: String {
        switch self {
        case .distance: "Distance"
        case .time: "Time"
        case .movingTime: "Moving\ntime"
        case .dayTime: "Time\nof day"
        case .battery: "Watch\nbattery"
        case .pace: "Pace"
        case .averagePace: "Average\npace"
        case .rollingPace: Show.metric ? "Last km" : "Last mile"
        case .flatPace: "Flat\npace"
        case .averageFlatPace: "Flat\naverage"
        case .rate: "Heart\nrate"
        case .averageRate: "Average\nheart"
        case .highestRate: "Highest\nheart"
        case .zone: "Zone"
        case .zoneTime: "In this\nzone"
        case .share: "Of your\nhighest"
        case .lapPace: "Lap\npace"
        case .lapTime: "Lap\ntime"
        case .lapDistance: "Lap"
        case .lapRate: "Lap\nheart"
        case .lapBefore: "Last\nlap"
        case .splitPace: "Split\npace"
        case .splitTime: "Split\ntime"
        case .cadence: "Cadence"
        case .averageCadence: "Average\ncadence"
        case .stride: "Stride"
        case .power: "Power"
        case .averagePower: "Average\npower"
        case .contact: "Contact"
        case .bounce: "Bounce"
        case .climb: "Climb"
        case .height: "Height"
        case .slope: "Slope"
        case .climbRate: "Climb\nan hour"
        case .energy: "Active"
        case .load: "Load"
        case .lead: "Ahead"
        case .left: "To go"
        case .finish: "Likely\nfinish"
        case .home: "To the\nstart"
        }
    }
}

extension Field.Group {
    var name: String {
        switch self {
        case .basics: "Basics"
        case .pace: "Pace"
        case .heart: "Heart rate"
        case .laps: "Laps and splits"
        case .form: "How you run"
        case .hills: "Hills"
        case .effort: "Effort"
        case .ahead: "Goals and the way back"
        }
    }
    var fields: [Field] { Field.allCases.filter { $0.group == self } }
}

extension Screen {
    var name: String { kind == .numbers ? fields.prefix(2).map(\.name).joined(separator: ", ") : kind.name }
}

extension Screen.Kind {
    var name: String {
        switch self {
        case .numbers: "Numbers"
        case .heart: "Heart rate zones"
        case .laps: "Laps"
        case .splits: "Splits"
        case .hills: "Hills"
        case .map: "Map"
        }
    }
    var symbol: String {
        switch self {
        case .numbers: "number"
        case .heart: "heart.fill"
        case .laps: "flag.fill"
        case .splits: "chart.bar.fill"
        case .hills: "mountain.2.fill"
        case .map: "map.fill"
        }
    }
}

extension Zone {
    /// Heartbeats a minute from its bottom to its top.
    func range(_ highest: Double) -> ClosedRange<Double> {
        let top = self == .allOut ? highest : Zone.allCases[rawValue + 1].floor * highest
        return (floor * highest).rounded()...top.rounded()
    }
}

extension Alerts {
    /// Ten seconds either side of a pace for a kilometer or a mile.
    static func around(_ seconds: Double, _ unit: Double) -> ClosedRange<Double> { ((seconds - 10) / unit)...((seconds + 10) / unit) }
}

extension Setup.Touch {
    var name: String {
        switch self {
        case .lap: "New lap"
        case .pause: "Pause"
        case .page: "Next page"
        case .nothing: "Nothing"
        }
    }
}
