import Foundation

// Hera → Serena: whether Hera sends the morning message, `<group>/Hera/morning.json`.
//
// Hera writes the file (its struct `MorningFile`); Serena only reads it and never writes into `<group>/Hera/`.
// It is the one file there Serena reads. The agreed shape:
//
//     {"sends":true,"sentAt":"2026-12-23T06:54:00+01:00","sentDay":"2026-12-23","source":"hera","v":1,
//      "writtenAt":"2026-12-22T21:10:00+01:00"}
//
// `sends` is a setting state on Hera's side (its morning message is on, notifications are allowed, Health was
// asked), decided at Hera's planning time. While it is true and the file is fresh, Hera sends the one message
// about the night and Serena sends none – also when `sentDay` is empty, since the person may have seen the
// night in Hera already. A missing file, `sends` false or a `writtenAt` older than three days: Serena sends her
// own (sleep only). Test file: Packages/SerenaCore/Tests/SerenaCoreTests/Fixtures/hera/morning.json.

/// Constants and the path of Hera's morning file.
public enum HeraMorning {
    public static let fileName = "morning.json"
    /// A bigger file is not Hera's (the real one is about 150 bytes).
    public static let maxBytes = 16_384
    /// A `writtenAt` further away from now than this no longer says what Hera does today: Hera may be gone
    /// while another Binisoft app keeps the App Group (and with it `<group>/Hera/`).
    public static let staleAfter: TimeInterval = 3 * 86_400
    /// `source` of the file.
    public static let source = "hera"

    /// `<group>/Hera/morning.json` – `groupFolder` is the App Group's container.
    public static func fileURL(groupFolder: URL) -> URL {
        HeraSleep.heraFolder(groupFolder: groupFolder).appendingPathComponent(fileName)
    }
}

/// The file as read. Every field is optional: Hera may leave one out, and a field that has the wrong type
/// reads as missing instead of refusing the whole file.
public struct HeraMorningFile: Equatable, Sendable {
    /// True only for a JSON `true`. 1, "true" or anything else is not true: a lenient reading would hide a
    /// bug on Hera's side and silence Serena's own message for it.
    public var sends: Bool?
    public var sentAt: Date?
    /// The wake day of Hera's last message ("2026-12-23"); may be empty.
    public var sentDay: String?
    public var source: String?
    public var v: Int?
    public var writtenAt: Date?

    public init(sends: Bool? = nil, sentAt: Date? = nil, sentDay: String? = nil, source: String? = nil, v: Int? = nil,
                writtenAt: Date? = nil) {
        self.sends = sends
        self.sentAt = sentAt
        self.sentDay = sentDay
        self.source = source
        self.v = v
        self.writtenAt = writtenAt
    }
}

/// Who sends the message about the night.
public enum HeraMorningDecision: String, Equatable, Sendable {
    /// Hera sends it: Serena sends none.
    case heraSends
    /// Serena sends her own.
    case serenaSends
    /// The file is there but can't be read now (data protection while locked, permissions): schedule nothing
    /// new and keep what is pending until a later pass can read it. Guessing either way could mean two
    /// messages or none.
    case unknown
}

/// What `HeraMorningReader.load` found on disk.
public enum HeraMorningContents: Equatable, Sendable {
    /// No file (Hera not set up, or it never wrote one).
    case missing
    /// The file exists but couldn't be read.
    case unreadable
    /// Its bytes; at most `HeraMorning.maxBytes + 1`, so a bigger file is seen as too big without reading it all.
    case data(Data)
}

/// Reads `morning.json`. Tolerant where it can be (unknown fields, a newer `v`, dates with "Z" or fractions),
/// strict where a mistake would silence Serena: `sends` counts only as a JSON `true`, and a file that isn't
/// Hera's counts as no file.
public enum HeraMorningReader {
    /// The file, or nil when it is over 16 KB, not JSON, not a JSON object, or has a `source` other than
    /// "hera" (a missing `source` is fine).
    public static func parse(_ data: Data) -> HeraMorningFile? {
        // A keyed container refuses anything but a JSON object (a list, a bare value).
        guard data.count <= HeraMorning.maxBytes, let raw = try? JSONDecoder().decode(Raw.self, from: data) else { return nil }
        if let source = raw.source, source.lowercased() != HeraMorning.source { return nil }
        return HeraMorningFile(sends: raw.sends, sentAt: raw.sentAt.flatMap(ExchangeDate.parse), sentDay: raw.sentDay,
                               source: raw.source, v: raw.v, writtenAt: raw.writtenAt.flatMap(ExchangeDate.parse))
    }

    /// Hera sends only for `sends` true with a `writtenAt` at most three days from `now` (exactly three days
    /// still counts). An empty `sentDay` doesn't matter. Everything else – no file, a refused file, `sends`
    /// false or missing, no readable `writtenAt` – means Serena sends.
    ///
    /// A `writtenAt` more than three days ahead counts as stale too: the contract only names old files, but a
    /// stamp that far in the future is no statement about today and would otherwise silence Serena for good.
    public static func decide(_ file: HeraMorningFile?, now: Date) -> HeraMorningDecision {
        guard let file, file.sends == true, let written = file.writtenAt,
              abs(now.timeIntervalSince(written)) <= HeraMorning.staleAfter else { return .serenaSends }
        return .heraSends
    }

    /// The decision for what `load` found: missing → Serena sends, unreadable → unknown, else `decide(parse)`.
    public static func decide(_ contents: HeraMorningContents, now: Date) -> HeraMorningDecision {
        switch contents {
        case .missing: return .serenaSends
        case .unreadable: return .unknown
        case .data(let data): return decide(parse(data), now: now)
        }
    }

    /// The file's bytes. A file that exists but can't be opened (locked device, permissions) is `.unreadable`,
    /// not `.missing`, so a locked iPhone doesn't make Serena send next to Hera.
    public static func load(groupFolder: URL) -> HeraMorningContents {
        let url = HeraMorning.fileURL(groupFolder: groupFolder)
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .unreadable }
        defer { try? handle.close() }
        do {
            // nil at the end of the file: an empty file is read, not unreadable.
            return .data(try handle.read(upToCount: HeraMorning.maxBytes + 1) ?? Data())
        } catch {
            return .unreadable
        }
    }

    /// `decide(load(groupFolder:), now:)`. Blocking file access: call it off the main actor.
    public static func read(groupFolder: URL, now: Date) -> HeraMorningDecision {
        decide(load(groupFolder: groupFolder), now: now)
    }

    /// The fields as they are in the JSON. A field of the wrong type reads as nil; `sends` decodes only from a
    /// JSON boolean (JSONDecoder refuses numbers and text for `Bool`).
    struct Raw: Decodable {
        var sends: Bool?
        var sentAt: String?
        var sentDay: String?
        var source: String?
        var v: Int?
        var writtenAt: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func field<T: Decodable>(_ key: CodingKeys) -> T? { (try? c.decodeIfPresent(T.self, forKey: key)) ?? nil }
            sends = field(.sends)
            sentAt = field(.sentAt)
            sentDay = field(.sentDay)
            source = field(.source)
            v = field(.v)
            writtenAt = field(.writtenAt)
        }

        enum CodingKeys: String, CodingKey { case sends, sentAt, sentDay, source, v, writtenAt }
    }
}
