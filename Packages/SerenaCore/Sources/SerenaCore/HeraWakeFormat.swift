import Foundation

// Serena → Hera: the wake-up file, format v1 (agreed with Hera on 2026-12-23).
//
// Reference code for Serena and Hera, like HeraSleepFormat.swift: Foundation only, no types of either app in
// here, every helper with the `HeraWake` prefix, so it can sit next to a copy of HeraSleepFormat.swift (it uses
// `HeraSleep.folder(appFolder:)` from there). Test file:
// Packages/SerenaCore/Tests/SerenaCoreTests/Fixtures/hera/wake.json.
//
//     <group>/Serena/hera/wake.json   written anew on every wake-up sign, every clear and every change of the
//                                     wake plan, atomically, only when the content changed (else once a day as
//                                     a heartbeat); then the Darwin notification `at.binisoft.serena.hera.changed`
//                                     (the same one as for sleep.json)
//
// iPhone only. The same gate as sleep.json: "An Hera liefern" on and `<group>/Hera/` there, else the file is
// removed in the same pass. The same folder, so the same protection (until the first unlock) and the same
// backup exclusion.
//
//     {"awakeAt":"2026-12-23T06:49:00+01:00","by":"alarmWatch","day":"2026-12-23",
//      "nextAlarm":"2026-12-24T06:45:00+01:00","source":"serena","v":1,"writtenAt":"2026-12-23T06:49:02+01:00"}
//
// - `v` 1, `source` "serena".
// - `day`: the wake-up day the file speaks of, "YYYY-MM-DD". From 18:00 on it is tomorrow (or the wake day of
//   the night already open), so in the evening the file names the coming morning without `awakeAt`.
// - `awakeAt?`: the first sign of being up that morning (an earlier one may still replace it in the first five
//   minutes). Left out before any sign, and after a snooze or "Ins Bett" again within three hours.
// - `by?`: what the sign was – `alarmWatch` | `alarmPhone` (the alarm was stopped) | `button` ("Ich bin wach") |
//   `checkIn` | `opened` (Serena opened in the morning) | `watchAnswer` (reserved). Readers ignore values they
//   don't know.
// - `writtenAt`: when Serena wrote the file.
// - `nextAlarm?`: the next alarm that hasn't rung yet – the snooze end while snoozed; not the morning's own alarm
//   once it was stopped (also a smart ring stopped before the wake time); left out without an alarm.
//
// Missing values are left out (never null). Compact JSON, keys sorted, slashes not escaped, no trailing newline.
// Dates: ISO 8601 with the offset, no fractions. At most 16 KB. Readers ignore unknown fields. No Apple Health
// value is ever in the file: only times of signs Serena saw herself and the alarm plan.

/// Constants and helpers of the Hera wake-up file.
public enum HeraWake {
    /// The format version this file reads and writes.
    public static let version = 1
    /// `source` of the file.
    public static let source = "serena"
    public static let fileName = "wake.json"
    /// A file larger than this is neither written nor read.
    public static let maxBytes = 16_384

    /// `<app folder>/hera/wake.json` – the app folder is `<group>/Serena`.
    public static func fileURL(appFolder: URL) -> URL {
        HeraSleep.folder(appFolder: appFolder).appendingPathComponent(fileName)
    }

    /// JSON as the file is written: compact, keys sorted, slashes unescaped (as `HeraSleep.encode`).
    public static func encode(_ file: HeraWakeFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(file)
    }

    /// "2026-12-23T06:49:00+01:00" (also with "Z" or fractions); nil for anything else.
    public static func date(_ text: String?) -> Date? {
        guard let t = text?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: t) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: t)
    }
}

/// The whole wake-up file. Plain strings, so the bytes are exactly what Serena stamped (`DayClock.stamp`).
/// The synthesized coding leaves nil fields out.
public struct HeraWakeFile: Codable, Equatable, Sendable {
    public var v: Int
    /// "serena"
    public var source: String
    /// The wake-up day, "2026-12-23".
    public var day: String
    /// The first sign of being up that morning, ISO 8601 with offset; nil before it or after a clear.
    public var awakeAt: String?
    /// `WakeSignalKind` raw value of that sign.
    public var by: String?
    /// ISO 8601 with offset, no fractions.
    public var writtenAt: String
    /// The next alarm that hasn't rung yet (the snooze end while snoozed); nil without an alarm.
    public var nextAlarm: String?

    public init(v: Int = HeraWake.version, source: String = HeraWake.source, day: String, awakeAt: String? = nil,
                by: String? = nil, writtenAt: String, nextAlarm: String? = nil) {
        self.v = v
        self.source = source
        self.day = day
        self.awakeAt = awakeAt
        self.by = by
        self.writtenAt = writtenAt
        self.nextAlarm = nextAlarm
    }

    public var awakeDate: Date? { HeraWake.date(awakeAt) }
    public var writtenDate: Date? { HeraWake.date(writtenAt) }
    public var nextAlarmDate: Date? { HeraWake.date(nextAlarm) }

    /// The file as it is written.
    public func encoded() throws -> Data { try HeraWake.encode(self) }
}

public enum HeraWakeError: Error, Equatable, Sendable {
    /// The encoded file would be larger than `HeraWake.maxBytes`.
    case tooLarge(bytes: Int)
}

/// Writes, removes and reads `<appFolder>/hera/wake.json` (`appFolder` = `<group>/Serena`). Foundation only, so
/// the file logic is tested on Linux; the app passes its file protection in and keeps the gate, the backup
/// exclusion and the Darwin notification – as for sleep.json (`HeraWriter`).
public enum HeraWakeWriter {
    /// `<appFolder>/hera/wake.json`
    public static func fileURL(appFolder: URL) -> URL {
        HeraWake.fileURL(appFolder: appFolder)
    }

    /// Writes `file` (atomically, creating the folders) unless the file on disk already says the same: the same
    /// bytes apart from `writtenAt`, written the same local day. So a pass that changes nothing leaves the file
    /// (and Hera) alone, and Hera still sees a fresh `writtenAt` once a day, like sleep.json's heartbeat.
    /// Returns true when written. Throws `HeraWakeError.tooLarge` above `HeraWake.maxBytes`.
    /// - Parameter options: `.atomic` at least; the app adds its file protection class.
    @discardableResult
    public static func write(_ file: HeraWakeFile, appFolder: URL, options: Data.WritingOptions = [.atomic]) throws -> Bool {
        let data = try HeraWake.encode(file)
        guard data.count <= HeraWake.maxBytes else { throw HeraWakeError.tooLarge(bytes: data.count) }
        let url = fileURL(appFolder: appFolder)
        if let old = try? Data(contentsOf: url), let previous = read(old), sameDay(previous.writtenAt, file.writtenAt) {
            var same = file
            same.writtenAt = previous.writtenAt
            if let bytes = try? HeraWake.encode(same), bytes == old { return false }
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: options.union(.atomic))
        return true
    }

    /// Removes the file, then the `hera/` folder once it is empty – it stays while sleep.json is still there.
    /// Returns true when a file was removed.
    @discardableResult
    public static func remove(appFolder: URL) throws -> Bool {
        let manager = FileManager.default
        let url = fileURL(appFolder: appFolder)
        var removed = false
        if manager.fileExists(atPath: url.path) {
            try manager.removeItem(at: url)
            removed = true
        }
        let folder = HeraSleep.folder(appFolder: appFolder)
        if let rest = try? manager.contentsOfDirectory(atPath: folder.path), rest.isEmpty {
            try? manager.removeItem(at: folder)
        }
        return removed
    }

    /// The file from its bytes; nil when it is larger than 16 KB, no JSON object of this format, or not
    /// Serena's. Unknown fields are ignored.
    public static func read(_ data: Data) -> HeraWakeFile? {
        guard !data.isEmpty, data.count <= HeraWake.maxBytes,
              let file = try? JSONDecoder().decode(HeraWakeFile.self, from: data),
              file.v >= 1, file.source.lowercased() == HeraWake.source else { return nil }
        return file
    }

    /// Two stamps of the same local day ("2026-12-23T06:49:00+01:00", "2026-12-23T21:10:00+01:00"): a stamp
    /// carries the writer's local date in its first ten characters.
    static func sameDay(_ a: String, _ b: String) -> Bool {
        let dayA = String(a.prefix(10)), dayB = String(b.prefix(10))
        return HeraSleep.isDay(dayA) && dayA == dayB
    }
}
