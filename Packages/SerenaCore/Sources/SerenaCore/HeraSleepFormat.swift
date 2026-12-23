import Foundation

// Serena → Hera: the sleep file, format v1.
//
// Reference code for Serena and Hera: Hera copies this file verbatim. Foundation only – no types of either
// app in here, and every helper carries the `HeraSleep` prefix, so it sits next to a copy of
// ExchangeFormat.swift without clashing. (The enum `HeraSleep` keeps its name even where it meets a module
// of the same name; Hera settles that in its own copy.) Test file:
// Packages/SerenaCore/Tests/SerenaCoreTests/Fixtures/hera/sleep.json.
//
// The way: the shared App Group `group.at.binisoft.shared`. Serena writes one rolling file per device into
// its own folder, deliberately outside `Serena/exchange/` (Thalia never sees it):
//
//     <group>/Serena/hera/sleep.json   written anew whenever Serena's analysis changes, atomically (temp +
//                                      rename), only when the content changed – else once a day as a
//                                      heartbeat; then the Darwin notification `at.binisoft.serena.hera.changed`
//
// Only while Hera's folder `<group>/Hera/` exists (Hera creates it at its first start): without it Serena
// writes nothing and removes a file it wrote earlier (`HeraSleep.isHeraSetUp`).
//
// The values come partly from Apple Health, so the file stays on the device: no iCloud, no CloudKit, no
// key-value store, no iCloud Drive, the folder is excluded from backup – and the reader keeps it that way
// (App Store guideline 5.1.3(ii)). Never written or read on Apple Watch. Switched off in Serena, the file is
// deleted. Deleting Serena doesn't delete it while another Binisoft app keeps the App Group: a reader treats
// an old `generatedAt` as stale.
//
//     {"app":"Serena","appVersion":"1.0.0","generatedAt":"2026-12-22T07:05:00+01:00","nights":[
//       {"asleepMin":437,"bankMin":-148,"baseNeedMin":480,"components":{"continuity":78,"depth":95,"duration":82,
//        "latency":100,"timing":74},"day":"2026-12-22","debtMin":148,"needMin":495,"score":81,
//        "sleepEnd":"2026-12-22T06:49:00+01:00","sleepStart":"2026-12-21T23:12:00+01:00","source":"health"}],
//      "scoreVersion":2,"source":"serena","timeZone":"Europe/Vienna",
//      "tonight":{"baseNeedMin":480,"day":"2026-12-23","debtMin":148,"needMin":501},"v":1}
//
// All numbers are whole numbers: durations in minutes, scores 0–100. Compact JSON, keys sorted, slashes not
// escaped. Dates: ISO 8601 with the offset, no fractions.
//
// Top level: `v` (format version; new fields come without a bump, readers ignore unknown fields; v rises
// only on an incompatible change), `source` "serena", `app`, `appVersion`, `generatedAt`, `timeZone` (IANA
// zone the days were counted in), `scoreVersion` (version of Serena's sleep-score formula – when it rises,
// every night in the file was computed with the new formula), `nights` (ascending by day), `tonight?`.
// Night: `day` (wake-up day, "YYYY-MM-DD"), `score`, `components` (`duration`, `continuity`, `timing`,
// `depth`, `latency` – each 0–100, missing when Serena couldn't judge it, never 0-filled), `asleepMin`,
// `needMin` (the need the night was judged against), `baseNeedMin`, `debtMin?` (sleep debt after the night,
// ≥ 0), `bankMin?` (signed sleep bank after the night: negative = debt, positive = credit, at most +120),
// `sleepStart`, `sleepEnd` (falling asleep and the final wake-up), `source` ("health" or "diary").
// Tonight: `day` (wake-up day of the coming night), `needMin`, `baseNeedMin`, `debtMin?`.
//
// Days: a night counts for the day it ends. Ending between 18:00 on the day before and 12:00 it is that
// day's night; sleep that ends 12:00–18:00 is a nap (not a night). Several sleep blocks of one wake-up day
// make one night. No night = no entry: a gap means "unknown", never 0. The window is today and the 62 days
// before. The file is the whole state: what isn't in it, Serena no longer delivers.
//
// Reading (`HeraSleepReader`): `v` and `source` are checked first. Then `nights` must be there and be a list
// (else the file is refused); `tonight` may be missing. A night is skipped – the rest stays – when its day
// is missing or no calendar day, a required number is missing or unreadable, its `score` or a part of
// `components` isn't a number or lies outside 0–100 (decimals are rounded first; a part that is missing or
// null is "not judged"), or `components` isn't an object. The reason names the night by its day when that is
// readable ("Nacht 2026-12-21: Schlafwert 140 liegt nicht zwischen 0 und 100."), else by its position
// ("Nacht 3: Das Feld „day“ fehlt.").

/// Constants and file helpers of the Hera sleep file.
public enum HeraSleep {
    /// The format version this file reads and writes.
    public static let version = 1
    public static let appGroup = "group.at.binisoft.shared"
    /// Serena's folder in the App Group.
    public static let appFolderName = "Serena"
    /// `<group>/Serena/hera` – lower case like `exchange`.
    public static let folderName = "hera"
    public static let fileName = "sleep.json"
    /// `source` of the file.
    public static let source = "serena"
    /// Posted (Darwin notification center) after the file was written or removed.
    public static let changedNotification = "at.binisoft.serena.hera.changed"
    /// Nights older than this many days before today are left out.
    public static let keepDays = 62
    /// Hera's folder in the App Group, `<group>/Hera`. Hera creates it at its first start (from 1.0.0 build 5);
    /// Serena writes the file only while it exists.
    public static let heraFolderName = "Hera"

    /// `<group>/Serena` – `groupFolder` is the App Group's container.
    public static func appFolder(groupFolder: URL) -> URL {
        groupFolder.appendingPathComponent(appFolderName, isDirectory: true)
    }

    /// `<group>/Hera`
    public static func heraFolder(groupFolder: URL) -> URL {
        groupFolder.appendingPathComponent(heraFolderName, isDirectory: true)
    }

    /// Whether Hera is set up on this device: `<group>/Hera` exists and is a folder. It stays when Hera is
    /// deleted while another app keeps the App Group, so this says "Hera was set up", not "Hera runs".
    public static func isHeraSetUp(groupFolder: URL) -> Bool {
        var isFolder: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: heraFolder(groupFolder: groupFolder).path, isDirectory: &isFolder)
        return exists && isFolder.boolValue
    }

    /// `<app folder>/hera` – the app folder is `<group>/Serena`.
    public static func folder(appFolder: URL) -> URL {
        appFolder.appendingPathComponent(folderName, isDirectory: true)
    }

    /// `<app folder>/hera/sleep.json`
    public static func fileURL(appFolder: URL) -> URL {
        folder(appFolder: appFolder).appendingPathComponent(fileName)
    }

    /// JSON as the file is written: compact, keys sorted, slashes unescaped.
    public static func encode(_ file: HeraSleepFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(file)
    }

    /// "2026-12-22" – a real calendar day.
    public static func isDay(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), day >= 1 else { return false }
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= lengths[month - 1]
    }
}

/// The whole file: Serena's nights of the last two months and the need for the coming night.
public struct HeraSleepFile: Codable, Equatable, Sendable {
    /// Sleep-score parts, each 0–100; nil when Serena couldn't judge it.
    public struct Components: Codable, Equatable, Sendable {
        public var duration: Int?
        public var continuity: Int?
        public var timing: Int?
        public var depth: Int?
        public var latency: Int?

        public init(duration: Int? = nil, continuity: Int? = nil, timing: Int? = nil, depth: Int? = nil, latency: Int? = nil) {
            self.duration = duration
            self.continuity = continuity
            self.timing = timing
            self.depth = depth
            self.latency = latency
        }

        /// A part that is missing or null stays nil ("not judged"); one that isn't a number or lies outside
        /// 0–100 throws, so the night is skipped.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            duration = try HeraSleepField.part(c, .duration)
            continuity = try HeraSleepField.part(c, .continuity)
            timing = try HeraSleepField.part(c, .timing)
            depth = try HeraSleepField.part(c, .depth)
            latency = try HeraSleepField.part(c, .latency)
        }

        enum CodingKeys: String, CodingKey { case duration, continuity, timing, depth, latency }
    }

    /// One night, by its wake-up day.
    public struct Night: Codable, Equatable, Sendable {
        /// Wake-up day, "2026-12-22".
        public var day: String
        /// Serena's sleep score 0–100.
        public var score: Int
        public var components: Components
        /// Minutes asleep (without awake time, without naps).
        public var asleepMin: Int
        /// The sleep need the night was judged against (base + training + sleep-debt share − naps).
        public var needMin: Int
        /// The base need (the sleep goal, fitted to the person with enough free days).
        public var baseNeedMin: Int
        /// Sleep debt after the night, ≥ 0; nil without data.
        public var debtMin: Int?
        /// Sleep bank after the night: negative = debt, positive = credit (at most +120); nil without data.
        public var bankMin: Int?
        /// Falling asleep, ISO 8601 with offset.
        public var sleepStart: String
        /// The final wake-up, ISO 8601 with offset.
        public var sleepEnd: String
        /// "health" (Apple Health) or "diary" (Serena's sleep diary only).
        public var source: String

        public init(day: String, score: Int, components: Components = Components(), asleepMin: Int, needMin: Int,
                    baseNeedMin: Int, debtMin: Int? = nil, bankMin: Int? = nil, sleepStart: String, sleepEnd: String,
                    source: String) {
            self.day = day
            self.score = score
            self.components = components
            self.asleepMin = asleepMin
            self.needMin = needMin
            self.baseNeedMin = baseNeedMin
            self.debtMin = debtMin
            self.bankMin = bankMin
            self.sleepStart = sleepStart
            self.sleepEnd = sleepEnd
            self.source = source
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let day = HeraSleepField.text(c, .day) else { throw HeraSleepField.missing("day", decoder) }
            guard HeraSleep.isDay(day) else { throw HeraSleepField.BadDay(day: day) }
            self.day = day
            guard c.contains(.score) else { throw HeraSleepField.missing("score", decoder) }
            score = try HeraSleepField.score(c, .score, label: "Schlafwert")
            do {
                components = try c.decodeIfPresent(Components.self, forKey: .components) ?? Components()
            } catch let bad as HeraSleepField.BadScore {
                throw bad
            } catch {
                throw HeraSleepField.wrongType(CodingKeys.components, decoder)
            }
            asleepMin = try HeraSleepField.required(c, .asleepMin, decoder)
            needMin = try HeraSleepField.required(c, .needMin, decoder)
            baseNeedMin = try HeraSleepField.required(c, .baseNeedMin, decoder)
            debtMin = HeraSleepField.int(c, .debtMin)
            bankMin = HeraSleepField.int(c, .bankMin)
            sleepStart = HeraSleepField.text(c, .sleepStart) ?? ""
            sleepEnd = HeraSleepField.text(c, .sleepEnd) ?? ""
            source = HeraSleepField.text(c, .source)?.lowercased() ?? ""
        }

        enum CodingKeys: String, CodingKey {
            case day, score, components, asleepMin, needMin, baseNeedMin, debtMin, bankMin, sleepStart, sleepEnd, source
        }

        public var sleepStartDate: Date? { HeraSleepField.date(sleepStart) }
        public var sleepEndDate: Date? { HeraSleepField.date(sleepEnd) }
        /// From Apple Health (else Serena's diary).
        public var isFromHealth: Bool { source == "health" }
    }

    /// The coming night.
    public struct Tonight: Codable, Equatable, Sendable {
        /// Wake-up day of the coming night.
        public var day: String
        public var needMin: Int
        public var baseNeedMin: Int
        /// The sleep debt the night starts with; nil without data.
        public var debtMin: Int?

        public init(day: String, needMin: Int, baseNeedMin: Int, debtMin: Int? = nil) {
            self.day = day
            self.needMin = needMin
            self.baseNeedMin = baseNeedMin
            self.debtMin = debtMin
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let day = HeraSleepField.text(c, .day) else { throw HeraSleepField.missing("day", decoder) }
            guard HeraSleep.isDay(day) else { throw HeraSleepField.BadDay(day: day) }
            self.day = day
            needMin = try HeraSleepField.required(c, .needMin, decoder)
            baseNeedMin = try HeraSleepField.required(c, .baseNeedMin, decoder)
            debtMin = HeraSleepField.int(c, .debtMin)
        }

        enum CodingKeys: String, CodingKey { case day, needMin, baseNeedMin, debtMin }
    }

    public var v: Int
    /// "serena"
    public var source: String
    /// The writer's display name ("Serena").
    public var app: String
    public var appVersion: String
    /// ISO 8601 with offset, no fractions.
    public var generatedAt: String
    /// IANA time zone the days were counted in ("Europe/Vienna").
    public var timeZone: String
    /// Version of Serena's sleep-score formula the nights were computed with.
    public var scoreVersion: Int
    /// Ascending by day.
    public var nights: [Night]
    public var tonight: Tonight?

    public init(v: Int = HeraSleep.version, source: String = HeraSleep.source, app: String = "Serena", appVersion: String,
                generatedAt: String, timeZone: String, scoreVersion: Int, nights: [Night] = [], tonight: Tonight? = nil) {
        self.v = v
        self.source = source
        self.app = app
        self.appVersion = appVersion
        self.generatedAt = generatedAt
        self.timeZone = timeZone
        self.scoreVersion = scoreVersion
        self.nights = nights
        self.tonight = tonight
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = HeraSleepField.int(c, .v) ?? HeraSleep.version
        guard let source = HeraSleepField.text(c, .source) else { throw HeraSleepField.missing("source", decoder) }
        self.source = source.lowercased()
        app = HeraSleepField.text(c, .app) ?? ""
        appVersion = HeraSleepField.text(c, .appVersion) ?? ""
        generatedAt = HeraSleepField.text(c, .generatedAt) ?? ""
        timeZone = HeraSleepField.text(c, .timeZone) ?? ""
        scoreVersion = HeraSleepField.int(c, .scoreVersion) ?? 1
        // `nights` must be a list (an empty one is fine); a broken night inside is skipped on its own.
        guard c.contains(.nights) else { throw HeraSleepField.missing("nights", decoder) }
        guard let list = try? c.decode([HeraSleepLossy<Night>].self, forKey: .nights) else {
            throw HeraSleepField.wrongType(CodingKeys.nights, decoder)
        }
        nights = list.compactMap(\.value).sorted { $0.day < $1.day }
        tonight = (try? c.decodeIfPresent(Tonight.self, forKey: .tonight)) ?? nil
    }

    enum CodingKeys: String, CodingKey { case v, source, app, appVersion, generatedAt, timeZone, scoreVersion, nights, tonight }

    public var generatedDate: Date? { HeraSleepField.date(generatedAt) }

    /// The night of `day`, if Serena has one.
    public func night(_ day: String) -> Night? { nights.first { $0.day == day } }

    /// The file as it is written.
    public func encoded() throws -> Data { try HeraSleep.encode(self) }
}

/// Why the file can't be used – said plainly (German, shown in Hera).
public enum HeraSleepReadError: Error, Equatable, Sendable {
    case empty
    case notJSON
    case notAnObject
    case missingField(String)
    case wrongType(String)
    /// A list element that isn't an object.
    case elementNotAnObject
    /// Written by a newer Serena with an incompatible format.
    case newerVersion(Int)
    case unsupportedVersion(Int)
    case wrongSource(String)

    public var reason: String {
        switch self {
        case .empty: return "Die Datei ist leer."
        case .notJSON: return "Die Datei ist kein lesbares JSON."
        case .notAnObject: return "Die Datei enthält kein JSON-Objekt."
        case .missingField(let name): return "Das Feld \u{201E}\(name)\u{201C} fehlt."
        case .wrongType(let name): return "Das Feld \u{201E}\(name)\u{201C} hat einen falschen Typ."
        case .elementNotAnObject: return "Kein JSON-Objekt."
        case .newerVersion(let v):
            return "Die Datei hat eine neuere Formatversion (\(v)). Serena ist neuer \u{2013} bitte Hera aktualisieren."
        case .unsupportedVersion(let v): return "Formatversion \(v) wird nicht unterstützt."
        case .wrongSource(let source): return "Die Datei stammt nicht von Serena (\u{201E}\(source)\u{201C})."
        }
    }
}

/// The file as read, with the nights that couldn't be read (and why).
public struct HeraSleepRead: Equatable, Sendable {
    public var file: HeraSleepFile
    /// By day when the night's day is readable, else by position: "Nacht 2026-12-21: Schlafwert 140 liegt
    /// nicht zwischen 0 und 100.", "Nacht 2: „2026-13-40“ ist kein Tag (erwartet JJJJ-MM-TT)."
    public var skipped: [String]

    public init(file: HeraSleepFile, skipped: [String] = []) {
        self.file = file
        self.skipped = skipped
    }
}

/// Reading the file tolerantly per night: unknown fields are ignored, numbers may be whole or decimal
/// (rounded) or a number as text, a broken night is skipped with its reason, a broken file is refused with
/// its reason. Refused: no JSON object, `source` missing or not "serena", a `v` this reader doesn't know,
/// `nights` missing or not a list. Skipped (the rest of the file stays): a night without a readable day or
/// a required number, with a `score` or a part of `components` that isn't a number or lies outside 0–100,
/// or with `components` that isn't an object. A missing `tonight` is fine.
public enum HeraSleepReader {
    public static func read(_ data: Data) -> Result<HeraSleepRead, HeraSleepReadError> {
        guard !data.isEmpty, !data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) else {
            return .failure(.empty)
        }
        guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return .failure(.notJSON)
        }
        guard value is [String: Any] else { return .failure(.notAnObject) }
        let decoder = JSONDecoder()
        // The version and the source first: a newer format may change everything else.
        let head: Head
        do {
            head = try decoder.decode(Head.self, from: data)
        } catch {
            return .failure(HeraSleepField.error(error))
        }
        guard head.v >= 1 else { return .failure(.unsupportedVersion(head.v)) }
        guard head.v <= HeraSleep.version else { return .failure(.newerVersion(head.v)) }
        guard head.source == HeraSleep.source else { return .failure(.wrongSource(head.source)) }
        let file: HeraSleepFile
        do {
            file = try decoder.decode(HeraSleepFile.self, from: data)
        } catch {
            return .failure(HeraSleepField.error(error))
        }
        var skipped: [String] = []
        if let raw = try? decoder.decode(RawNights.self, from: data) {
            for (index, night) in raw.nights.enumerated() {
                guard let reason = night.error else { continue }
                skipped.append("Nacht \(night.day ?? String(index + 1)): \(reason)")
            }
        }
        return .success(HeraSleepRead(file: file, skipped: skipped))
    }

    /// `v` and `source`, read the same way as in `HeraSleepFile`.
    struct Head: Decodable {
        var v: Int
        var source: String

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HeraSleepFile.CodingKeys.self)
            v = HeraSleepField.int(c, .v) ?? HeraSleep.version
            guard let source = HeraSleepField.text(c, .source) else { throw HeraSleepField.missing("source", decoder) }
            self.source = source.lowercased()
        }
    }

    struct RawNights: Decodable {
        var nights: [HeraSleepLossy<HeraSleepFile.Night>]

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            nights = ((try? c.decodeIfPresent([HeraSleepLossy<HeraSleepFile.Night>].self, forKey: .nights)) ?? nil) ?? []
        }

        enum CodingKeys: String, CodingKey { case nights }
    }
}

/// An element of a list that may fail on its own: the list survives, the element is skipped.
struct HeraSleepLossy<T: Decodable>: Decodable {
    let value: T?
    /// The reason, when the element couldn't be read.
    let error: String?
    /// The element's `day` when it couldn't be read but its day is a real calendar day (names it in the reason).
    let day: String?

    init(from decoder: Decoder) throws {
        do {
            value = try T(from: decoder)
            error = nil
            day = nil
        } catch let bad as HeraSleepField.BadDay {
            value = nil
            error = "\u{201E}\(bad.day)\u{201C} ist kein Tag (erwartet JJJJ-MM-TT)."
            day = nil
        } catch let bad as HeraSleepField.BadScore {
            value = nil
            error = bad.reason
            day = HeraSleepField.readableDay(decoder)
        } catch {
            value = nil
            self.error = HeraSleepField.error(error).reason
            day = HeraSleepField.readableDay(decoder)
        }
    }
}

/// Tolerant field reading for the types above.
enum HeraSleepField {
    struct BadDay: Error {
        let day: String
    }

    /// A score or a part of it that isn't a number (`value` nil) or lies outside 0–100.
    struct BadScore: Error {
        /// "Schlafwert", "Teilwert „depth“"
        let label: String
        let value: Int?

        var reason: String {
            guard let value else { return "\(label) ist keine Zahl." }
            return "\(label) \(value) liegt nicht zwischen 0 und 100."
        }
    }

    /// A score 0–100 that is there (decimals and numbers as text are rounded first); throws `BadScore`
    /// when it isn't a number (null included) or lies outside 0–100.
    static func score<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, label: String) throws -> Int {
        guard let value = int(c, key) else { throw BadScore(label: label, value: nil) }
        guard (0...100).contains(value) else { throw BadScore(label: label, value: value) }
        return value
    }

    /// A part of the score: nil when missing or null (not judged), else as `score`.
    static func part<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> Int? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) != true else { return nil }
        return try score(c, key, label: "Teilwert \u{201E}\(key.stringValue)\u{201C}")
    }

    /// The `day` of a list element that couldn't be read, when it is a real calendar day; else nil.
    static func readableDay(_ decoder: Decoder) -> String? {
        guard let c = try? decoder.container(keyedBy: AnyKey.self),
              let day = text(c, AnyKey("day")), HeraSleep.isDay(day) else { return nil }
        return day
    }

    /// A text field; nil when missing, empty or not text.
    static func text<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        guard let text = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// A whole number: an integer, a decimal (rounded) or a number as text ("437", "437.5", "437,5"); nil when
    /// missing, unreadable, not finite or 10¹² and more.
    static func int<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int? {
        if let number = (try? c.decodeIfPresent(Int.self, forKey: key)) ?? nil { return number }
        var double = (try? c.decodeIfPresent(Double.self, forKey: key)) ?? nil
        if double == nil, let text = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil {
            double = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        }
        guard let value = double, value.isFinite, abs(value) < 1e12 else { return nil }
        return Int(value.rounded())
    }

    /// A whole number that must be there.
    static func required<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, _ decoder: Decoder) throws -> Int {
        guard let value = int(c, key) else {
            if c.contains(key) { throw wrongType(key, decoder) }
            throw missing(key.stringValue, decoder)
        }
        return value
    }

    static func missing(_ name: String, _ decoder: Decoder) -> DecodingError {
        DecodingError.keyNotFound(AnyKey(name), .init(codingPath: decoder.codingPath, debugDescription: "missing \(name)"))
    }

    /// `key` is there but of the wrong type; `error(_:)` turns it into `.wrongType(key)`.
    static func wrongType(_ key: CodingKey, _ decoder: Decoder) -> DecodingError {
        DecodingError.typeMismatch(Any.self, .init(codingPath: decoder.codingPath + [key],
                                                   debugDescription: "\(key.stringValue) has the wrong type"))
    }

    static func error(_ error: Error) -> HeraSleepReadError {
        guard let decoding = error as? DecodingError else { return .notJSON }
        switch decoding {
        case .keyNotFound(let key, _): return .missingField(key.stringValue)
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            guard let last = context.codingPath.last else { return .notAnObject }
            if last.intValue != nil { return .elementNotAnObject }
            return .wrongType(last.stringValue)
        default: return .notJSON
        }
    }

    /// "2026-12-22T07:05:00+01:00" (also with "Z", fractions or "+0100"); nil for anything else.
    static func date(_ text: String) -> Date? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: t) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: t)
    }

    struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init(_ name: String) {
            stringValue = name
            intValue = nil
        }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) {
            stringValue = String(intValue)
            self.intValue = intValue
        }
    }
}
