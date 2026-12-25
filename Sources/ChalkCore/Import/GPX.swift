import Foundation

/// GPX, which nearly everything can read and write.
public enum GPX {
    static func read(_ data: Data) throws -> [Recording] {
        let r = Reader(), whole = try r.walk(data)
        guard !r.out.isEmpty else { throw r.sawPlaces ? Import.Problem.noTimes : whole ? .nothingInIt : .damaged }
        return r.out.map { var r = $0; if !whole { r.problem = .cutShort }; return r }
    }

    private final class Reader: Tags {
        var out: [Recording] = []
        var sawPlaces = false
        private var now = Recording()
        private var fileName: String?
        private var fix: Fix?, rate: Double?, hasTime = false, count = 0
        private var inTrack = false
        /// When the last stretch ended, until the next one says how long the pause was.
        private var stoppedAt: TimeInterval?

        override func open(_ tag: String, _ a: [String: String]) {
            switch tag {
            case "trk": (now, inTrack, stoppedAt) = (Recording(), true, nil)
            case "trkseg":
                // A new stretch starts where the recording was paused.
                stoppedAt = now.fixes.last?.time
            case "trkpt":
                count += 1
                if count > Recording.mostReadings { stopped = .tooBig }
                (rate, hasTime) = (nil, false)
                fix = a["lat"].flatMap(Double.init).flatMap { lat in a["lon"].flatMap(Double.init).map { Fix(time: 0, latitude: lat, longitude: $0) } } ?? Fix(time: 0, latitude: .nan, longitude: .nan)
            case "rtept", "wpt": sawPlaces = true
            default: break
            }
        }

        override func close(_ tag: String, _ text: String) {
            if fix != nil {
                switch tag {
                case "time": if let t = Clock.iso(text) { fix?.time = t.time; hasTime = true; now.ahead = now.ahead ?? t.ahead }
                case "ele": fix?.altitude = Double(text).flatMap { $0.isFinite ? $0 : nil }
                case "hr", "heartrate": rate = Double(text)
                // Only Apple's own files say how sure the GPS was.
                case "hAcc": if let x = Double(text), x.isFinite { fix?.accuracy = x }
                case "vAcc": if let x = Double(text), x <= 0 { fix?.altitude = nil }
                case "trkpt": keep()
                default: break
                }
                return
            }
            switch tag {
            case "name": if inTrack { now.name = text.isEmpty ? nil : text } else { fileName = fileName ?? (text.isEmpty ? nil : text) }
            case "desc" where inTrack: now.note = text
            case "type" where inTrack: (now.sport, now.isIndoor) = Recording.Sport.named(text)
            case "trk": finish(); inTrack = false
            default: break
            }
        }

        override func walk(_ data: Data) throws -> Bool {
            let whole = try super.walk(data)
            // A file that breaks off still gives what came before.
            if inTrack { finish() }
            return whole
        }

        private func keep() {
            defer { fix = nil }
            guard let f = fix else { return }
            guard hasTime else { sawPlaces = true; return }
            if let from = stoppedAt, f.time > from { now.pauses.append(Span(from, f.time)) }
            stoppedAt = nil
            if f.latitude.isFinite, f.longitude.isFinite { now.fixes.append(f) }
            if let rate, rate.isFinite { now.beats.append(Beat(time: f.time, rate: rate)) }
        }

        private func finish() {
            guard let first = now.fixes.first?.time ?? now.beats.first?.time else { return }
            now.name = now.name ?? fileName
            // Some apps start a new track after every pause. If it's within the hour it's still the same run.
            if var before = out.last, let end = before.fixes.last?.time, first >= end, first - end < 3600, before.sport == now.sport {
                if first > end { before.pauses.append(Span(end, first)) }
                before.fixes += now.fixes; before.beats += now.beats; before.pauses += now.pauses
                out[out.count - 1] = before
            } else {
                out.append(now)
            }
        }
    }

    // MARK: Writing

    /// One run as GPX 1.1, with heart rate the way Garmin's own files carry it. A pause starts a new stretch.
    public static func write(_ run: Run, fixes: [Fix], beats: [Beat]) throws -> Data {
        // A line damaged on disk can read back as not a number.
        let fixes = fixes.filter { $0.latitude.isFinite && $0.longitude.isFinite && $0.time.isFinite }.sorted { $0.time < $1.time }
        let beats = beats.filter { $0.rate.isFinite && $0.time.isFinite }.sorted { $0.time < $1.time }
        let pauses = run.pauses.filter { $0.length > 0 }.sorted { $0.start < $1.start }
        guard !fixes.isEmpty else { throw Import.Problem.nothingInIt }
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Chalk" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1" \
        xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">
        <metadata><time>\(Clock.iso(run.start.timeIntervalSince1970))</time></metadata>
        <trk><name>\(plain(run.name))</name>\(run.note.isEmpty ? "" : "<desc>\(plain(run.note))</desc>")<type>running</type>
        <trkseg>

        """
        var b = 0, p = 0, last: TimeInterval?
        for f in fixes {
            while p < pauses.count, pauses[p].end <= (last ?? -.infinity) { p += 1 }
            if let last, p < pauses.count, pauses[p].start < f.time, pauses[p].end > last { out += "</trkseg>\n<trkseg>\n" }
            last = f.time
            out += "<trkpt lat=\"\(number(f.latitude, 7))\" lon=\"\(number(f.longitude, 7))\">"
            if let h = f.altitude { out += "<ele>\(number(h, 1))</ele>" }
            // When you were where isn't known for a route that came as a line, so it isn't made up.
            if run.isLine { out += "</trkpt>\n"; continue }
            out += "<time>\(Clock.iso((f.time * 1000).rounded() / 1000))</time>"
            // The nearest beat, if there's one close by.
            while b + 1 < beats.count, abs(beats[b + 1].time - f.time) <= abs(beats[b].time - f.time) { b += 1 }
            if b < beats.count, abs(beats[b].time - f.time) <= 10 {
                out += "<extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>\(Int(min(255, max(0, beats[b].rate)).rounded()))</gpxtpx:hr></gpxtpx:TrackPointExtension></extensions>"
            }
            out += "</trkpt>\n"
        }
        return Data((out + "</trkseg></trk>\n</gpx>\n").utf8)
    }

    private static func number(_ x: Double, _ places: Int) -> String { String(format: "%.\(places)f", x) }

    /// Safe between tags. XML has no way at all to write most control characters, so they're left out.
    private static func plain(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value >= 32 && $0.value != 0xFFFE && $0.value != 0xFFFF || $0 == "\n" || $0 == "\t" }))
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}
