import Foundation
import Testing
@testable import ChalkCore

/// Files made by hand, so the right answer is known.
enum Make {
    /// Noon GMT on August 12, 2020.
    static let noon: TimeInterval = 1_597_233_600

    /// Everything these tests write goes in here, and it goes away when they're done.
    static let root: URL = {
        atexit { try? FileManager.default.removeItem(at: Make.root) }
        return FileManager.default.temporaryDirectory.appending(path: "chalk-import-\(UUID().uuidString)")
    }()

    static func folder() -> URL {
        let f = root.appending(path: UUID().uuidString)
        try! FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        return f
    }

    /// Straight north from Kingston at a steady speed.
    static func fixes(_ seconds: Int, speed: Double = 3, from start: TimeInterval = noon) -> [Fix] {
        (0...seconds).map { Fix(time: start + Double($0), latitude: 44.2 + Double($0) * speed / 111_195, longitude: -76.5, altitude: 90 + Double($0 % 100) / 10) }
    }

    static func gpx(_ fixes: [Fix], type: String? = "running", name: String = "Loop", hr: String = "gpxtpx:hr", breaks: Set<Int> = []) -> Data {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"Test\" xmlns=\"http://www.topografix.com/GPX/1/1\" xmlns:gpxtpx=\"x\" xmlns:ns3=\"y\"><trk><name>\(name)</name>"
        if let type { s += "<type>\(type)</type>" }
        s += "<trkseg>"
        for (i, f) in fixes.enumerated() {
            if breaks.contains(i) { s += "</trkseg><trkseg>" }
            s += "<trkpt lat=\"\(f.latitude)\" lon=\"\(f.longitude)\"><ele>\(f.altitude ?? 0)</ele><time>\(Clock.iso(f.time))</time><extensions><gpxtpx:TrackPointExtension><\(hr)>\(140 + i % 10)</\(hr)></gpxtpx:TrackPointExtension></extensions></trkpt>\n"
        }
        return Data((s + "</trkseg></trk></gpx>").utf8)
    }

    static func gzip(_ data: Data, name: String? = nil) throws -> Data {
        var out = Data([0x1F, 0x8B, 8, name == nil ? 0 : 8, 0, 0, 0, 0, 0, 3])
        if let name { out += Data(name.utf8) + [0] }
        let squeeze = try Squeeze(packing: true)
        try data.withUnsafeBytes { try squeeze.feed($0, last: true) { out.append(contentsOf: $0) } }
        for x in [CRC32.of(data), UInt32(truncatingIfNeeded: data.count)] { withUnsafeBytes(of: x.littleEndian) { out.append(contentsOf: $0) } }
        return out
    }

    static func zip(_ files: [(String, Data)], packed: Bool = true, at url: URL? = nil) throws -> URL {
        let url = url ?? folder().appending(path: "a.zip"), w = try ZipWriter(url)
        for (name, data) in files { try w.add(name, data, packed: packed) }
        try w.finish()
        return url
    }
}

/// Writes FIT the way a watch does.
private struct FITMaker {
    var isBig = false
    var body = Data()
    /// Where the clock in the short headers left off.
    static let epoch: TimeInterval = 631_065_600

    enum Value { case u8(Int), u16(Int), u32(Int), s32(Int), none(Int) }
    static func size(_ v: Value) -> Int { switch v { case .u8: 1; case .u16: 2; case .u32, .s32: 4; case .none(let n): n } }
    static func type(_ v: Value) -> UInt8 { switch v { case .u8: 2; case .u16: 0x84; case .u32: 0x86; case .s32: 0x85; case .none(let n): n == 1 ? 2 : n == 2 ? 0x84 : 0x86 } }

    mutating func put(_ x: Int, _ size: Int) { for i in 0..<size { body.append(UInt8(truncatingIfNeeded: x >> (8 * (isBig ? size - 1 - i : i)))) } }

    mutating func define(_ local: UInt8, _ message: Int, _ fields: [(Int, Value)], extras: [Int] = []) {
        body.append(0x40 | (extras.isEmpty ? 0 : 0x20) | local)
        body.append(0)
        body.append(isBig ? 1 : 0)
        put(message, 2)
        body.append(UInt8(fields.count))
        for (n, v) in fields { body.append(contentsOf: [UInt8(n), UInt8(Self.size(v)), Self.type(v)]) }
        if !extras.isEmpty { body.append(UInt8(extras.count)); for (i, e) in extras.enumerated() { body.append(contentsOf: [UInt8(i), UInt8(e), 0]) } }
    }

    mutating func write(_ local: UInt8, _ values: [Value], extras: [Int] = [], short: Int? = nil) {
        body.append(short.map { UInt8(0x80 | Int(local) << 5 | $0 & 31) } ?? local)
        for v in values {
            switch v {
            case .u8(let x): put(x, 1)
            case .u16(let x): put(x, 2)
            case .u32(let x), .s32(let x): put(x, 4)
            case .none(let n): for _ in 0..<n { body.append(0xFF) }
            }
        }
        for e in extras { body.append(Data(repeating: 0xAB, count: e)) }
    }

    /// A message and its description in one go.
    mutating func say(_ message: Int, _ fields: [(Int, Value)], local: UInt8 = 1) { define(local, message, fields); write(local, fields.map(\.1)) }

    static func time(_ t: TimeInterval) -> Value { .u32(Int(t - epoch)) }
    static func angle(_ degrees: Double) -> Value { .s32(Int((degrees / 180 * 2_147_483_648).rounded())) }

    func file(crc: UInt16? = nil) -> Data {
        var head = Data([14, 0x20, 0, 0])
        withUnsafeBytes(of: UInt32(body.count).littleEndian) { head.append(contentsOf: $0) }
        head.append(contentsOf: Array(".FIT".utf8) + [0, 0])
        let all = head + body, sum = crc ?? FIT.checksum([UInt8](all)[...])
        return all + [UInt8(sum & 255), UInt8(sum >> 8)]
    }

    /// A run with a reading every second, heart rate, and the timer started and stopped.
    static func run(_ fixes: [Fix], isBig: Bool = false, sport: Int = 1, sub: Int = 0, positions: Bool = true, extras: [Int] = [], pause: (Int, Int)? = nil, hasSession: Bool = true) -> FITMaker {
        var f = FITMaker(isBig: isBig)
        let first = fixes[0].time, last = fixes.last!.time
        f.say(0, [(0, .u8(4)), (4, time(first))])
        f.say(21, [(253, time(first)), (0, .u8(0)), (1, .u8(0))])
        let shape: [(Int, Value)] = [(253, .u32(0)), (0, .s32(0)), (1, .s32(0)), (78, .u32(0)), (3, .u8(0)), (5, .u32(0))]
        f.define(0, 20, shape, extras: extras)
        for (i, x) in fixes.enumerated() {
            if let pause, i == pause.0 { f.say(21, [(253, time(x.time)), (0, .u8(0)), (1, .u8(4))]) }
            if let pause, i > pause.0, i < pause.1 { continue }
            if let pause, i == pause.1 { f.say(21, [(253, time(x.time)), (0, .u8(0)), (1, .u8(0))]) }
            let place: [Value] = positions ? [angle(x.latitude), angle(x.longitude)] : [.s32(0x7FFF_FFFF), .s32(0x7FFF_FFFF)]
            f.write(0, [time(x.time)] + place + [.u32(Int(((x.altitude ?? 0) + 500) * 5)), .u8(150), .u32(i * 300)], extras: extras)
        }
        f.say(21, [(253, time(last)), (0, .u8(0)), (1, .u8(4))])
        if hasSession {
            f.say(18, [(253, time(last)), (2, time(first)), (5, .u8(sport)), (6, .u8(sub)), (7, .u32(Int(last - first) * 1000)), (8, .u32(Int(last - first) * 1000)), (9, .u32((fixes.count - 1) * 300)), (16, .u8(150)), (17, .u8(171)), (22, .u16(42)), (193, .u8(70))])
        }
        return f
    }
}

private func run(_ data: Data) throws -> Brought {
    guard case .run(let r)? = try Import.items(in: data).first else { throw Import.Problem.unknown }
    return r
}
private func gym(_ data: Data) throws -> BroughtSession {
    guard case .gym(let g)? = try Import.items(in: data).first else { throw Import.Problem.unknown }
    return g
}
private func distance(_ b: Brought) -> Double { Track(b.fixes, pauses: b.run.pauses).distance }

// MARK: Zip and gzip

@Suite struct ImportZipTests {
    @Test(arguments: [true, false]) func whatGoesInComesOut(packed: Bool) throws {
        var dice = SplitMix(state: 3)
        let noise = Data((0..<700_000).map { _ in UInt8.random(in: 0...255, using: &dice) }), files = [("Runs/élan 跑.csv", Data(repeating: 65, count: 900_000)), ("empty", Data()), ("deep/er/noise", noise)]
        let url = try Make.zip(files, packed: packed), zip = try Zip(url)
        #expect(zip.entries.map(\.name) == files.map(\.0))
        for (name, data) in files { #expect(try zip.data(#require(zip[name])) == data) }
        let out = Make.folder()
        for e in zip.entries { try zip.unpack(e, into: out) }
        #expect(try Data(contentsOf: out.appending(path: "deep/er/noise")) == noise)
    }

    @Test func moreFilesThanAnOldZipCanCount() throws {
        let url = Make.folder().appending(path: "many.zip"), w = try ZipWriter(url)
        for i in 0..<66_000 { try w.add("\(i)", Data([UInt8(i & 255)]), packed: false) }
        try w.finish()
        let zip = try Zip(url)
        #expect(zip.entries.count == 66_000)
        #expect(try zip.data(#require(zip["65999"])) == Data([UInt8(65999 & 255)]))
    }

    /// A small file dressed as a huge one: every number in the 64-bit places, and something in front of the zip.
    @Test func bigNumbersAndAShiftedStart() throws {
        let body = Data("hello".utf8)
        /// Numbers and how many bytes each takes, smallest byte first.
        func n(_ all: (UInt64, Int)...) -> Data { Data(all.flatMap { x, size in (0..<size).map { UInt8(truncatingIfNeeded: x >> (8 * UInt64($0))) } }) }
        let most: UInt64 = 0xFFFF_FFFF, name = Data("a".utf8)
        var common = n((45, 2), (0x800, 2), (0, 2), (0, 4))
        common += n((UInt64(CRC32.of(body)), 4), (most, 4), (most, 4), (1, 2))
        var local = n((0x0403_4B50, 4)); local += common; local += n((20, 2)); local += name; local += n((1, 2), (16, 2), (5, 8), (5, 8)); local += body
        var central = n((0x0201_4B50, 4), (45, 2)); central += common; central += n((28, 2), (0, 8), (0, 2), (most, 4)); central += name; central += n((1, 2), (24, 2), (5, 8), (5, 8), (0, 8))
        let from = UInt64(local.count), length = UInt64(central.count)
        var end = n((0x0606_4B50, 4), (44, 8), (45, 2), (45, 2), (0, 8), (1, 8), (1, 8), (length, 8), (from, 8))
        end += n((0x0706_4B50, 4), (0, 4), (from + length, 8), (1, 4))
        end += n((0x0605_4B50, 4), (0, 4), (0xFFFF, 2), (0xFFFF, 2), (most, 4), (most, 4), (0, 2))
        for front in [Data(), Data("junk in front".utf8)] {
            let url = Make.folder().appending(path: "big.zip")
            try (front + local + central + end).write(to: url)
            let zip = try Zip(url)
            #expect(try zip.data(#require(zip["a"])) == body)
        }
    }

    @Test func badZipsSayWhy() throws {
        let url = try Make.zip([("a.txt", Data(repeating: 7, count: 5000))], packed: false), good = try Data(contentsOf: url)
        func with(_ change: (inout Data) -> Void) throws -> URL { var d = good; change(&d); let u = Make.folder().appending(path: "b.zip"); try d.write(to: u); return u }
        // One changed byte in the middle.
        #expect(throws: Import.Problem.damaged) { let z = try Zip(with { $0[2000] ^= 1 }); _ = try z.data(z.entries[0]) }
        // The end is missing.
        #expect(throws: Import.Problem.cutShort) { try Zip(with { $0 = $0.dropLast(100) }) }
        #expect(throws: Import.Problem.cutShort) { try Import.open(with { $0 = $0.prefix(3000) }) }
        // A password.
        let list = good.count - 22 - 46 - 5
        #expect(throws: Import.Problem.locked) { let z = try Zip(with { $0[list + 8] |= 1 }); _ = try z.data(z.entries[0]) }
        // It says it's smaller than it is.
        #expect(throws: Import.Problem.damaged) { let z = try Zip(with { $0[list + 24] = 1; $0[list + 25] = 0 }); _ = try z.data(z.entries[0]) }
        // It starts somewhere past the end of the file.
        #expect(throws: (any Error).self) { let z = try Zip(with { $0[list + 45] = 0x7F }); _ = try z.data(z.entries[0]) }
        #expect(throws: Import.Problem.cannotOpen) { try Zip(URL(filePath: "/nowhere/at/all.zip")) }
    }

    @Test func aBombIsStoppedEarly() throws {
        let url = Make.folder().appending(path: "bomb.zip"), w = try ZipWriter(url)
        try w.add("activities/1.gpx", Data(count: 210 << 20))
        try w.finish()
        #expect(try Data(contentsOf: url).count < 1 << 20)
        let zip = try Zip(url)
        #expect(throws: Import.Problem.tooBig) { try zip.data(zip.entries[0]) }
        // Now it lies about its size as well.
        var d = try Data(contentsOf: url)
        let list = d.count - 22 - 46 - 16
        d.replaceSubrange((list + 24)..<(list + 28), with: [100, 0, 0, 0])
        try d.write(to: url)
        let liar = try Zip(url)
        #expect(throws: Import.Problem.damaged) { try liar.data(liar.entries[0]) }
        #expect(throws: Import.Problem.tooBig) { try Gzip.unpack(Make.gzip(Data(count: 50 << 20)), limit: 1 << 20) }
    }

    @Test(arguments: ["../out", "/etc/out", "a/../../out", "a//b", "..\\out", "", "a/\u{0}b", ".", "a/./b"]) func namesThatPointOutsideAreRefused(_ name: String) throws {
        #expect(Zip.safe(name) == nil)
        let zip = try Zip(Make.zip([(name, Data([1]))])), into = Make.folder().appending(path: "deep")
        #expect(throws: Import.Problem.unsafe) { try zip.unpack(zip.entries[0], into: into) }
        #expect(!FileManager.default.fileExists(atPath: into.deletingLastPathComponent().appending(path: "out").path))
    }

    @Test func linksAreRefusedAndNothingIsWrittenOver() throws {
        let url = try Make.zip([("link", Data("/etc".utf8))], packed: false)
        var d = try Data(contentsOf: url)
        let list = d.count - 22 - 46 - 4
        d[list + 41] = 0xA1
        try d.write(to: url)
        let zip = try Zip(url)
        #expect(zip.entries[0].isLink)
        #expect(throws: Import.Problem.unsafe) { try zip.unpack(zip.entries[0], into: Make.folder()) }

        let into = Make.folder(), plain = try Zip(Make.zip([("a", Data([1]))]))
        try Data([9]).write(to: into.appending(path: "a"))
        #expect(throws: (any Error).self) { try plain.unpack(plain.entries[0], into: into) }
        #expect(try Data(contentsOf: into.appending(path: "a")) == Data([9]))
    }

    @Test func gzip() throws {
        let a = Data(repeating: 1, count: 100_000), b = Data("more".utf8)
        #expect(try Gzip.unpack(Make.gzip(a, name: "a.fit")) == a)
        #expect(try Gzip.unpack(Make.gzip(a) + Make.gzip(b) + Data(count: 40)) == a + b)
        #expect(try Gzip.unpack(Make.gzip(Data())) == Data())
        // Made by the gzip command, from "chalk\n".
        #expect(try Gzip.unpack(#require(Data(base64Encoded: "H4sIAAAAAAAAA0vOSMzJ5gIAixlrMgYAAAA="))) == Data("chalk\n".utf8))
        var wrong = try Make.gzip(a); wrong[wrong.count - 6] ^= 1
        #expect(throws: Import.Problem.damaged) { try Gzip.unpack(wrong) }
        #expect(throws: Import.Problem.damaged) { try Gzip.unpack(Make.gzip(a).dropLast(20)) }
    }

    @Test func checksum() { #expect(CRC32.of(Data("123456789".utf8)) == 0xCBF4_3926 && CRC32.of(Data()) == 0) }
}

// MARK: GPX and TCX

@Suite struct ImportXMLTests {
    @Test(arguments: ["gpxtpx:hr", "ns3:hr", "hr", "gpxdata:heartrate"]) func gpx(_ hr: String) throws {
        let fixes = Make.fixes(600), b = try run(Make.gpx(fixes, hr: hr))
        #expect(b.run.name == "Loop" && b.run.start == Date(timeIntervalSince1970: Make.noon) && b.run.source == .file && b.run.told == nil && b.problem == nil)
        #expect(b.fixes.count == 601 && b.beats.count == 601 && b.beats[3].rate == 143)
        #expect(abs(distance(b) - 1800) < 2 && b.fixes[5].altitude == 90.5)
    }

    @Test func packedOrNotItIsTheSameRun() throws {
        let data = Make.gpx(Make.fixes(300)), a = try run(data), b = try run(Make.gzip(data))
        #expect(a.run.key == b.run.key && a.run.id == b.run.id && a.run.key?.hasPrefix("file:1597233600:") == true)
        #expect(try run(Make.gpx(Make.fixes(301))).run.id != a.run.id)
    }

    @Test func aNewStretchIsAPause() throws {
        let fixes = Make.fixes(300) + Make.fixes(300, from: Make.noon + 900), b = try run(Make.gpx(fixes, breaks: [301]))
        #expect(b.run.pauses == [Span(Make.noon + 300, Make.noon + 900)])
        #expect(Track(b.fixes, pauses: b.run.pauses).moving == 600)
    }

    @Test func whatIsNotARunSaysSo() throws {
        let fixes = Make.fixes(300)
        #expect(throws: Import.Problem.otherSport("cycling")) { try run(Make.gpx(fixes, type: "cycling")) }
        #expect(throws: Import.Problem.tooFast) { try run(Make.gpx(Make.fixes(300, speed: 9), type: nil)) }
        #expect(try run(Make.gpx(fixes, type: nil)).fixes.count == 301)
        #expect(try run(Make.gpx(fixes, type: "trail_running")).run.isIndoor == false)
        #expect(throws: Import.Problem.nothingInIt) { try run(Make.gpx([])) }
        #expect(throws: Import.Problem.nothingInIt) { try run(Make.gpx(Array(fixes.prefix(1)))) }
        #expect(throws: Import.Problem.nothingInIt) { try run(Make.gpx(Array(repeating: fixes[0], count: 50))) }
        let route = "<gpx><rte><rtept lat=\"1\" lon=\"2\"/></rte></gpx>", timeless = "<gpx><trk><trkseg><trkpt lat=\"1\" lon=\"2\"/><trkpt lat=\"1.1\" lon=\"2\"/></trkseg></trk></gpx>"
        for s in [route, timeless] { #expect(throws: Import.Problem.noTimes) { try run(Data(s.utf8)) } }
        #expect(throws: Import.Problem.nothingInIt) { try run(Data("<gpx><trk/></gpx>".utf8)) }
        for s in ["", "hello", "<html><body>Sign in</body></html>", "{}"] { #expect(throws: Import.Problem.unknown) { try run(Data(s.utf8)) } }
    }

    @Test func brokenFilesGiveWhatTheyCan() throws {
        let whole = Make.gpx(Make.fixes(600)), b = try run(whole.prefix(whole.count / 2))
        #expect(b.problem == .cutShort && (250...350).contains(b.fixes.count))
        #expect(try run(Data("          ".utf8) + whole).fixes.count == 601)
        #expect(try run(Data([0xEF, 0xBB, 0xBF]) + whole).fixes.count == 601)
        let latin = String(decoding: Make.gpx(Make.fixes(100), name: "Été"), as: UTF8.self).replacingOccurrences(of: "UTF-8", with: "ISO-8859-1")
        #expect(try run(#require(latin.data(using: .isoLatin1))).run.name == "Été")
        let wide = String(decoding: whole, as: UTF8.self).replacingOccurrences(of: "UTF-8", with: "UTF-16")
        #expect(try run(#require(wide.data(using: .utf16))).fixes.count == 601)
    }

    @Test func onlyHeartRate() throws {
        let s = String(decoding: Make.gpx(Make.fixes(600)), as: UTF8.self).replacingOccurrences(of: " lat=\"[^>]*\"", with: "", options: .regularExpression)
        let b = try run(Data(s.utf8))
        #expect(b.fixes.isEmpty && b.beats.count == 601 && b.run.isIndoor && b.run.told?.elapsed == 600 && b.run.told?.distance == 0)
    }

    @Test func oneBadClockReadingIsDropped() throws {
        var fixes = Make.fixes(300)
        fixes[0].time = 5
        fixes[100].latitude = 0; fixes[100].longitude = 0
        let b = try run(Make.gpx(fixes))
        #expect(b.fixes.count == 299 && b.run.start.timeIntervalSince1970 == Make.noon + 1)
    }

    @Test(.timeLimit(.minutes(1))) func shorthandThatUnfoldsForeverIsRefused() {
        var s = "<?xml version=\"1.0\"?><!DOCTYPE gpx [<!ENTITY a \"aaaaaaaaaa\">"
        for (x, y) in zip("bcdefghij", "abcdefghi") { s += "<!ENTITY \(x) \"" + String(repeating: "&\(y);", count: 10) + "\">" }
        #expect(throws: Import.Problem.damaged) { try run(Data((s + "]><gpx><trk><name>&j;</name></trk></gpx>").utf8)) }
    }

    @Test func anotherFileIsNeverPulledIn() throws {
        let secret = Make.folder().appending(path: "secret.txt")
        try Data("SECRET".utf8).write(to: secret)
        let s = String(decoding: Make.gpx(Make.fixes(300), name: "a &x; b"), as: UTF8.self).replacingOccurrences(of: "<gpx ", with: "<!DOCTYPE gpx [<!ENTITY x SYSTEM \"\(secret.absoluteString)\">]><gpx ")
        #expect(s.contains("DOCTYPE"))
        let r = try? run(Data(s.utf8))
        #expect(r?.run.name.contains("SECRET") != true)
    }

    @Test func theClockThereGivesTheZone() throws {
        let away = TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: Make.noon)) == 32_400 ? "+02:00" : "+09:00", hours = away == "+09:00" ? 9.0 : 2
        let s = String(decoding: Make.gpx(Make.fixes(200)), as: UTF8.self).replacingOccurrences(of: "Z</time>", with: "\(away)</time>")
        let b = try run(Data(s.utf8))
        #expect(b.run.start.timeIntervalSince1970 == Make.noon - hours * 3600)
        #expect(b.run.timeZone.secondsFromGMT() == Int(hours) * 3600)
        #expect(try run(Make.gpx(Make.fixes(200))).run.zone == TimeZone.current.identifier)
    }

    @Test func dates() {
        #expect(Clock.iso("2020-08-12T12:00:00Z")?.time == Make.noon)
        #expect(Clock.iso(" 2020-08-12T12:00:00.250Z ")?.time == Make.noon + 0.25)
        #expect(Clock.iso("2020-08-12T14:00:00+0200")?.time == Make.noon && Clock.iso("2020-08-12T07:30:00-04:30")?.time == Make.noon)
        #expect(Clock.iso("1970-01-01T00:00:00")?.time == 0 && Clock.iso("2000-02-29T00:00:00Z")?.time == 951_782_400 && Clock.iso("2100-03-01T00:00:00Z")?.time == 4_107_542_400)
        for s in ["", "2020", "2020-13-01T00:00:00Z", "20-08-12T12:00:00Z", "2020-08-12T", "now", "2020-08-12T12:61:00Z"] { #expect(Clock.iso(s) == nil) }
    }

    static func tcx(laps: [(meters: Double, seconds: Int, trigger: String)], positions: Bool = true, lead: String = "") -> Data {
        var s = lead + "<?xml version=\"1.0\"?><TrainingCenterDatabase xmlns=\"http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2\"><Activities><Activity Sport=\"Running\"><Id>2020-08-12T12:00:00Z</Id>"
        var t = Make.noon, far = 0.0
        for lap in laps {
            s += "<Lap StartTime=\"\(Clock.iso(t))\"><TotalTimeSeconds>\(lap.seconds)</TotalTimeSeconds><DistanceMeters>\(lap.meters)</DistanceMeters><AverageHeartRateBpm><Value>150</Value></AverageHeartRateBpm><MaximumHeartRateBpm><Value>172</Value></MaximumHeartRateBpm><TriggerMethod>\(lap.trigger)</TriggerMethod><Track>"
            for _ in 0..<lap.seconds {
                s += "<Trackpoint><Time>\(Clock.iso(t))</Time>"
                if positions { s += "<Position><LatitudeDegrees>\(44.2 + far / 111_195)</LatitudeDegrees><LongitudeDegrees>-76.5</LongitudeDegrees></Position>" }
                s += "<DistanceMeters>\(far)</DistanceMeters><HeartRateBpm xsi:type=\"x\"><Value>150</Value></HeartRateBpm></Trackpoint>"
                far += lap.meters / Double(lap.seconds)
                t += 1
            }
            s += "</Track></Lap>"
        }
        return Data((s + "<Notes>Felt good</Notes></Activity></Activities></TrainingCenterDatabase>").utf8)
    }

    @Test func tcx() throws {
        let b = try run(Self.tcx(laps: [(400, 90, "Manual"), (200, 100, "Manual"), (400, 88, "Manual")], lead: "          "))
        #expect(b.fixes.count == 278 && b.beats.count == 278 && b.run.note == "Felt good" && b.run.told == nil)
        #expect(b.run.laps == [Make.noon + 90, Make.noon + 190])
        #expect(abs(distance(b) - 1000) < 10)
        // Every kilometer by itself isn't a lap press.
        #expect(try run(Self.tcx(laps: Array(repeating: (1000, 300, "Distance"), count: 4) + [(200, 60, "Manual")])).run.laps.isEmpty)
    }

    @Test func aTreadmillHasOnlyTotals() throws {
        let b = try run(Self.tcx(laps: [(1000, 300, "Manual"), (1500, 400, "Manual")], positions: false))
        #expect(b.fixes.isEmpty && b.beats.count == 700 && b.run.isIndoor)
        #expect(b.run.told == .init(distance: 2500, moving: 700, elapsed: 700, averageRate: 150, highestRate: 172))
        #expect(Digest(b.run, track: Track([]), beats: b.beats).distance == 2500)
    }

    @Test func aCourseIsNotARun() {
        let s = "<TrainingCenterDatabase><Courses><Course><Name>x</Name><Track><Trackpoint><Position><LatitudeDegrees>1</LatitudeDegrees><LongitudeDegrees>1</LongitudeDegrees></Position></Trackpoint></Track></Course></Courses></TrainingCenterDatabase>"
        #expect(throws: Import.Problem.noTimes) { try run(Data(s.utf8)) }
    }

    @Test func outAndBackInAgain() throws {
        let start = Make.noon + 0.5, fixes = Make.fixes(300, from: start) + Make.fixes(300, from: start + 900)
        let beats = fixes.map { Beat(time: $0.time, rate: 151) }
        let made = Run(name: "Hills & <Valleys> \u{7}\"Loop\"", start: Date(timeIntervalSince1970: start), source: .phone, note: "Line one\nLine two", pauses: [Span(start + 300, start + 900)])
        let data = try GPX.write(made, fixes: fixes, beats: beats), b = try run(data)
        #expect(b.run.name == "Hills & <Valleys> \"Loop\"" && b.run.note == made.note && b.run.start == made.start)
        #expect(b.run.pauses == made.pauses && b.beats == beats && b.fixes.count == fixes.count)
        for (x, y) in zip(b.fixes, fixes) { #expect(x.time == y.time && abs(x.latitude - y.latitude) < 1e-6 && x.altitude == y.altitude) }
        #expect(throws: Import.Problem.nothingInIt) { try GPX.write(made, fixes: [], beats: beats) }
        // A line that was damaged on disk can read back as not a number.
        #expect(throws: Never.self) { try GPX.write(made, fixes: fixes + [Fix(time: 1, latitude: .nan, longitude: 1)], beats: [Beat(time: start, rate: .nan), Beat(time: .nan, rate: 1)]) }
    }
}

// MARK: FIT

@Suite struct ImportFITTests {
    @Test(arguments: [false, true]) func aRun(isBig: Bool) throws {
        let fixes = Make.fixes(900), b = try run(FITMaker.run(fixes, isBig: isBig).file())
        #expect(b.problem == nil && b.run.told == nil && b.fixes.count == 901 && b.beats.count == 901 && b.run.effort == 7)
        for (x, y) in zip(b.fixes, fixes) {
            #expect(x.time == y.time && abs(x.latitude - y.latitude) < 1e-6)
            #expect(abs((x.altitude ?? 0) - (y.altitude ?? 0)) < 0.21)
        }
        #expect(abs(distance(b) - 2700) < 3 && !b.run.isIndoor)
    }

    @Test func extraFieldsAreSteppedOver() throws {
        #expect(try run(FITMaker.run(Make.fixes(300), extras: [2, 7]).file()).fixes.count == 301)
    }

    @Test func theTimerGivesThePauses() throws {
        let b = try run(FITMaker.run(Make.fixes(600), pause: (200, 320)).file())
        #expect(b.run.pauses == [Span(Make.noon + 200, Make.noon + 320)])
        #expect(abs(Track(b.fixes, pauses: b.run.pauses).moving - 480) < 1)
    }

    @Test func shortTimestamps() throws {
        var f = FITMaker()
        f.say(0, [(0, .u8(4))])
        f.define(0, 20, [(0, .s32(0)), (1, .s32(0)), (3, .u8(0))])
        let fixes = Make.fixes(200)
        f.say(21, [(253, FITMaker.time(Make.noon)), (0, .u8(0)), (1, .u8(0))])
        for x in fixes { f.write(0, [FITMaker.angle(x.latitude), FITMaker.angle(x.longitude), .u8(140)], short: Int(x.time - FITMaker.epoch) & 31) }
        f.say(18, [(5, .u8(1))])
        let b = try run(f.file())
        #expect(b.fixes.map(\.time) == fixes.map(\.time) && b.fixes[0].altitude == nil)
    }

    @Test func treadmill() throws {
        let b = try run(FITMaker.run(Make.fixes(1200), sub: 1, positions: false).file())
        #expect(b.run.isIndoor && b.fixes.isEmpty && b.beats.count == 1201)
        #expect(b.run.told == .init(distance: 3600, moving: 1200, elapsed: 1200, climb: 42, averageRate: 150, highestRate: 171))
        // The battery died before the totals were written.
        var dead = try Import.recordings(in: FITMaker.run(Make.fixes(1200), positions: false, hasSession: false).file())[0]
        dead.sport = .run
        guard case .run(let d) = try dead.item() else { Issue.record("Not a run"); return }
        #expect(d.run.told?.distance == 3600 && d.run.told?.elapsed == 1200)
    }

    @Test func onlySpeed() throws {
        var f = FITMaker()
        f.define(0, 20, [(253, .u32(0)), (73, .u32(0))])
        for i in 0...600 { f.write(0, [FITMaker.time(Make.noon + Double(i)), .u32(3000)]) }
        f.say(18, [(5, .u8(1)), (6, .u8(1))])
        #expect(try run(f.file()).run.told?.distance == 1800)
    }

    @Test func laps() throws {
        func with(_ laps: [(Double, Int, Int)]) throws -> [TimeInterval] {
            var f = FITMaker.run(Make.fixes(1000), hasSession: false), t = Make.noon
            for (meters, seconds, trigger) in laps { t += Double(seconds); f.say(19, [(253, FITMaker.time(t)), (9, .u32(Int(meters * 100))), (7, .u32(seconds * 1000)), (24, .u8(trigger))]) }
            f.say(18, [(5, .u8(1))])
            return try run(f.file()).run.laps
        }
        #expect(try with([(400, 100, 0), (200, 90, 0), (400, 98, 0), (50, 20, 7)]) == [100, 190, 288].map { Make.noon + $0 })
        #expect(try with([(1000, 300, 2), (1000, 310, 2), (1000, 290, 2), (100, 30, 7)]).isEmpty)
        #expect(try with([(1000, 300, 2), (100, 30, 7)]).isEmpty)
    }

    @Test func theFaceOfTheWatchGivesTheZone() throws {
        let now = TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: Make.noon)), other = now == 20_700 ? 3600 : 20_700
        for ahead in [now, other] {
            var f = FITMaker.run(Make.fixes(300))
            f.say(34, [(253, FITMaker.time(Make.noon + 300)), (5, FITMaker.time(Make.noon + 300 + Double(ahead)))])
            let r = try run(f.file()).run
            #expect(r.timeZone.secondsFromGMT(for: r.start) == ahead)
            #expect(ahead != now || r.zone == TimeZone.current.identifier)
            let back = try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(r))
            #expect(back.timeZone.secondsFromGMT(for: r.start) == ahead)
        }
    }

    @Test func strength() throws {
        var f = FITMaker()
        f.define(0, 20, [(253, .u32(0)), (3, .u8(0))])
        for i in 0..<600 { f.write(0, [FITMaker.time(Make.noon + Double(i)), .u8(110)]) }
        func set(_ at: Double, _ category: Int, reps: Int, kg: Double, active: Int = 1) { f.say(225, [(254, FITMaker.time(Make.noon + at + 40)), (6, FITMaker.time(Make.noon + at)), (0, .u32(40_000)), (3, .u16(reps)), (4, .u16(Int(kg * 16))), (5, .u8(active)), (7, .u16(category))]) }
        set(0, 28, reps: 8, kg: 80); set(40, 65_535, reps: 0, kg: 0, active: 0); set(100, 0, reps: 10, kg: 60); set(200, 28, reps: 6, kg: 82.5); set(300, 19, reps: 65_535, kg: 0); set(400, 999, reps: 5, kg: 10)
        f.say(18, [(253, FITMaker.time(Make.noon + 600)), (2, FITMaker.time(Make.noon)), (5, .u8(10)), (6, .u8(20)), (7, .u32(600_000))])
        let g = try gym(f.file())
        #expect(g.session.length == 600 && g.beats.count == 600 && g.session.blocks.map(\.exercise.name) == ["Squat", "Bench Press", "Plank", "Exercise"])
        #expect(g.session.blocks[0].lifts.map(\.kilograms) == [80, 82.5] && g.session.blocks[0].lifts.map(\.reps) == [8, 6])
        #expect(g.session.blocks[2].lifts[0].seconds == 40 && g.session.sets == 5)
        #expect(!Exercise.known.contains { e in g.session.blocks.contains { $0.exercise.id == e.id } })
        #expect(g.session.id == Import.id(for: g.key))
    }

    @Test func otherSports() throws {
        #expect(throws: Import.Problem.otherSport("a ride")) { try run(FITMaker.run(Make.fixes(300), sport: 2).file()) }
        var course = FITMaker(); course.say(0, [(0, .u8(6))])
        #expect(throws: Import.Problem.noTimes) { try run(course.file()) }
        // A triathlon keeps its run in the same file.
        var f = FITMaker.run(Make.fixes(900), hasSession: false)
        for (sport, from, to) in [(2, 0, 500), (1, 510, 900)] { f.say(18, [(253, FITMaker.time(Make.noon + Double(to))), (2, FITMaker.time(Make.noon + Double(from))), (5, .u8(sport)), (7, .u32((to - from) * 1000))]) }
        let items = try Import.items(in: f.file())
        #expect(items.count == 1)
        #expect(try run(f.file()).fixes.map(\.time) == Array(stride(from: Make.noon + 510, through: Make.noon + 900, by: 1)))
    }

    @Test func damagedFiles() throws {
        let f = FITMaker.run(Make.fixes(900)), whole = f.file()
        #expect(try run(f.file(crc: 0x1234)).problem == .damaged)
        // Some apps never fill it in.
        #expect(try run(f.file(crc: 0)).problem == nil)
        let half = try run(whole.prefix(whole.count / 2))
        #expect(half.problem == .cutShort && (400...460).contains(half.fixes.count) && half.run.start.timeIntervalSince1970 == Make.noon)
        for n in [0, 5, 11, 12, 14, 15, 20] { #expect(throws: (any Error).self) { try run(whole.prefix(n)) } }
        // Two joined end to end.
        #expect(try Import.items(in: whole + FITMaker.run(Make.fixes(300, from: Make.noon + 9000)).file()).count == 2)
        // A watch whose clock was never set has no idea when it was.
        #expect(throws: (any Error).self) { try run(FITMaker.run(Make.fixes(300, from: FITMaker.epoch + 100)).file()) }
    }

    @Test(.timeLimit(.minutes(1))) func threeHours() throws {
        let fixes = Make.fixes(10_800)
        for data in [FITMaker.run(fixes).file(), Make.gpx(fixes), ImportXMLTests.tcx(laps: Array(repeating: (3000, 1000, "Distance"), count: 10) + [(2400, 800, "Manual")])] {
            let b = try run(data)
            #expect(abs(distance(b) - 32_400) < 40 && b.fixes.count >= 10_800 && b.beats.count >= 10_800)
        }
    }
}

// MARK: Strava's export

@Suite struct ImportStravaTests {
    /// The order the columns come in, from what people have written about their own exports.
    static let head = ["Activity ID", "Activity Date", "Activity Name", "Activity Type", "Activity Description", "Elapsed Time", "Distance", "Max Heart Rate", "Relative Effort", "Commute", "Activity Private Note", "Activity Gear", "Filename", "Athlete Weight", "Bike Weight", "Elapsed Time", "Moving Time", "Distance", "Max Speed", "Average Speed", "Elevation Gain", "Elevation Loss", "Elevation Low", "Elevation High", "Max Grade", "Average Grade", "Average Positive Grade", "Average Negative Grade", "Max Cadence", "Average Cadence", "Max Heart Rate", "Average Heart Rate", "Max Watts", "Average Watts", "Calories", "Max Temperature", "Average Temperature", "Relative Effort", "Total Work", "Number of Runs", "Uphill Time", "Downhill Time", "Other Time", "Perceived Exertion", "Type", "Start Time", "Weighted Average Power", "Power Count", "Prefer Perceived Exertion", "Perceived Relative Effort", "Commute", "Total Weight Lifted", "From Upload", "Grade Adjusted Distance"]
        + (54..<95).map { "Column \($0)" } + ["Competition", "Long Run", "For a Cause", "Total Sets", "Total Reps"]

    static func quoted(_ s: String) -> String { s.contains { ",\"\n\r".contains($0) } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s }

    static func row(_ cells: [Int: String], width: Int = head.count) -> String { (0..<width).map { quoted(cells[$0] ?? "") }.joined(separator: ",") }

    static func run(_ id: Int, _ date: String, name: String = "Morning Run", type: String = "Run", file: String = "", more: [Int: String] = [:]) -> [Int: String] {
        [0: "\(id)", 1: date, 2: name, 3: type, 5: "1600", 6: "5.01", 12: file, 15: "1600.0", 16: "1500.0", 17: "5012.300048828125", 20: "31.5", 30: "181.0", 31: "152.0"].merging(more) { $1 }
    }

    static func csv(_ rows: [[Int: String]], head: [String] = head, end: String = "\n") -> Data { Data(([head.map(quoted).joined(separator: ",")] + rows.map { row($0) }).joined(separator: end).utf8) }

    static func export() throws -> [(String, Data)] {
        let list = csv([
            run(101, "Aug 12, 2020, 12:00:00 PM", name: "Hills, \"hard\"", file: "activities/101.gpx", more: [4: "Line one\nline two, with a comma", 7: "183", 10: "Private", 11: "Blue Shoes", 17: "1800", 43: "7.0", 95: "1.0"]),
            run(102, "Aug 13, 2020, 7:30:00 AM", file: "activities/102.fit.gz", more: [17: "3000"]),
            run(103, "Aug 14, 2020, 7:30:00 AM", type: "Ride", file: "activities/103.fit.gz"),
            run(104, "Aug 15, 2020, 7:30:00 AM", name: "Typed in"),
            [0: "105", 1: "Aug 16, 2020, 6:00:00 PM", 2: "Legs", 3: "Weight Training", 4: "Good one", 15: "3600", 43: "8", 51: "5400.4", 98: "12", 99: "96"],
            run(106, "Aug 17, 2020, 7:30:00 AM", type: "Virtual Run", file: "activities/106.gpx"),
            run(107, "Aug 18, 2020, 7:30:00 AM", file: "activities/107.fit.gz"),
            run(108, "Aug 19, 2020, 7:30:00 AM", file: "activities/108.gpx"),
            [0: "109", 1: "Aug 20, 2020, 7:30:00 AM", 3: "Run"],
            [0: "110", 1: "", 3: "Walk"],
        ])
        let fit = FITMaker.run(Make.fixes(1000, from: Make.noon + 70_000)).file()
        return [("activities.csv", Data([0xEF, 0xBB, 0xBF]) + list), ("messaging.csv", Data("secret".utf8)), ("activities/101.gpx", Make.gpx(Make.fixes(600), name: "File name")), ("activities/102.fit.gz", try Make.gzip(fit)),
                ("activities/103.fit.gz", Data([1])), ("activities/106.gpx", Make.gpx(Make.fixes(300, from: Make.noon + 400_000), type: "VirtualRun")), ("activities/107.fit.gz", try Make.gzip(fit).prefix(300)), ("logins.csv", Data("secret".utf8))]
    }

    static func batch(_ url: URL) throws -> Batch { guard case .batch(let b) = try Import.open(url) else { throw Import.Problem.unknown }; return b }

    static func check(_ b: Batch) async throws {
        #expect(b.isStrava && b.count.runs == 7 && b.count.sessions == 1 && b.count.others == ["Ride": 1, "Walk": 1] && b.count.broken == 0 && b.count.total == 8)
        #expect(b.count.first == Date(timeIntervalSince1970: Make.noon))
        var runs: [String: Brought] = [:], gym: BroughtSession?, failed: [String] = [], done: [Int] = []
        for await step in b.steps() {
            done.append(step.done)
            switch step.outcome {
            case .brought(.run(let r)): runs[r.run.key!] = r
            case .brought(.gym(let g)): gym = g
            case .failed(let name, let why): failed.append(name); #expect(why == .nothingInIt)
            default: Issue.record("Unexpected")
            }
        }
        #expect(done == Array(1...8) && runs.count == 6 && failed == ["Run"])

        let a = try #require(runs["strava:101"])
        #expect(a.run.name == "Hills, \"hard\"" && a.run.note == "Line one\nline two, with a comma\nPrivate" && a.shoe == "Blue Shoes" && a.run.effort == 7 && a.run.isRace && a.run.source == .strava)
        #expect(a.fixes.count == 601 && a.run.told == nil && a.run.start.timeIntervalSince1970 == Make.noon && a.run.id == Import.id(for: "strava:101"))
        // The file knows when it was better than the list does.
        let b2 = try #require(runs["strava:102"])
        #expect(b2.run.start.timeIntervalSince1970 == Make.noon + 70_000 && b2.fixes.count == 1001 && b2.run.effort == 7 && !b2.run.isRace)
        let typed = try #require(runs["strava:104"])
        #expect(typed.run.told == .init(distance: 5012.300048828125, moving: 1500, elapsed: 1600, climb: 31.5, averageRate: 152, highestRate: 181))
        #expect(typed.run.start == Date(timeIntervalSince1970: 1_597_476_600) && !typed.run.isIndoor && typed.problem == nil && typed.run.effort == nil)
        let virtual = try #require(runs["strava:106"])
        #expect(virtual.run.isIndoor && virtual.fixes.isEmpty && virtual.run.told?.distance == 5012.300048828125)
        #expect(runs["strava:107"]?.problem == .damaged && runs["strava:107"]?.run.told?.distance == 5012.300048828125)
        #expect(runs["strava:108"]?.problem == .missingFile)
        let g = try #require(gym)
        #expect(g.session.name == "Legs" && g.session.length == 3600 && g.session.effort == 8 && g.key == "strava:105" && g.note == "Good one\n12 sets, 96 reps, 5400 kg")
    }

    @Test func aZip() async throws { try await Self.check(Self.batch(Make.zip(Self.export()))) }
    @Test func aZipWithItsOwnFolder() async throws { try await Self.check(Self.batch(Make.zip(Self.export().map { ("export_1/" + $0.0, $0.1) }))) }

    @Test(arguments: ["", "export_1/"]) func aFolder(inside: String) async throws {
        let f = Make.folder()
        for (name, data) in try Self.export() {
            let to = f.appending(path: inside + name)
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: to)
        }
        try await Self.check(Self.batch(f))
    }

    /// If anything opened these, their broken checksums would stop it.
    @Test func privateFilesAreNeverOpened() async throws {
        let url = try Make.zip(Self.export(), packed: false)
        var d = try Data(contentsOf: url), count = 0
        while let r = d.range(of: Data("secret".utf8)) { d[r.lowerBound] = 0x78; count += 1 }
        #expect(count == 2)
        try d.write(to: url)
        let zip = try Zip(url)
        #expect(throws: Import.Problem.damaged) { try zip.data(#require(zip["messaging.csv"])) }
        try await Self.check(Self.batch(url))
    }

    @Test func twiceMakesNoDuplicates() async throws {
        let batch = try Self.batch(Make.zip(Self.export())), lib = Library(Make.folder())
        for await s in batch.steps() { if case .brought(let i) = s.outcome { #expect(try lib.add(i)) } }
        #expect(lib.runs().count == 6 && lib.sessions().count == 1)
        var again = 0, failed = 0
        for await s in batch.steps(skipping: .init(runs: lib.runs(), sessions: lib.sessions())) {
            if case .alreadyHere = s.outcome { again += 1 } else { failed += 1 }
        }
        #expect(again == 7 && failed == 1)
        // Even without being told, nothing you changed is written over.
        var mine = lib.runs()[0]; mine.name = "Mine"
        try lib.save(mine)
        for await s in batch.steps() { if case .brought(let i) = s.outcome { #expect(try !lib.add(i)) } }
        #expect(lib.runs().count == 6 && lib.runs()[0].name == "Mine")
    }

    @Test func itWaitsToBeAskedAndStopsWhenTold() async throws {
        let rows = (1...500).map { Self.run($0, "Aug 12, 2020, 12:00:00 PM", file: "activities/\($0).gpx") }, one = Make.gpx(Make.fixes(60))
        let batch = try Self.batch(Make.zip([("activities.csv", Self.csv(rows))] + (1...500).map { ("activities/\($0).gpx", one) }))
        let task = Task { var n = 0; for await _ in batch.steps() { n += 1; if n == 5 { withUnsafeCurrentTask { $0?.cancel() } } }; return n }
        #expect(await task.value <= 6)
    }

    static let german: [String] = {
        var h = head
        for (i, n) in [0: "Aktivitäts-ID", 1: "Aktivitätsdatum", 2: "Name der Aktivität", 3: "Aktivitätsart", 4: "Aktivitätsbeschreibung", 5: "Verstrichene Zeit", 6: "Distanz", 7: "Max. Herzfrequenz", 8: "Relative Leistung", 9: "Arbeitsweg", 10: "Private Notiz", 11: "Ausrüstung", 12: "Dateiname", 13: "Gewicht", 14: "Radgewicht", 15: "Verstrichene Zeit", 16: "Bewegungszeit", 17: "Distanz", 30: "Max. Herzfrequenz", 31: "Durchschnittliche Herzfrequenz", 43: "Empfundene Anstrengung"] { h[i] = n }
        return h
    }()

    @Test func anotherLanguage() async throws {
        let list = Self.csv([
            Self.run(1, "12.08.2020, 12:00:00", type: "Lauf", more: [6: "5,01", 10: "Privat", 43: "6"]),
            Self.run(2, "13. Aug. 2020, 07:30:00", type: "Traillauf im Wald", file: "activities/2.gpx"),
            Self.run(3, "14.08.2020, 07:30:00", type: "Radfahrt", file: "activities/3.fit"),
            Self.run(4, "15.08.2020, 07:30:00", type: "Schwimmen"),
            [0: "5", 1: "16.08.2020, 07:30:00", 2: "Beine", 3: "Krafttraining", 15: "1800"],
        ], head: Self.german, end: "\r\n")
        let b = try Self.batch(Make.zip([("activities.csv", list), ("activities/2.gpx", Make.gpx(Make.fixes(600))), ("activities/3.fit", FITMaker.run(Make.fixes(300), sport: 2).file())]))
        #expect(b.count.runs == 1 && b.count.sessions == 1 && b.count.unsure == 2 && b.count.others == ["Schwimmen": 1])
        var items: [Import.Item] = [], others: [String] = []
        for await s in b.steps() {
            if case .brought(let i) = s.outcome { items.append(i) }
            if case .other(let n) = s.outcome { others.append(n) }
        }
        #expect(items.map(\.key) == ["strava:1", "strava:2", "strava:5"] && others == ["Radfahrt"])
        guard case .run(let r) = items[0] else { return }
        #expect(r.run.told == .init(distance: 5012.300048828125, moving: 1500, elapsed: 1600, climb: 31.5, averageRate: 152, highestRate: 181))
        #expect(r.run.note == "Privat" && r.run.effort == 6 && r.run.start.timeIntervalSince1970 == Make.noon)
    }

    @Test func anOldExportWithFewerColumns() throws {
        // One distance, in kilometers.
        let old = "Activity ID,Activity Date,Activity Name,Activity Type,Activity Description,Elapsed Time,Distance,Relative Effort,Commute,Activity Gear,Filename\n7,\"Aug 12, 2020, 12:00:00 PM\",Old,Run,,1500,5.01,,false,,\n"
        let r = try StravaRow.all(Data(old.utf8)).rows[0]
        #expect(r.distance == 5010 && r.elapsed == 1500 && r.moving == nil && r.file == nil)
        // The first highest heart rate is the one to believe.
        let new = try StravaRow.all(Self.csv([Self.run(1, "", more: [7: "177"])])).rows[0]
        #expect(new.highestRate == 177 && new.averageRate == 152)
    }

    @Test func linesThatMakeNoSense() throws {
        let good = String(decoding: Self.csv([Self.run(1, "Aug 12, 2020, 12:00:00 PM")]), as: UTF8.self)
        let all = try StravaRow.all(Data((good + "\n\n,,,\nnot a number,x,y,Run\n12\n" + Self.row(Self.run(1, "x", name: "Again")) + "\n" + Self.row(Self.run(2, "Aug 12, 2020", file: "../../secret", more: [15: "abc", 16: "-5", 17: "NaN"]))).utf8))
        #expect(all.rows.map(\.id) == ["1", "2"] && all.broken == 3 && all.rows[0].name == "Morning Run")
        #expect(all.rows[1].file == nil && all.rows[1].date == nil && all.rows[1].distance == nil && all.rows[1].elapsed == nil && all.rows[1].moving == nil)
        for bad in ["", "a,b", "\n\n\n"] { #expect(throws: Import.Problem.noList) { try StravaRow.all(Data(bad.utf8)) } }
        #expect(Zip.safe("activities/../messages.csv") == nil)
    }

    @Test(arguments: [
        ("Aug 12, 2020, 12:00:00 PM", 0.0), ("Aug 12, 2020, 12:00:00\u{202F}PM", 0), ("Aug 12, 2020, 12:00:00 AM", -43_200), ("Aug 12, 2020, 1:05:09 PM", 3909), ("12 Aug 2020, 12:00:00", 0), ("12.08.2020, 12:00:00", 0),
        ("12 août 2020 à 12:00:00", 0), ("12 ago 2020, 12:00:00", 0), ("12 de ago. de 2020, 12:00:00", 0), ("12/08/2020, 12:00:00", 0), ("2020/08/12 12:00:00", 0), ("2020年8月12日 12:00:00", 0), ("12 авг. 2020 г., 12:00:00", 0),
        ("12 sie 2020, 12:00:00", 0), ("2020-08-12 12:00:00", 0), ("8/13/2020, 12:00:00 PM", 86_400), ("Sept 12, 2020, 12:00:00 PM", 31 * 86_400),
    ]) func dates(_ text: String, _ off: Double) { #expect(StravaRow.date(text) == Make.noon + off) }

    @Test func datesThatAreNot() { for s in ["", "yesterday", "Aug 2020", "99.99.2020, 12:00:00", "1 2 3 4 5 6", String(repeating: "9", count: 60)] { #expect(StravaRow.date(s) == nil) } }

    @Test func numbers() {
        #expect(StravaRow.number("5012.3") == 5012.3 && StravaRow.number("5,01") == 5.01 && StravaRow.number("1.234,5") == 1234.5 && StravaRow.number("1,234.5") == 1234.5 && StravaRow.number("1 234,5") == 1234.5)
        for s in ["", "x", "inf", "nan", ",", "1,2,3x"] { #expect(StravaRow.number(s) == nil) }
    }

    @Test func csv() {
        func rows(_ s: String) -> [[String]] { Array(CSV(Data(s.utf8))) }
        #expect(rows("a,b\n1,2") == [["a", "b"], ["1", "2"]] && rows("a,b\r\n1,2\r\n") == [["a", "b"], ["1", "2"]] && rows("a,b\r1,2\r") == [["a", "b"], ["1", "2"]])
        #expect(rows("\"a,\"\"b\"\"\n c\",,\"\"\nd") == [["a,\"b\"\n c", "", ""], ["d"]])
        #expect(rows("\u{FEFF}a;b;c\n1,5;2;3") == [["a", "b", "c"], ["1,5", "2", "3"]])
        #expect(rows("a\"b\",c") == [["a\"b\"", "c"]] && rows("\"a\"b,c") == [["ab", "c"]] && rows("\"never closed\na,b") == [["never closed\na,b"]] && rows("\"") == [])
        #expect(rows("") == [] && rows("\n\n") == [] && rows(",") == [["", ""]])
        #expect(rows(String(repeating: ",", count: 100_000)).first?.count == 500)
        #expect(Array(CSV("é,ü\n1,2".data(using: .utf16)!)) == [["é", "ü"], ["1", "2"]])
    }

    @Test func looseFiles() async throws {
        let files = [("day/a.gpx", Make.gpx(Make.fixes(300))), ("day/b.FIT", FITMaker.run(Make.fixes(300, from: Make.noon + 9000)).file()), ("c.fit.gz", try Make.gzip(FITMaker.run(Make.fixes(300), sport: 2).file())), ("d.tcx", Data("no".utf8)), ("notes.txt", Data("x".utf8)), ("__MACOSX/day/._a.gpx", Data([0]))]
        let b = try Self.batch(Make.zip(files))
        #expect(!b.isStrava && b.count.unsure == 4)
        var said: [String] = []
        for await s in b.steps() {
            switch s.outcome {
            case .brought(let i): said.append(i.name.hasSuffix("Run") || i.name == "Loop" ? "run" : i.name)
            case .other(let n): said.append(n)
            case .failed(let n, let why): said.append("\(n) \(why)")
            case .alreadyHere: said.append("here")
            }
        }
        #expect(said == ["run", "run", "a ride", "d.tcx unknown"])
        // One file in a zip of its own opens straight away.
        guard case .items(let one) = try Import.open(Make.zip([files[0]])) else { Issue.record("Not items"); return }
        #expect(try one.map(\.key) == Import.items(in: files[0].1).map(\.key))
        #expect(throws: Import.Problem.unknown) { try Import.open(Make.zip([("notes.txt", Data([1]))])) }
        #expect(throws: Import.Problem.unknown) { try Import.open(Make.folder()) }
        #expect(throws: Import.Problem.cannotOpen) { try Import.open(URL(filePath: "/nowhere")) }
    }
}

// MARK: The same run twice

@Suite struct ImportSameRunTests {
    func outline(_ start: Double, _ elapsed: Double, _ distance: Double) -> Import.Outline { .init(start: Date(timeIntervalSince1970: Make.noon + start), elapsed: elapsed, distance: distance) }

    @Test func sameRun() {
        let a = outline(0, 1800, 6000)
        #expect(Import.sameRun(a, outline(4, 1790, 6080)) && Import.sameRun(a, outline(-30, 1900, 5700)) && Import.sameRun(a, outline(0, 1800, 0)))
        #expect(!Import.sameRun(a, outline(1800, 1800, 6000)) && !Import.sameRun(a, outline(0, 1800, 9000)) && !Import.sameRun(a, outline(900, 1800, 6000)) && !Import.sameRun(a, outline(86_400, 1800, 6000)))
        // A warm-up recorded on its own isn't the long run it was part of.
        #expect(!Import.sameRun(outline(0, 600, 2000), outline(0, 5400, 18_000)))
        // Typed in by hand, with a start and nothing else.
        #expect(Import.sameRun(outline(20, 0, 6000), a) && !Import.sameRun(outline(4000, 0, 6000), a))
    }

    @Test func fromTwoPlaces() throws {
        let fixes = Make.fixes(900), a = try run(Make.gpx(fixes)), b = try run(FITMaker.run(fixes).file())
        #expect(a.run.id != b.run.id && Import.sameRun(.init(a), .init(b)))
        #expect(Import.sameRun(.init(a), .init(b.run, Digest(b.run, track: Track(b.fixes), beats: b.beats))))
    }

    @Test func idsStayTheSameForever() { #expect(Import.id(for: "strava:101") == Import.id(for: "strava:101") && Import.id(for: "strava:101") != Import.id(for: "strava:102")) }
}

// MARK: Backups

@Suite struct ImportBackupTests {
    func full() throws -> Library {
        let lib = Library(Make.folder().appending(path: "Library"))
        for i in 0..<3 { try lib.save(Run(name: "Run \(i)", start: Date(timeIntervalSince1970: Double(i) * 1e5), source: .phone), fixes: Make.fixes(200), beats: [Beat(time: 1, rate: 100)]) }
        try lib.save(GymSession(name: "Legs", start: Date(timeIntervalSince1970: 5)))
        try lib.delete(run: lib.runs()[2].id)
        try lib.keep([["id": "a", "name": "One"], ["id": "b", "name": "Two"]], "routines")
        try lib.keep(["units": "metric"], "settings")
        return lib
    }
    func zipped(_ lib: Library) throws -> URL { let u = Make.folder().appending(path: Backup.name()); try Backup.write(lib, to: u); return u }
    /// Every file and what's in it.
    func everything(_ lib: Library) throws -> [String: Data] {
        var out: [String: Data] = [:]
        for case let n as String in FileManager.default.enumerator(atPath: lib.root.path)! { if let d = try? Data(contentsOf: lib.root.appending(path: n)) { out[n] = d } }
        return out
    }

    @Test func itsName() { #expect(Backup.name(Date(timeIntervalSince1970: Make.noon)).hasPrefix("Chalk 2020-08-1") && Backup.name().hasSuffix(".zip")) }

    @Test func aNewPhone() throws {
        let lib = try full(), url = try zipped(lib)
        guard case .backup(let b) = try Import.open(url) else { Issue.record("Not a backup"); return }
        #expect(b.runs == 2 && b.sessions == 1 && abs(b.made.timeIntervalSinceNow) < 60)
        let new = Library(Make.folder().appending(path: "New")), r = try b.restore(into: new)
        #expect(r.runs == 2 && r.sessions == 1 && r.alreadyHere == 0 && r.unreadable == 0)
        #expect(try everything(new).keys.sorted() == everything(lib).keys.sorted())
        #expect(try everything(new) == everything(lib))
        // Doing it again changes nothing.
        let again = try b.restore(into: new)
        #expect(again.runs == 0 && again.alreadyHere == 3)
        #expect(try everything(new) == everything(lib))
        #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path) == [url.lastPathComponent])
    }

    @Test func mergingKeepsBothSides() throws {
        let lib = try full(), backup = try Backup(zipped(lib))
        var changed = lib.runs()[0]; changed.name = "Changed since"
        try lib.save(changed)
        let extra = Run(name: "Newer", start: .now, source: .phone)
        try lib.save(extra)
        try lib.delete(run: lib.runs().last!.id)
        try lib.keep([["id": "b", "name": "Two, mine"], ["id": "c", "name": "Three"]], "routines")
        try lib.keep(["units": "imperial"], "settings")

        let r = try backup.restore(into: lib)
        #expect(r.runs == 1 && r.alreadyHere == 2)
        #expect(Set(lib.runs().map(\.name)) == ["Changed since", "Newer", "Run 1"])
        #expect(lib.load([[String: String]].self, "routines")?.map { $0["name"]! } == ["Two, mine", "Three", "One"])
        #expect(lib.load([String: String].self, "settings") == ["units": "imperial"])

        _ = try backup.restore(into: lib, keeping: .backup)
        #expect(Set(lib.runs().map(\.name)) == ["Run 2", "Newer", "Run 1"] && lib.fixes(changed.id).count == 201)
        #expect(lib.load([[String: String]].self, "routines")?.map { $0["name"]! } == ["One", "Two", "Three"])
        #expect(lib.load([String: String].self, "settings") == ["units": "metric"])
    }

    @Test func aCutRunCanStillGoBackAfterARestore() throws {
        let lib = try full(), runs = lib.runs(), id = runs[0].id, whole = lib.fixes(id)
        try lib.keepFirst(id)
        try lib.save(runs[0], fixes: Array(whole.dropFirst(5)), beats: lib.beats(id))
        let b = try Backup(zipped(lib)), new = Library(Make.folder().appending(path: "New"))
        #expect(b.runs == runs.count)
        #expect(try b.restore(into: new).runs == runs.count)
        #expect(new.fixes(id).count == whole.count - 5 && new.first(id)?.fixes.count == whole.count)
    }

    @Test func aDamagedBackupTouchesNothing() throws {
        let lib = try full(), url = try zipped(lib), good = try Data(contentsOf: url), new = try full(), before = try everything(new)
        for change in [good.count / 3, good.count / 2, good.count * 2 / 3] {
            var bad = good
            for i in change..<(change + 30) { bad[i] ^= 0x55 }
            try bad.write(to: url)
            #expect(throws: (any Error).self) { try Backup(url).restore(into: new, keeping: .backup) }
            #expect(try everything(new) == before)
        }
        try good.prefix(good.count / 2).write(to: url)
        #expect(throws: Import.Problem.cutShort) { try Backup(url) }
        // Nothing is left lying around beside the library.
        #expect(try FileManager.default.contentsOfDirectory(atPath: new.root.deletingLastPathComponent().path) == ["Library"])
    }

    @Test func backupsThatShouldNotOpen() throws {
        let label = Data(#"{"version":1,"made":0,"runs":0,"sessions":0}"#.utf8)
        #expect(throws: Import.Problem.unsafe) { try Backup(Make.zip([("chalk-backup.json", label), ("../../evil", Data([1]))])) }
        #expect(throws: Import.Problem.unsafe) { try Backup(Make.zip([("chalk-backup.json", label), ("Gym/a.json", Data([1])), ("gym/A.json", Data([2]))])) }
        #expect(throws: Import.Problem.newerBackup) { try Backup(Make.zip([("chalk-backup.json", Data(#"{"version":2,"stuff":[]}"#.utf8))])) }
        #expect(throws: Import.Problem.notABackup) { try Backup(Make.zip([("other.json", label)])) }
    }

    @Test func aBrokenRunIsLeftOutAndTheRestComesBack() throws {
        let lib = try full(), id = lib.runs()[0].id
        try Data("{".utf8).write(to: lib.folder(id).appending(path: "run.json"))
        let new = Library(Make.folder().appending(path: "New")), r = try Backup(zipped(lib)).restore(into: new)
        #expect(r.runs == 1 && r.unreadable == 1 && new.runs().count == 1)
    }

    @Test func zippedAgainInsideAFolder() throws {
        let lib = try full(), zip = try Zip(zipped(lib))
        let again = try Make.zip(zip.entries.map { ("Chalk 2026/" + $0.name, try zip.data($0)) } + [("__MACOSX/Chalk 2026/._x", Data([1]))]), new = Library(Make.folder().appending(path: "New"))
        #expect(try Backup(again).restore(into: new).runs == 2)
        #expect(new.runs() == lib.runs())
    }

    @Test func writingOverAnOldOneAndAnEmptyLibrary() throws {
        let lib = try full(), url = try zipped(lib)
        try lib.delete(run: lib.runs()[0].id)
        var seen: [Double] = []
        try Backup.write(lib, to: url) { seen.append($0) }
        #expect(try Backup(url).runs == 1)
        #expect(seen == seen.sorted() && seen.last == 1)
        let empty = Library(Make.folder().appending(path: "Nothing")), b = try Backup(zipped(empty))
        #expect(b.runs == 0)
        #expect(try b.restore(into: lib) == .init())
        #expect(lib.runs().count == 1)
        // A backup kept inside the library doesn't swallow itself.
        let inside = lib.root.appending(path: "mine.zip")
        try Backup.write(lib, to: inside); try Backup.write(lib, to: inside)
        #expect(try !Zip(inside).entries.contains { $0.name == "mine.zip" })
    }
}

// MARK: Rubbish

/// None of these check an answer. They only have to come back, in good time, without falling over.
@Suite(.timeLimit(.minutes(2))) struct ImportFuzzTests {
    static func noise(_ n: Int, _ dice: inout SplitMix) -> Data { Data((0..<n).map { _ in UInt8.random(in: 0...255, using: &dice) }) }

    /// The real thing with a few bytes changed, cut or repeated.
    static func worn(_ data: Data, _ dice: inout SplitMix) -> Data {
        var d = data
        for _ in 0..<Int.random(in: 1...8, using: &dice) {
            guard d.count > 4 else { break }
            let i = Int.random(in: 0..<d.count, using: &dice)
            switch Int.random(in: 0..<6, using: &dice) {
            case 0, 1: d[i] = UInt8.random(in: 0...255, using: &dice)
            case 2: d[i] = [0, 1, 0x7F, 0x80, 0xFE, 0xFF].randomElement(using: &dice)!
            case 3: for j in i..<min(d.count, i + 8) { d[j] = 0xFF }
            case 4: d = Data(d.prefix(i))
            default: d = Data(d.prefix(i) + d[max(0, i - 40)..<i] + d.suffix(d.count - i))
            }
        }
        return d
    }

    @Test func fit() {
        var dice = SplitMix(state: 11)
        let head = Data([12, 0x10, 0, 0, 0, 0, 0, 0] + Array(".FIT".utf8))
        let good = [FITMaker.run(Make.fixes(30)).file(), FITMaker.run(Make.fixes(30), isBig: true, extras: [3], pause: (5, 9)).file()]
        for i in 0..<6000 {
            _ = try? Import.items(in: head + Self.noise(Int.random(in: 0...400, using: &dice), &dice))
            _ = try? Import.items(in: Self.worn(good[i % 2], &dice))
        }
    }

    /// Every number as big as a number can be, in places that expect a small one.
    @Test(arguments: [1e300, -1e300, 4e9, 1e19, 0.5]) func numbersThatCannotBe(_ x: Double) throws {
        for (message, fields) in [(18, [253, 2, 7, 8, 9, 16, 17, 22, 193]), (19, [253, 9, 7, 24]), (20, [253, 0, 1, 2, 3, 5, 6, 31, 73, 78]), (21, [253, 0, 1]), (34, [253, 5]), (225, [254, 6, 0, 3, 4, 5, 7])] {
            var f = FITMaker.run(Make.fixes(100))
            // Two calls the same: one with a real time and one without.
            for skip in [[], [fields[0]]] {
                let left = fields.filter { !skip.contains($0) }
                f.body.append(contentsOf: [0x43, 0, 0, UInt8(message), 0, UInt8(left.count)] + left.flatMap { [UInt8($0), 8, 0x89] })
                f.body.append(3)
                for _ in left { withUnsafeBytes(of: x.bitPattern.littleEndian) { f.body.append(contentsOf: $0) } }
                f.say(18, [(253, FITMaker.time(Make.noon + 100)), (2, FITMaker.time(Make.noon)), (5, .u8(10)), (6, .u8(20)), (7, .u32(100_000))])
            }
            for item in (try? Import.items(in: f.file())) ?? [] { try sane(item) }
        }
        let big = "\(x)"
        for type in ["Run", "Weight Training"] {
            var cells = Dictionary(uniqueKeysWithValues: (0..<100).map { ($0, big) })
            cells[0] = "1"; cells[1] = "Aug 12, 2020, 12:00:00 PM"; cells[3] = type; cells[12] = ""
            for row in try StravaRow.all(ImportStravaTests.csv([cells])).rows { if let item = try? row.recording(nil, problem: nil).item(key: row.key, source: .strava, fallback: row.date) { try sane(item) } }
        }
        let tcx = String(decoding: ImportXMLTests.tcx(laps: [(100, 60, "Manual"), (50, 60, "Manual")], positions: false), as: UTF8.self)
        for tag in ["TotalTimeSeconds", "DistanceMeters", "Value"] {
            let t = tcx.replacingOccurrences(of: "<\(tag)>[^<]*<", with: "<\(tag)>\(big)<", options: .regularExpression)
            for item in (try? Import.items(in: Data(t.utf8))) ?? [] { try sane(item) }
        }
    }

    /// Nothing that comes in may be a number a screen can't show.
    private func sane(_ item: Import.Item) throws {
        let years = Date(timeIntervalSince1970: 0)...Date(timeIntervalSince1970: 5e9)
        #expect(years.contains(item.start))
        switch item {
        case .run(let b):
            let d = Digest(b.run, track: Track(b.fixes, pauses: b.run.pauses), beats: b.beats)
            #expect(d.distance <= 1e6 && d.elapsed <= 7 * 86400 && d.moving <= 7 * 86400 && (d.highestRate ?? 0) <= 250 && d.up <= 50_000)
            _ = try JSONEncoder().encode(b.run)
        case .gym(let g):
            #expect(g.session.length <= 7 * 86400 && g.session.volume.isFinite && g.session.blocks.flatMap(\.lifts).allSatisfy { $0.done.map(years.contains) ?? true && $0.seconds ?? 0 <= 86_400 })
            _ = try JSONEncoder().encode(g.session)
        }
    }

    /// The most a small file can ask for: messages of one byte each, and readings as small as they come.
    @Test func fitThatAsksForALot() {
        var f = FITMaker()
        f.define(0, 99, [])
        f.body.append(Data(count: 2_000_000))
        #expect(throws: (any Error).self) { try Import.items(in: f.file()) }
        f = FITMaker()
        f.say(21, [(253, FITMaker.time(Make.noon)), (0, .u8(0)), (1, .u8(0))])
        f.define(0, 20, [(3, .u8(0))])
        f.body.append(Data((0..<3_200_000).map { $0 % 2 == 0 ? 0 : 100 }))
        #expect(throws: Import.Problem.tooBig) { try Import.items(in: f.file()) }
        // The timer going on and off all day.
        f = FITMaker.run(Make.fixes(3000), hasSession: false)
        f.define(2, 21, [(253, .u32(0)), (0, .u8(0)), (1, .u8(0))])
        for i in 0..<100_000 { f.write(2, [FITMaker.time(Make.noon + Double(i)), .u8(0), .u8(i % 2)]) }
        _ = try? Import.items(in: f.file())
    }

    @Test func zip() throws {
        var dice = SplitMix(state: 12)
        let good = try Data(contentsOf: Make.zip([("activities.csv", ImportStravaTests.csv([ImportStravaTests.run(1, "Aug 12, 2020, 12:00:00 PM", file: "activities/1.gpx")])), ("activities/1.gpx", Make.gpx(Make.fixes(20))), ("empty", Data())]))
        let url = Make.folder().appending(path: "x.zip"), out = Make.folder()
        for i in 0..<3000 {
            try (i % 3 == 0 ? Data([0x50, 0x4B, 3, 4]) + Self.noise(200, &dice) + good.suffix(22) : Self.worn(good, &dice)).write(to: url)
            _ = try? Import.open(url)
            guard let zip = try? Zip(url) else { continue }
            for e in zip.entries {
                if let d = try? zip.data(e) { #expect(d.count == e.size) }
                try? zip.unpack(e, into: out.appending(path: "\(i)"))
            }
        }
    }

    @Test func gzip() throws {
        var dice = SplitMix(state: 13)
        let good = try Make.gzip(Make.gpx(Make.fixes(20)), name: "a")
        for _ in 0..<5000 {
            _ = try? Gzip.unpack(Self.worn(good, &dice))
            _ = try? Gzip.unpack(Data([0x1F, 0x8B, 8]) + Self.noise(60, &dice))
        }
    }

    @Test func csv() async throws {
        var dice = SplitMix(state: 14)
        let good = ImportStravaTests.csv((1...6).map { ImportStravaTests.run($0, "Aug 12, 2020, 12:00:00 PM", more: [4: "a \"b\"\nc"]) }), letters = Array(",,,\"\"\n\r;0189.-ab \u{FF}".utf8)
        for i in 0..<4000 {
            for d in [Self.worn(good, &dice), Data((0..<Int.random(in: 0...300, using: &dice)).map { _ in letters.randomElement(using: &dice)! }), Self.noise(200, &dice)] {
                var cells = 0
                for row in CSV(d) { cells += row.count }
                #expect(cells <= d.count + 1)
                if i % 4 == 0 { for row in (try? StravaRow.all(d))?.rows ?? [] { _ = try? row.recording(nil, problem: nil).item(key: row.key, source: .strava, fallback: row.date) } }
            }
        }
    }

    @Test func xml() {
        var dice = SplitMix(state: 15)
        let good = [Make.gpx(Make.fixes(20), breaks: [5]), ImportXMLTests.tcx(laps: [(100, 10, "Manual"), (50, 10, "Manual")])]
        for i in 0..<4000 { _ = try? Import.items(in: Self.worn(good[i % 2], &dice)) }
        for tag in ["<gpx>", "<gpx><trk>"] { _ = try? Import.items(in: Data((tag + String(repeating: "<a>", count: 300_000)).utf8)) }
    }

    @Test func dates() {
        var dice = SplitMix(state: 16)
        let letters = Array("0123456789-:TZ+. ,/APMaugé年")
        for _ in 0..<20_000 {
            let s = String((0..<Int.random(in: 0...30, using: &dice)).map { _ in letters.randomElement(using: &dice)! })
            _ = Clock.iso(s); _ = StravaRow.date(s); _ = StravaRow.number(s); _ = Recording.Sport.named(s)
        }
    }
}
