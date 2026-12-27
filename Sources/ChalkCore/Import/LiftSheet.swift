import Foundation

/// Gym sessions as a spreadsheet, one row for each set. Reads what Hevy, Strong and Chalk write, and writes its own.
public enum LiftSheet {
    private static let names: [String: [String]] = [
        "name": ["title", "workout name", "session"], "start": ["start_time", "date", "start"], "end": ["end_time", "end"], "length": ["duration", "workout duration", "duration (sec)", "workout duration (sec)"],
        "note": ["description", "workout notes", "session note"], "exercise": ["exercise_title", "exercise name", "exercise"], "group": ["superset_id", "together"], "aside": ["exercise_notes", "notes", "note"],
        "index": ["set_index", "set order", "set"], "kind": ["set_type", "kind"], "kg": ["weight_kg", "weight (kg)", "kg"], "lb": ["weight_lbs", "weight (lbs)", "weight (lb)", "lb"], "weight": ["weight"], "unit": ["weight unit"],
        "reps": ["reps"], "km": ["distance_km"], "mi": ["distance_miles"], "m": ["distance (meters)", "meters"], "distance": ["distance"], "far": ["distance unit"], "seconds": ["duration_seconds", "seconds", "seconds held"], "rpe": ["rpe"], "left": ["reps left"],
    ]

    private static func columns(_ row: [String]) -> [String: Int]? {
        let heads = row.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        var out: [String: Int] = [:]
        for (k, all) in names { if let i = all.lazy.compactMap({ heads.firstIndex(of: $0) }).first { out[k] = i } }
        return out["exercise"] != nil && out["start"] != nil && out["reps"] != nil ? out : nil
    }

    static func isOne(_ data: Data) -> Bool {
        var sheet = CSV(data.prefix(8192))
        return sheet.next().flatMap(columns) != nil
    }

    /// - Parameter metric: for sheets that give weights without saying in what, as Strong's do.
    static func read(_ data: Data, metric: Bool) throws -> [Import.Item] {
        var sheet = CSV(data)
        guard let head = sheet.next(), let at = columns(head) else { throw Import.Problem.unknown }
        struct Open { var session: GymSession; var last: Date }
        var all: [String: Open] = [:], order: [String] = []
        while let row = sheet.next() {
            func s(_ k: String) -> String { at[k].flatMap { row.indices.contains($0) ? row[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil } ?? "" }
            func n(_ k: String) -> Double? { Double(s(k).replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
            let title = s("exercise"), index = s("index").lowercased()
            guard !title.isEmpty, !index.contains("rest"), index != "note", let start = date(s("start")) else { continue }
            let name = s("name").isEmpty ? "Workout" : s("name"), key = "lifts:\(Int(start.timeIntervalSince1970)):\(name)"
            if all[key] == nil {
                let end = date(s("end")) ?? length(s("length")).map { start.addingTimeInterval($0) }
                all[key] = Open(session: GymSession(id: Import.id(for: key), name: name, start: start, end: end.flatMap { $0 > start && $0 < start.addingTimeInterval(86_400) ? $0 : nil }, note: s("note").replacingOccurrences(of: "\\n", with: "\n"), key: key), last: start)
                order.append(key)
            }
            let unit = s("unit").lowercased(), inKilos = unit.isEmpty ? metric : unit.hasPrefix("k")
            let kg = n("kg") ?? n("lb").map { $0 / GymPlace.pounds } ?? n("weight").map { inKilos ? $0 : $0 / GymPlace.pounds } ?? 0
            let far = s("far").lowercased(), meters = n("m") ?? n("km").map { $0 * 1000 } ?? n("mi").map { $0 * 1609.344 } ?? n("distance").map { $0 * (far == "m" ? 1 : far.hasPrefix("mi") || (far.isEmpty && !metric) ? 1609.344 : 1000) }
            let reps = Int(min(1000, n("reps") ?? 0)), seconds = n("seconds").flatMap { $0 > 0 ? min(86_400, $0) : nil }, went = meters.flatMap { $0 > 0 ? min(100_000, $0) : nil }
            guard reps > 0 || seconds != nil || went != nil else { continue }
            let e = exercise(title, reps: reps, seconds: seconds, meters: went, kilograms: kg)
            let word = s("kind").lowercased()
            let kind: Lift.Kind = word.hasPrefix("warm") || index == "w" ? .warmUp : word.hasPrefix("drop") || index == "d" ? .drop : word.hasPrefix("fail") || index == "f" ? .failed : .working
            // RPE counts down from ten: eight means two were left.
            let left = n("left").map { Int($0) } ?? n("rpe").flatMap { $0 >= 5 && $0 <= 10 ? Int((10 - $0).rounded()) : nil }
            // Nobody writes down when each set was done, so they go one after the other from the start.
            all[key]!.last += 60
            let lift = Lift(kind: kind, kilograms: min(2000, kg), reps: max(reps, seconds != nil || went != nil ? 1 : 0), seconds: e.kind == .time ? seconds : nil, meters: e.kind == .distance ? went : nil, left: left, done: all[key]!.last)
            let group = Int(s("group")).map { $0 + 1 }
            if let i = all[key]!.session.blocks.lastIndex(where: { $0.exercise.id == e.id }) { all[key]!.session.blocks[i].lifts.append(lift) } else { all[key]!.session.blocks.append(Block(exercise: e, lifts: [lift], note: s("aside"), group: group)) }
        }
        let out = order.compactMap { all[$0] }.filter { !$0.session.blocks.isEmpty }.map { o -> Import.Item in
            var g = o.session
            // Without an end, about as long as its sets take.
            if g.end == nil { g.end = max(o.last, g.start.addingTimeInterval(Double(g.sets) * 150)) }
            return .gym(BroughtSession(session: g, key: g.key ?? "", note: g.note, beats: [], problem: nil))
        }
        guard !out.isEmpty else { throw Import.Problem.nothingInIt }
        return out
    }

    // MARK: Which exercise it is

    private static let gears: [String: Gear] = ["barbell": .barbell, "dumbbell": .dumbbell, "machine": .machine, "cable": .cable, "smith machine": .smith, "kettlebell": .kettlebell, "band": .band, "plate": .plate, "trap bar": .trapBar, "ez bar": .ezBar, "bodyweight": .none, "assisted": .machine, "weighted": .none, "suspension": .other, "plate loaded": .machine]
    /// Common names that share too few words with ours. By what's left once the equipment is taken off.
    private static let also: [String: String] = [
        "squat|barbell": "squat", "full squat|barbell": "squat", "squat|dumbbell": "goblet-squat", "squat|smith": "smith-squat", "deadlift|barbell": "deadlift", "deadlift|trapBar": "trap-bar-deadlift", "bench press|barbell": "bench-press", "bench press|dumbbell": "dumbbell-bench", "bench press|smith": "smith-bench",
        "incline bench press|barbell": "incline-bench", "incline bench press|dumbbell": "incline-dumbbell", "incline bench press|smith": "smith-incline", "incline chest press|machine": "incline-machine-press", "chest press|machine": "chest-press", "chest fly|machine": "pec-deck", "butterfly|": "pec-deck", "chest fly|dumbbell": "dumbbell-fly", "cable fly crossovers|": "cable-fly", "chest fly|cable": "cable-fly", "cable crossover|": "cable-fly", "chest dip|": "dip", "triceps dip|": "dip", "chest dip|none": "dip", "triceps dip|none": "dip",
        "overhead press|barbell": "overhead-press", "strict military press|barbell": "overhead-press", "shoulder press|dumbbell": "dumbbell-shoulder", "overhead press|dumbbell": "dumbbell-shoulder", "seated overhead press|barbell": "seated-barbell-press", "seated overhead press|dumbbell": "dumbbell-shoulder", "seated shoulder press|machine": "shoulder-press-machine", "shoulder press|machine": "shoulder-press-machine", "lateral raise|dumbbell": "lateral-raise", "lateral raise|cable": "cable-lateral-raise", "lateral raise|machine": "machine-lateral-raise", "rear delt reverse fly|dumbbell": "rear-delt-fly", "reverse fly|dumbbell": "rear-delt-fly", "rear delt reverse fly|machine": "reverse-pec-deck", "reverse fly|machine": "reverse-pec-deck", "face pull|cable": "face-pull",
        "bent over row|barbell": "barbell-row", "bent over row|dumbbell": "dumbbell-row", "bent over one arm row|dumbbell": "dumbbell-row", "row|dumbbell": "dumbbell-row", "seated cable row - v grip|cable": "cable-row", "seated cable row|": "cable-row", "seated row|cable": "cable-row", "seated row|machine": "machine-row", "iso-lateral row|machine": "machine-row", "t bar row|": "t-bar-row", "lat pulldown|cable": "lat-pulldown", "lat pulldown|machine": "lat-pulldown", "lat pulldown - close grip|cable": "close-pulldown", "straight arm lat pulldown|cable": "straight-arm-pulldown", "pull up|": "pull-up", "pull up|none": "pull-up", "chin up|": "chin-up", "chin up|none": "chin-up", "pull up|machine": "assisted-pull-up", "shrug|barbell": "shrug", "shrug|dumbbell": "dumbbell-shrug", "back extension|": "back-extension",
        "bicep curl|barbell": "barbell-curl", "bicep curl|dumbbell": "dumbbell-curl", "bicep curl|cable": "cable-curl", "bicep curl|machine": "machine-curl", "ez bar biceps curl|": "ez-curl", "hammer curl|dumbbell": "hammer-curl", "seated incline curl|dumbbell": "incline-curl", "incline curl|dumbbell": "incline-curl", "preacher curl|barbell": "preacher-curl", "preacher curl|machine": "machine-curl", "triceps pushdown|": "triceps-pushdown", "triceps pushdown|cable": "triceps-pushdown", "triceps rope pushdown|": "rope-pushdown", "triceps extension|cable": "cable-overhead-extension", "triceps extension|dumbbell": "overhead-extension", "skullcrusher|barbell": "skull-crusher", "bench press - close grip|barbell": "close-grip-bench",
        "leg press|": "leg-press", "leg press|machine": "leg-press", "hack squat|machine": "hack-squat", "leg extension|machine": "leg-extension", "lying leg curl|machine": "leg-curl", "seated leg curl|machine": "seated-leg-curl", "romanian deadlift|barbell": "romanian-deadlift", "romanian deadlift|dumbbell": "dumbbell-rdl", "straight leg deadlift|barbell": "stiff-leg-deadlift", "bulgarian split squat|dumbbell": "split-squat", "bulgarian split squat|": "split-squat", "lunge|dumbbell": "lunge", "lunge|barbell": "barbell-lunge", "hip thrust|barbell": "hip-thrust", "hip thrust|machine": "machine-hip-thrust", "hip abductor|machine": "hip-abduction", "hip adductor|machine": "hip-adduction", "standing calf raise|machine": "calf-raise", "standing calf raise|": "calf-raise", "seated calf raise|": "seated-calf-raise", "seated calf raise|machine": "seated-calf-raise", "calf press|machine": "leg-press-calf",
        "cable crunch|": "cable-crunch", "hanging leg raise|": "hanging-leg-raise", "crunch|machine": "crunch-machine", "russian twist|": "russian-twist", "farmers walk|": "farmer-carry", "push up|": "push-up", "push up|none": "push-up",
    ]
    private static let byName: [String: Exercise] = Dictionary(Exercise.known.map { (plain($0.name), $0) }, uniquingKeysWith: { a, _ in a })
    private static func plain(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "-", with: " ").split(separator: " ").joined(separator: " ") }

    /// One of ours when it's surely the same, otherwise a new one under its own name. A wrong guess would mix up two lifts' records for good.
    static func exercise(_ title: String, reps: Int, seconds: Double?, meters: Double?, kilograms: Double) -> Exercise {
        var bare = title, gear: Gear?
        if let open = title.lastIndex(of: "("), title.hasSuffix(")") {
            let inside = title[title.index(after: open)...].dropLast().lowercased()
            if let g = gears[inside] { gear = g; bare = String(title[..<open]).trimmingCharacters(in: .whitespaces) }
        }
        let low = bare.lowercased(), found = also["\(low)|\(gear?.rawValue ?? "")"].flatMap { Exercise.byID[$0] } ?? byName[plain(title)] ?? byName[plain("\(gear?.name ?? "") \(bare)")] ?? byName[plain(bare)].flatMap { e in gear == nil || e.equipment == gear || (gear == Gear.none && e.kind == .bodyweight) ? e : nil }
        // Something held for time here but counted there is another way to do it.
        if let found, (found.kind == .time) == (seconds != nil && reps == 0), (found.kind == .distance) == (meters != nil && reps == 0) { return found }
        let kind: Exercise.Kind = reps == 0 && meters != nil ? .distance : reps == 0 && seconds != nil ? .time : gear == Gear.none || (kilograms == 0 && gear == nil) ? .bodyweight : title.lowercased().contains("assisted") ? .assisted : gear == .dumbbell ? .eachHand : .weight
        let like = byName[plain(bare)]
        return Exercise(id: "brought-\(plain(title).replacingOccurrences(of: " ", with: "-"))", name: title, kind: kind, gear: gear ?? .other, main: like?.main ?? guess(low), helpers: like?.helpers ?? [])
    }

    private static func guess(_ s: String) -> [Muscle] {
        let all: [([String], [Muscle])] = [(["calf"], [.calves]), (["leg curl", "hamstring"], [.hamstrings]), (["leg extension", "quad"], [.quads]), (["squat", "lunge", "leg press", "step"], [.quads, .glutes]), (["deadlift", "good morning"], [.glutes, .hamstrings]), (["glute", "hip", "kickback"], [.glutes]),
                                           (["tricep", "pushdown", "skull"], [.triceps]), (["curl", "bicep"], [.biceps]), (["wrist", "grip"], [.forearms]), (["pulldown", "pull up", "pullup", "chin", "lat "], [.lats]), (["row", "shrug", "trap"], [.upperBack]), (["shoulder", "delt", "lateral", "overhead", "press up"], [.shoulders]),
                                           (["bench", "chest", "fly", "push up", "pec"], [.chest]), (["crunch", "plank", "ab ", "abs", "sit up", "twist", "leg raise", "core"], [.abs]), (["back"], [.lowerBack])]
        return all.first { $0.0.contains { s.contains($0) } }?.1 ?? []
    }

    // MARK: Times

    private static let shapes = ["d MMM yyyy, HH:mm", "MMM d, yyyy, h:mm a", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd HH:mm", "yyyy-MM-dd h:mm:ss a"].map { f in
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = f
        return d
    }
    private static func date(_ s: String) -> Date? { s.isEmpty ? nil : shapes.lazy.compactMap { $0.date(from: s) }.first }

    /// "1h 5m", "45m", "3900" or "1:05:00".
    static func length(_ s: String) -> TimeInterval? {
        if let n = Double(s) { return n }
        if s.contains(":") { return s.split(separator: ":").reduce(0.0) { $0! * 60 + (Double($1) ?? 0) } }
        var sum = 0.0, n = ""
        for c in s.lowercased() {
            if c.isNumber { n.append(c) } else if let x = Double(n) { sum += x * (c == "h" ? 3600 : c == "m" ? 60 : c == "s" ? 1 : 0); if "hms".contains(c) { n = "" } }
        }
        return sum > 0 ? sum : nil
    }

    // MARK: Writing

    public static func write(_ sessions: [GymSession]) -> String {
        func q(_ s: String) -> String {
            // A spreadsheet would run a cell that starts like this.
            let s = s.first.map { "=+-@".contains($0) } == true ? "'" + s : s
            return s.contains { ",\"\n\r;".contains($0) } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        func n(_ x: Double) -> String { x == x.rounded() ? "\(Int(x))" : String(format: "%.2f", x) }
        let f = shapes[2]
        var out = ["Session,Start,End,Exercise,Set,Kind,Weight (kg),Weight (lb),Reps,Seconds held,Meters,Reps left,Together,Note,Session note"]
        for s in sessions.sorted(by: { $0.start < $1.start }) {
            for b in s.blocks {
                for (i, l) in b.lifts.enumerated() where l.done != nil {
                    let kind = switch l.kind { case .warmUp: "warm-up"; case .working: "set"; case .failed: "failure"; case .drop: "drop" }
                    let end = s.end.map(f.string) ?? ""
                    let reps = l.seconds == nil && l.meters == nil ? "\(l.reps)" : "0"
                    let seconds = l.seconds.map(n) ?? ""
                    let meters = l.meters.map(n) ?? ""
                    let left = l.left.map(String.init) ?? ""
                    let group = b.group.map(String.init) ?? ""
                    let blockNote = i == 0 ? q(b.note) : ""
                    let cols: [String] = [
                        q(s.name), f.string(from: s.start), end, q(b.exercise.name), "\(i + 1)", kind,
                        n(l.kilograms), n(l.kilograms * GymPlace.pounds), reps, seconds, meters, left, group, blockNote, q(s.note),
                    ]
                    out.append(cols.joined(separator: ","))
                }
            }
        }
        return out.joined(separator: "\n") + "\n"
    }
}
