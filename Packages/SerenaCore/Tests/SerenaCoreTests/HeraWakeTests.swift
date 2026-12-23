import Foundation
import Testing
@testable import SerenaCore

/// Serena → Hera wake-up file: invented times only.
private let hwClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

private func hwAt(_ text: String) -> Date { ExchangeDate.parse(text)! }

private func hwText(_ file: HeraWakeFile) throws -> String {
    try String(decoding: HeraWake.encode(file), as: UTF8.self)
}

/// The default plan without any alarm.
private func hwNoAlarms() -> SerenaSettings {
    var settings = SerenaSettings()
    settings.schedule = settings.schedule.map { day in
        var day = day
        day.alarmOn = false
        return day
    }
    return settings
}

@Suite("Hera wake file")
struct HeraWakeFileTests {
    func fixtureData() throws -> Data {
        let root = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        var data = try Data(contentsOf: root.appendingPathComponent("hera/wake.json"))
        // An editor may add a final newline; the file Serena writes has none.
        while data.last == 0x0A || data.last == 0x0D { data.removeLast() }
        return data
    }

    @Test func fixtureBytes() throws {
        let fixture = try fixtureData()
        // The watch alarm stopped at 06:49 on Wed. 23 Dec.; the next regular alarm is Thu. 06:45.
        let state = WakeState(day: "2026-12-23", awakeAt: hwAt("2026-12-23T06:49:00+01:00"), by: .alarmWatch)
        let context = WakeContext(settings: SerenaSettings(), now: hwAt("2026-12-23T06:49:02+01:00"))
        let file = WakeRules.file(state, context: context, clock: hwClock)
        #expect(try HeraWake.encode(file) == fixture)
        #expect(try file.encoded() == fixture)

        let literal = HeraWakeFile(day: "2026-12-23", awakeAt: "2026-12-23T06:49:00+01:00", by: "alarmWatch",
                                   writtenAt: "2026-12-23T06:49:02+01:00", nextAlarm: "2026-12-24T06:45:00+01:00")
        #expect(file == literal)
        #expect(HeraWakeWriter.read(fixture) == literal)
        #expect(literal.awakeDate == hwAt("2026-12-23T06:49:00+01:00"))
        #expect(literal.nextAlarmDate == hwAt("2026-12-24T06:45:00+01:00"))
        #expect(literal.writtenDate == hwAt("2026-12-23T06:49:02+01:00"))
    }

    @Test func exactKeysAndNoHealthValues() throws {
        let fixture = try fixtureData()
        let object = try #require(try JSONSerialization.jsonObject(with: fixture) as? [String: Any])
        #expect(Set(object.keys) == ["v", "source", "day", "awakeAt", "by", "writtenAt", "nextAlarm"])
        let text = String(decoding: fixture, as: UTF8.self)
        #expect(!text.contains("\n"))
        #expect(!text.contains("\\/"))
        for word in ["score", "asleep", "sleepStart", "sleepEnd", "heart", "hrv", "stage", "Min\""] {
            #expect(!text.contains(word))
        }
    }

    @Test func missingValuesAreLeftOut() throws {
        // The evening before, no alarm set: tomorrow, no awakeAt, no by, no nextAlarm – and never null.
        let state = WakeState(day: "2026-12-23", awakeAt: hwAt("2026-12-23T06:49:00+01:00"), by: .button)
        let evening = WakeContext(settings: hwNoAlarms(), now: hwAt("2026-12-23T21:00:00+01:00"))
        let file = WakeRules.file(state, context: evening, clock: hwClock)
        #expect(try hwText(file) == #"{"day":"2026-12-24","source":"serena","v":1,"writtenAt":"2026-12-23T21:00:00+01:00"}"#)
        #expect(try !hwText(file).contains("null"))

        // A cleared morning keeps its day but not the wake-up.
        let cleared = WakeState(day: "2026-12-23", clearedAt: hwAt("2026-12-23T06:46:00+01:00"))
        let morning = WakeContext(settings: SerenaSettings(), now: hwAt("2026-12-23T06:47:00+01:00"))
        #expect(try hwText(WakeRules.file(cleared, context: morning, clock: hwClock))
            == #"{"day":"2026-12-23","nextAlarm":"2026-12-24T06:45:00+01:00","source":"serena","v":1,"writtenAt":"2026-12-23T06:47:00+01:00"}"#)
    }

    @Test func stampsCarryTheOffsetWithoutFractions() throws {
        // Winter +01:00, summer +02:00; a sign's fraction of a second never reaches the file.
        let winterAwake = hwAt("2026-12-23T06:49:00+01:00").addingTimeInterval(0.734)
        let winter = WakeRules.file(WakeState(day: "2026-12-23", awakeAt: winterAwake, by: .alarmPhone),
                                    context: WakeContext(settings: SerenaSettings(),
                                                         now: hwAt("2026-12-23T06:49:02+01:00").addingTimeInterval(0.5)),
                                    clock: hwClock)
        #expect(winter.awakeAt == "2026-12-23T06:49:00+01:00")
        #expect(winter.writtenAt == "2026-12-23T06:49:02+01:00")

        // Mon. 22 June 2026 (summer time), alarm 06:45, stopped on the iPhone at 06:47.
        let summer = WakeRules.file(WakeState(day: "2026-06-22", awakeAt: hwAt("2026-06-22T06:47:00+02:00"), by: .alarmPhone),
                                    context: WakeContext(settings: SerenaSettings(), now: hwAt("2026-06-22T06:47:03+02:00")),
                                    clock: hwClock)
        #expect(try hwText(summer)
            == #"{"awakeAt":"2026-06-22T06:47:00+02:00","by":"alarmPhone","day":"2026-06-22","nextAlarm":"2026-06-23T06:45:00+02:00","source":"serena","v":1,"writtenAt":"2026-06-22T06:47:03+02:00"}"#)
        for stamp in [winter.awakeAt, winter.writtenAt, winter.nextAlarm, summer.awakeAt, summer.writtenAt, summer.nextAlarm] {
            let text = try #require(stamp)
            #expect(text.count == 25)
            #expect(!text.contains("."))
        }
    }

    @Test func sixteenKilobytesAtMost() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("serena-hera-wake-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appFolder = root.appendingPathComponent("Serena", isDirectory: true)
        let huge = HeraWakeFile(day: "2026-12-23", by: String(repeating: "x", count: HeraWake.maxBytes),
                                writtenAt: "2026-12-23T06:49:02+01:00")
        #expect(throws: HeraWakeError.self) { try HeraWakeWriter.write(huge, appFolder: appFolder) }
        #expect(!FileManager.default.fileExists(atPath: HeraWakeWriter.fileURL(appFolder: appFolder).path))
        #expect(try HeraWakeWriter.read(HeraWake.encode(huge)) == nil)
    }

    @Test func writerWritesOnChangeAndOnceADay() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("serena-hera-wake-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appFolder = root.appendingPathComponent("Serena", isDirectory: true)
        let url = HeraWakeWriter.fileURL(appFolder: appFolder)
        #expect(url.path.hasSuffix("/Serena/hera/wake.json"))

        let first = HeraWakeFile(day: "2026-12-23", awakeAt: "2026-12-23T06:49:00+01:00", by: "alarmWatch",
                                 writtenAt: "2026-12-23T06:49:02+01:00", nextAlarm: "2026-12-24T06:45:00+01:00")
        #expect(try HeraWakeWriter.write(first, appFolder: appFolder))
        let written = try Data(contentsOf: url)
        #expect(try HeraWake.encode(first) == written)

        // The same content a few minutes later: left alone, writtenAt stays.
        var later = first
        later.writtenAt = "2026-12-23T07:10:00+01:00"
        #expect(try !HeraWakeWriter.write(later, appFolder: appFolder))
        #expect(try Data(contentsOf: url) == written)

        // Changed content (a snooze cleared the wake-up): written.
        var changed = later
        changed.awakeAt = nil
        changed.by = nil
        #expect(try HeraWakeWriter.write(changed, appFolder: appFolder))
        #expect(try HeraWakeWriter.read(Data(contentsOf: url)) == changed)

        // The same content the next local day: written again (heartbeat).
        var heartbeat = changed
        heartbeat.writtenAt = "2026-12-24T00:05:00+01:00"
        #expect(try HeraWakeWriter.write(heartbeat, appFolder: appFolder))
        #expect(try HeraWakeWriter.read(Data(contentsOf: url))?.writtenAt == "2026-12-24T00:05:00+01:00")

        // A broken file on disk is replaced.
        try Data("nope".utf8).write(to: url)
        #expect(try HeraWakeWriter.write(heartbeat, appFolder: appFolder))

        // No temp files left next to it.
        let names = try FileManager.default.contentsOfDirectory(atPath: HeraSleep.folder(appFolder: appFolder).path)
        #expect(names == ["wake.json"])
    }

    @Test func removeKeepsTheFolderWhileSleepIsThere() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("serena-hera-wake-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appFolder = root.appendingPathComponent("Serena", isDirectory: true)
        let folder = HeraSleep.folder(appFolder: appFolder)
        let wake = HeraWakeFile(day: "2026-12-23", writtenAt: "2026-12-23T21:00:00+01:00")
        let sleep = HeraSleepFile(appVersion: "1.0.0", generatedAt: "2026-12-23T21:00:00+01:00", timeZone: "Europe/Vienna",
                                  scoreVersion: 2)
        #expect(try HeraWakeWriter.write(wake, appFolder: appFolder))
        #expect(try HeraWriter.write(sleep, appFolder: appFolder))

        // wake.json goes first: the folder stays for sleep.json.
        #expect(try HeraWakeWriter.remove(appFolder: appFolder))
        #expect(!FileManager.default.fileExists(atPath: HeraWakeWriter.fileURL(appFolder: appFolder).path))
        #expect(FileManager.default.fileExists(atPath: HeraWriter.fileURL(appFolder: appFolder).path))
        #expect(try !HeraWakeWriter.remove(appFolder: appFolder))

        // Then sleep.json: the empty folder goes too, Serena's app folder stays.
        #expect(try HeraWriter.remove(appFolder: appFolder))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(FileManager.default.fileExists(atPath: appFolder.path))

        // The other order: sleep.json first, then wake.json takes the folder with it.
        #expect(try HeraWriter.write(sleep, appFolder: appFolder))
        #expect(try HeraWakeWriter.write(wake, appFolder: appFolder))
        #expect(try HeraWriter.remove(appFolder: appFolder))
        #expect(FileManager.default.fileExists(atPath: folder.path))
        #expect(try HeraWakeWriter.remove(appFolder: appFolder))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func readerRoundTripAndRefusals() throws {
        let file = HeraWakeFile(day: "2026-12-23", awakeAt: "2026-12-23T07:12:00+01:00", by: "opened",
                                writtenAt: "2026-12-23T07:12:30+01:00")
        #expect(try HeraWakeWriter.read(HeraWake.encode(file)) == file)

        // Unknown fields and unknown `by` values are fine.
        let newer = #"{"v":1,"source":"Serena","day":"2026-12-23","awakeAt":"2026-12-23T06:49:00+01:00","by":"somethingNew","seenAt":"x","writtenAt":"2026-12-23T06:49:02+01:00"}"#
        let read = try #require(HeraWakeWriter.read(Data(newer.utf8)))
        #expect(read.by == "somethingNew")
        #expect(read.nextAlarm == nil)

        // Not JSON, not an object, another app's file, missing required fields, empty: nil.
        for text in ["nope", "[]", "", #"{"v":1,"source":"hera","day":"2026-12-23","writtenAt":"2026-12-23T06:49:02+01:00"}"#,
                     #"{"v":1,"source":"serena","writtenAt":"2026-12-23T06:49:02+01:00"}"#,
                     #"{"v":0,"source":"serena","day":"2026-12-23","writtenAt":"2026-12-23T06:49:02+01:00"}"#] {
            #expect(HeraWakeWriter.read(Data(text.utf8)) == nil)
        }
        #expect(HeraWake.date("2026-12-23T05:49:00Z") == hwAt("2026-12-23T06:49:00+01:00"))
        #expect(HeraWake.date("2026-12-23T06:49:00.500+01:00") == hwAt("2026-12-23T06:49:00+01:00").addingTimeInterval(0.5))
        #expect(HeraWake.date("gestern") == nil)
        #expect(HeraWake.date(nil) == nil)
    }
}
