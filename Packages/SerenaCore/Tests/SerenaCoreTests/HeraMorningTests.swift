import Foundation
import Testing
@testable import SerenaCore

/// Hera → Serena morning file: who sends the message about the night. Invented example data only.
private func morningAt(_ text: String) -> Date { ExchangeDate.parse(text)! }

/// The evening after the fixture's `writtenAt` (2026-12-22T21:10:00+01:00).
private let morningNow = morningAt("2026-12-23T06:40:00+01:00")

private func morningJSON(_ text: String) -> Data { Data(text.utf8) }

private func decision(_ text: String, now: Date = morningNow) -> HeraMorningDecision {
    HeraMorningReader.decide(.data(morningJSON(text)), now: now)
}

/// A fresh file with `sends` as given (raw JSON).
private func sends(_ value: String) -> String {
    #"{"sends":\#(value),"source":"hera","v":1,"writtenAt":"2026-12-22T21:10:00+01:00"}"#
}

@Suite("Hera morning file")
struct HeraMorningTests {
    func fixtureData() throws -> Data {
        let root = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try Data(contentsOf: root.appendingPathComponent("hera/morning.json"))
    }

    @Test func fixtureSaysHeraSends() throws {
        let data = try fixtureData()
        let file = try #require(HeraMorningReader.parse(data))
        #expect(file == HeraMorningFile(sends: true, sentAt: morningAt("2026-12-23T06:54:00+01:00"), sentDay: "2026-12-23",
                                        source: "hera", v: 1, writtenAt: morningAt("2026-12-22T21:10:00+01:00")))
        #expect(HeraMorningReader.decide(file, now: morningNow) == .heraSends)
        #expect(HeraMorningReader.decide(.data(data), now: morningNow) == .heraSends)
    }

    @Test func missingOrFalseMeansSerenaSends() {
        #expect(HeraMorningReader.decide(.missing, now: morningNow) == .serenaSends)
        #expect(HeraMorningReader.decide(nil, now: morningNow) == .serenaSends)
        #expect(decision(sends("true")) == .heraSends)
        #expect(decision(sends("false")) == .serenaSends)
        #expect(decision(sends("null")) == .serenaSends)
        #expect(decision(#"{"source":"hera","writtenAt":"2026-12-22T21:10:00+01:00"}"#) == .serenaSends)
    }

    @Test func unreadableIsUnknown() {
        // Root reads every file on Linux, so the locked-file case is the injected read result.
        #expect(HeraMorningReader.decide(.unreadable, now: morningNow) == .unknown)
    }

    @Test func threeDaysIsTheLimit() {
        let written = morningAt("2026-12-22T21:10:00+01:00")
        let text = sends("true")
        #expect(decision(text, now: written.addingTimeInterval(3 * 86_400)) == .heraSends)
        #expect(decision(text, now: written.addingTimeInterval(3 * 86_400 + 60)) == .serenaSends)
        #expect(decision(#"{"sends":true,"source":"hera","v":1}"#) == .serenaSends)
        #expect(decision(#"{"sends":true,"writtenAt":"gestern"}"#) == .serenaSends)
        // A stamp far in the future says nothing about today either.
        #expect(decision(text, now: written.addingTimeInterval(-3 * 86_400)) == .heraSends)
        #expect(decision(text, now: written.addingTimeInterval(-3 * 86_400 - 60)) == .serenaSends)
    }

    @Test func emptySentDayStillMeansHeraSends() {
        let text = #"{"sends":true,"sentAt":"","sentDay":"","source":"hera","v":1,"writtenAt":"2026-12-22T21:10:00+01:00"}"#
        #expect(HeraMorningReader.parse(morningJSON(text))?.sentDay == "")
        #expect(decision(text) == .heraSends)
    }

    /// `sends` counts only as a JSON boolean: a number or text would hide a bug in Hera and silence Serena.
    @Test func sendsIsAStrictBool() {
        for value in ["1", "0", #""true""#, #""yes""#, "{}", "[true]"] {
            #expect(decision(sends(value)) == .serenaSends, "\(value)")
            #expect(HeraMorningReader.parse(morningJSON(sends(value)))?.sends == nil, "\(value)")
        }
        // The rest of the file still reads.
        #expect(HeraMorningReader.parse(morningJSON(sends("1")))?.writtenAt == morningAt("2026-12-22T21:10:00+01:00"))
    }

    @Test func datesWithZOrFractionsRead() {
        #expect(decision(#"{"sends":true,"source":"hera","writtenAt":"2026-12-22T20:10:00Z"}"#) == .heraSends)
        #expect(decision(#"{"sends":true,"source":"hera","writtenAt":"2026-12-22T21:10:00.250+01:00"}"#) == .heraSends)
        let file = HeraMorningReader.parse(morningJSON(#"{"sends":true,"sentAt":"2026-12-23T05:54:00.5Z"}"#))
        #expect(file?.sentAt == morningAt("2026-12-23T06:54:00+01:00").addingTimeInterval(0.5))
    }

    @Test func unknownFieldsAndANewerVersionAreIgnored() {
        let text = #"{"sends":true,"source":"hera","v":2,"writtenAt":"2026-12-22T21:10:00+01:00","quiet":{"from":"22:00"},"x":[1]}"#
        #expect(HeraMorningReader.parse(morningJSON(text))?.v == 2)
        #expect(decision(text) == .heraSends)
        // A field of the wrong type reads as missing, the rest stays.
        let odd = #"{"sends":true,"source":"hera","v":"eins","sentDay":7,"writtenAt":"2026-12-22T21:10:00+01:00"}"#
        let file = HeraMorningReader.parse(morningJSON(odd))
        #expect(file?.v == nil)
        #expect(file?.sentDay == nil)
        #expect(decision(odd) == .heraSends)
    }

    @Test func notHerasFileMeansSerenaSends() {
        let big = #"{"sends":true,"source":"hera","writtenAt":"2026-12-22T21:10:00+01:00","pad":""#
            + String(repeating: "x", count: HeraMorning.maxBytes) + #""}"#
        for text in [big, "not json", "", "[]", #"[{"sends":true}]"#, "true",
                     #"{"sends":true,"source":"thalia","writtenAt":"2026-12-22T21:10:00+01:00"}"#] {
            #expect(decision(text) == .serenaSends, "\(text.prefix(40))")
        }
        #expect(HeraMorningReader.parse(morningJSON(big)) == nil)
        #expect(HeraMorningReader.parse(morningJSON(#"{"source":"thalia"}"#)) == nil)
        // A missing source is fine; the case doesn't matter.
        #expect(decision(#"{"sends":true,"writtenAt":"2026-12-22T21:10:00+01:00"}"#) == .heraSends)
        #expect(decision(#"{"sends":true,"source":"Hera","writtenAt":"2026-12-22T21:10:00+01:00"}"#) == .heraSends)
    }

    @Test func readFromAFolder() throws {
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("hera-morning-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: group) }
        // No App Group content, then Hera's folder without the file: Serena sends.
        #expect(HeraMorningReader.load(groupFolder: group) == .missing)
        #expect(HeraMorningReader.read(groupFolder: group, now: morningNow) == .serenaSends)
        try FileManager.default.createDirectory(at: HeraSleep.heraFolder(groupFolder: group), withIntermediateDirectories: true)
        #expect(HeraMorningReader.read(groupFolder: group, now: morningNow) == .serenaSends)

        let url = HeraMorning.fileURL(groupFolder: group)
        #expect(url.path.hasSuffix("/Hera/morning.json"))
        try fixtureData().write(to: url)
        #expect(HeraMorningReader.load(groupFolder: group) == .data(try fixtureData()))
        #expect(HeraMorningReader.read(groupFolder: group, now: morningNow) == .heraSends)
        #expect(HeraMorningReader.read(groupFolder: group, now: morningNow.addingTimeInterval(4 * 86_400)) == .serenaSends)

        try morningJSON(sends("false")).write(to: url)
        #expect(HeraMorningReader.read(groupFolder: group, now: morningNow) == .serenaSends)

        // A big file is read only up to the limit (plus one byte, so it is seen as too big).
        try Data(repeating: 0x20, count: HeraMorning.maxBytes * 4).write(to: url)
        guard case .data(let data) = HeraMorningReader.load(groupFolder: group) else {
            Issue.record("not read")
            return
        }
        #expect(data.count == HeraMorning.maxBytes + 1)
        #expect(HeraMorningReader.read(groupFolder: group, now: morningNow) == .serenaSends)

        // A folder where the file should be can't be read: unknown, not "missing".
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        #expect(HeraMorningReader.load(groupFolder: group) == .unreadable)
    }
}
