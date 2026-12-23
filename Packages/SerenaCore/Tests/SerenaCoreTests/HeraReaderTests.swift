import Foundation
import Testing
@testable import SerenaCore

/// Hera's reader, strict per night and tolerant for the rest, and the folder gate `<group>/Hera`. Inline
/// JSON with invented values only.
@Suite("Hera reader")
struct HeraReaderTests {
    /// A night with every required field. Each argument is a raw JSON value; nil leaves the field out.
    static func night(day: String? = #""2026-12-21""#, score: String? = "81", components: String? = nil) -> String {
        var members: [String] = []
        if let day { members.append(#""day":\#(day)"#) }
        if let score { members.append(#""score":\#(score)"#) }
        if let components { members.append(#""components":\#(components)"#) }
        members += [#""asleepMin":437"#, #""needMin":495"#, #""baseNeedMin":480"#]
        return "{" + members.joined(separator: ",") + "}"
    }

    static func file(_ nights: [String]) -> Data {
        Data(#"{"v":1,"source":"serena","nights":[\#(nights.joined(separator: ","))]}"#.utf8)
    }

    static func read(_ nights: [String]) throws -> HeraSleepRead {
        try HeraSleepReader.read(file(nights)).get()
    }

    static func failure(_ text: String) -> HeraSleepReadError? {
        if case .failure(let error) = HeraSleepReader.read(Data(text.utf8)) { return error }
        return nil
    }

    @Test func nightsMustBeThereAndBeAList() throws {
        #expect(Self.failure(#"{"v":1,"source":"serena"}"#) == .missingField("nights"))
        #expect(Self.failure(#"{"v":1,"source":"serena","tonight":{"day":"2026-12-23","needMin":501,"baseNeedMin":480}}"#)
                == .missingField("nights"))
        for wrong in ["null", "7", #""x""#, "true", "{}", #"{"day":"2026-12-21"}"#] {
            #expect(Self.failure(#"{"v":1,"source":"serena","nights":\#(wrong)}"#) == .wrongType("nights"), "\(wrong)")
        }
        #expect(HeraSleepReadError.missingField("nights").reason == "Das Feld \u{201E}nights\u{201C} fehlt.")
        #expect(HeraSleepReadError.wrongType("nights").reason == "Das Feld \u{201E}nights\u{201C} hat einen falschen Typ.")
        // The version and the source still come first: a newer format may look different altogether.
        #expect(Self.failure(#"{"v":2,"source":"serena"}"#) == .newerVersion(2))
        #expect(Self.failure(#"{"v":0,"source":"serena","nights":7}"#) == .unsupportedVersion(0))
        #expect(Self.failure(#"{"v":1,"source":"thalia","nights":7}"#) == .wrongSource("thalia"))
        #expect(Self.failure(#"{"v":1,"nights":[]}"#) == .missingField("source"))
        // Decoding the type directly refuses the file the same way.
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(HeraSleepFile.self, from: Data(#"{"source":"serena"}"#.utf8))
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(HeraSleepFile.self, from: Data(#"{"source":"serena","nights":{}}"#.utf8))
        }
    }

    @Test func tonightMayBeMissing() throws {
        let empty = try Self.read([])
        #expect(empty.file.nights.isEmpty)
        #expect(empty.file.tonight == nil)
        #expect(empty.skipped.isEmpty)
        let one = try Self.read([Self.night()])
        #expect(one.file.nights.map(\.day) == ["2026-12-21"])
        #expect(one.file.tonight == nil)
        #expect(one.skipped.isEmpty)
    }

    @Test func scoreOutsideZeroToHundredSkipsTheNight() throws {
        let read = try Self.read([
            Self.night(day: #""2026-12-18""#, score: "100"),
            Self.night(day: #""2026-12-19""#, score: "140"),
            Self.night(day: #""2026-12-20""#, score: "-1"),
            Self.night(day: #""2026-12-21""#, score: "0"),
            Self.night(day: #""2026-12-22""#, score: "100.6"),
            // Decimals are rounded first: 99.6 is 100.
            Self.night(day: #""2026-12-23""#, score: "99.6"),
        ])
        #expect(read.file.nights.map(\.day) == ["2026-12-18", "2026-12-21", "2026-12-23"])
        #expect(read.file.nights.map(\.score) == [100, 0, 100])
        #expect(read.skipped == [
            "Nacht 2026-12-19: Schlafwert 140 liegt nicht zwischen 0 und 100.",
            "Nacht 2026-12-20: Schlafwert -1 liegt nicht zwischen 0 und 100.",
            "Nacht 2026-12-22: Schlafwert 101 liegt nicht zwischen 0 und 100.",
        ])
    }

    @Test func scoreThatIsNoNumberSkipsTheNight() throws {
        let read = try Self.read([
            Self.night(day: #""2026-12-14""#, score: #""x""#),
            Self.night(day: #""2026-12-15""#, score: "true"),
            Self.night(day: #""2026-12-16""#, score: "null"),
            Self.night(day: #""2026-12-17""#, score: "{}"),
            Self.night(day: #""2026-12-18""#, score: "[81]"),
            // A number as text still counts, a decimal comma too.
            Self.night(day: #""2026-12-19""#, score: #""81""#),
            Self.night(day: #""2026-12-20""#, score: #""80,6""#),
            Self.night(day: #""2026-12-21""#, score: nil),
        ])
        #expect(read.file.nights.map(\.day) == ["2026-12-19", "2026-12-20"])
        #expect(read.file.nights.map(\.score) == [81, 81])
        #expect(read.skipped == [
            "Nacht 2026-12-14: Schlafwert ist keine Zahl.",
            "Nacht 2026-12-15: Schlafwert ist keine Zahl.",
            "Nacht 2026-12-16: Schlafwert ist keine Zahl.",
            "Nacht 2026-12-17: Schlafwert ist keine Zahl.",
            "Nacht 2026-12-18: Schlafwert ist keine Zahl.",
            "Nacht 2026-12-21: Das Feld \u{201E}score\u{201C} fehlt.",
        ])
    }

    @Test func componentOutsideZeroToHundredOrNoNumberSkipsTheNight() throws {
        let read = try Self.read([
            Self.night(day: #""2026-12-15""#, components: #"{"depth":140}"#),
            Self.night(day: #""2026-12-16""#, components: #"{"duration":82,"latency":-5}"#),
            Self.night(day: #""2026-12-17""#, components: #"{"duration":82,"timing":"x"}"#),
            Self.night(day: #""2026-12-18""#, components: #"{"continuity":false}"#),
            Self.night(day: #""2026-12-19""#, components: #"{"duration":100.5}"#),
            Self.night(day: #""2026-12-20""#, components: "7"),
            Self.night(day: #""2026-12-21""#, components: "[82,78]"),
            // Missing or null parts are "not judged", unknown parts are ignored, text and decimals still count.
            Self.night(day: #""2026-12-22""#,
                       components: #"{"duration":82.4,"continuity":null,"timing":"74","depth":0,"latency":100,"sleepiness":300}"#),
            Self.night(day: #""2026-12-23""#, components: "null"),
            Self.night(day: #""2026-12-24""#, components: "{}"),
        ])
        #expect(read.file.nights.map(\.day) == ["2026-12-22", "2026-12-23", "2026-12-24"])
        #expect(read.file.night("2026-12-22")?.components
                == HeraSleepFile.Components(duration: 82, timing: 74, depth: 0, latency: 100))
        #expect(read.file.night("2026-12-23")?.components == HeraSleepFile.Components())
        #expect(read.file.night("2026-12-24")?.components == HeraSleepFile.Components())
        #expect(read.skipped == [
            "Nacht 2026-12-15: Teilwert \u{201E}depth\u{201C} 140 liegt nicht zwischen 0 und 100.",
            "Nacht 2026-12-16: Teilwert \u{201E}latency\u{201C} -5 liegt nicht zwischen 0 und 100.",
            "Nacht 2026-12-17: Teilwert \u{201E}timing\u{201C} ist keine Zahl.",
            "Nacht 2026-12-18: Teilwert \u{201E}continuity\u{201C} ist keine Zahl.",
            "Nacht 2026-12-19: Teilwert \u{201E}duration\u{201C} 101 liegt nicht zwischen 0 und 100.",
            "Nacht 2026-12-20: Das Feld \u{201E}components\u{201C} hat einen falschen Typ.",
            "Nacht 2026-12-21: Das Feld \u{201E}components\u{201C} hat einen falschen Typ.",
        ])
    }

    @Test func reasonsNameTheDayElseThePosition() throws {
        let read = try Self.read([
            // No day, or no calendar day: the position (counted from 1, every element of the list).
            Self.night(day: nil, score: "140"),
            Self.night(day: #""2026-13-40""#, score: "140"),
            Self.night(day: "20261221"),
            "7",
            Self.night(day: #""2026-12-21""#),
            // A readable day names the night, whatever else is wrong with it.
            #"{"day":"2026-12-22","score":81}"#,
            #"{"day":" 2026-12-23 ","score":81,"asleepMin":"x","needMin":495,"baseNeedMin":480}"#,
            Self.night(day: #""2026-12-24""#, score: "140", components: #"{"depth":"x"}"#),
        ])
        #expect(read.file.nights.map(\.day) == ["2026-12-21"])
        #expect(read.skipped == [
            "Nacht 1: Das Feld \u{201E}day\u{201C} fehlt.",
            "Nacht 2: \u{201E}2026-13-40\u{201C} ist kein Tag (erwartet JJJJ-MM-TT).",
            "Nacht 3: Das Feld \u{201E}day\u{201C} fehlt.",
            "Nacht 4: Kein JSON-Objekt.",
            "Nacht 2026-12-22: Das Feld \u{201E}asleepMin\u{201C} fehlt.",
            "Nacht 2026-12-23: Das Feld \u{201E}asleepMin\u{201C} hat einen falschen Typ.",
            // The first problem is named: the score comes before its parts.
            "Nacht 2026-12-24: Schlafwert 140 liegt nicht zwischen 0 und 100.",
        ])
    }

    @Test func decodingTheTypeSkipsTheSameNights() throws {
        let data = Self.file([
            Self.night(day: #""2026-12-22""#, components: #"{"depth":95}"#),
            Self.night(day: #""2026-12-20""#, score: "140"),
            Self.night(day: #""2026-12-21""#, components: #"{"depth":140}"#),
            Self.night(day: #""2026-12-19""#),
        ])
        let decoded = try JSONDecoder().decode(HeraSleepFile.self, from: data)
        #expect(decoded.nights.map(\.day) == ["2026-12-19", "2026-12-22"])
        #expect(try HeraSleepReader.read(data).get().file == decoded)
        // Out-of-range parts are never clamped into the file.
        #expect(decoded.night("2026-12-22")?.components == HeraSleepFile.Components(depth: 95))
    }

    @Test func heraFolderGate() throws {
        let manager = FileManager.default
        let group = manager.temporaryDirectory.appendingPathComponent("serena-hera-gate-\(UUID().uuidString)", isDirectory: true)
        defer { try? manager.removeItem(at: group) }
        #expect(HeraSleep.heraFolderName == "Hera")
        #expect(HeraSleep.heraFolder(groupFolder: group).lastPathComponent == "Hera")
        let appFolder = HeraSleep.appFolder(groupFolder: group)
        #expect(appFolder.lastPathComponent == "Serena")
        #expect(HeraWriter.fileURL(appFolder: appFolder).path.hasSuffix("/Serena/hera/sleep.json"))
        // No group folder, an empty one, only Serena's folder: Hera isn't set up.
        #expect(!HeraSleep.isHeraSetUp(groupFolder: group))
        try manager.createDirectory(at: group, withIntermediateDirectories: true)
        #expect(!HeraSleep.isHeraSetUp(groupFolder: group))
        let file = HeraSleepFile(appVersion: "1.0.0", generatedAt: "2026-12-22T07:05:00+01:00", timeZone: "Europe/Vienna",
                                 scoreVersion: 2, nights: [
                                     .init(day: "2026-12-22", score: 81, asleepMin: 437, needMin: 495, baseNeedMin: 480,
                                           sleepStart: "2026-12-21T23:12:00+01:00", sleepEnd: "2026-12-22T06:49:00+01:00",
                                           source: "health"),
                                 ])
        #expect(try HeraWriter.write(file, appFolder: appFolder))
        #expect(!HeraSleep.isHeraSetUp(groupFolder: group))
        // A file called "Hera" isn't Hera's folder.
        let hera = HeraSleep.heraFolder(groupFolder: group)
        try Data().write(to: hera)
        #expect(!HeraSleep.isHeraSetUp(groupFolder: group))
        try manager.removeItem(at: hera)

        // What the app does while Hera's folder is missing: the earlier file goes (with the empty hera/ folder).
        #expect(try HeraWriter.remove(appFolder: appFolder))
        #expect(!manager.fileExists(atPath: HeraWriter.fileURL(appFolder: appFolder).path))
        #expect(try !HeraWriter.remove(appFolder: appFolder))

        // Hera's first start creates its folder: from now on Serena writes.
        try manager.createDirectory(at: hera, withIntermediateDirectories: true)
        #expect(HeraSleep.isHeraSetUp(groupFolder: group))
        #expect(try HeraWriter.write(file, appFolder: appFolder))
        #expect(try HeraSleepReader.read(Data(contentsOf: HeraWriter.fileURL(appFolder: appFolder))).get().file == file)
    }
}
