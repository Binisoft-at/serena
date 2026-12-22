import Foundation

// Serena → Hera: the sleep file, format v1.
//
// Reference code for Serena and Hera: Hera copies this file verbatim. Foundation only – no types of either
// app in here, and every helper carries the `HeraSleep` prefix, so it sits next to a copy of
// ExchangeFormat.swift without clashing. Test file: Packages/SerenaCore/Tests/SerenaCoreTests/Fixtures/hera/sleep.json.
//
// The way: the shared App Group `group.at.binisoft.shared`. Serena writes one rolling file per device into
// its own folder, deliberately outside `Serena/exchange/` (Thalia never sees it):
//
//     <group>/Serena/hera/sleep.json   written anew whenever Serena's analysis changes, atomically (temp +
//                                      rename), only when the content changed – else once a day as a
//                                      heartbeat; then the Darwin notification `at.binisoft.serena.hera.changed`
//
// The values come partly from Apple Health, so the file stays on the device: no iCloud, no CloudKit, no
// key-value store, no iCloud Drive, the folder is excluded from backup – and the reader keeps it that way
// (App Store guideline 5.1.3(ii)). Never written or read on Apple Watch. Switched off in Serena, the file is
// deleted.
//
//     {"app":"Serena","appVersion":"1.0.0","generatedAt":"2026-12-22T07:05:00+01:00","nights":[
//       {"asleepMin":437,"bankMin":-148,"baseNeedMin":480,"components":{"continuity":78,"depth":95,"duration":82,
//        "latency":100,"timing":74},"day":"2026-12-22","debtMin":148,"needMin":495,"score":81,
//        "sleepEnd":"2026-12-22T06:49:00+01:00","sleepStart":"2026-12-21T23:12:00+01:00","source":"health"}],
//      "scoreVersion":1,"source":"serena","timeZone":"Europe/Vienna",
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

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            duration = HeraSleepField.score(c, .duration)
            continuity = HeraSleepField.score(c, .continuity)
            timing = HeraSleepField.score(c, .timing)
            depth = HeraSleepField.score(c, .depth)
            latency = HeraSleepField.score(c, .latency)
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
            score = try HeraSleepField.required(c, .score, decoder)
            components = (try? c.decodeIfPresent(Components.self, forKey: .components)) ?? Components()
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
        let list = (try? c.decodeIfPresent([HeraSleepLossy<Night>].self, forKey: .nights)) ?? nil
        nights = (list ?? []).compactMap(\.value).sorted { $0.day < $1.day }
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
    /// "Nacht 2: „2026-13-40“ ist kein Tag (erwartet JJJJ-MM-TT)."
    public var skipped: [String]

    public init(file: HeraSleepFile, skipped: [String] = []) {
        self.file = file
        self.skipped = skipped
    }
}

/// Reading the file tolerantly: unknown fields are ignored, numbers may be whole or decimal (rounded), a
/// broken night is skipped with its reason, a broken file is refused with its reason.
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
        let file: HeraSleepFile
        do {
            file = try decoder.decode(HeraSleepFile.self, from: data)
        } catch {
            return .failure(HeraSleepField.error(error))
        }
        guard file.v >= 1 else { return .failure(.unsupportedVersion(file.v)) }
        guard file.v <= HeraSleep.version else { return .failure(.newerVersion(file.v)) }
        guard file.source == HeraSleep.source else { return .failure(.wrongSource(file.source)) }
        var skipped: [String] = []
        if let raw = try? decoder.decode(RawNights.self, from: data) {
            for (index, night) in raw.nights.enumerated() {
                if let reason = night.error { skipped.append("Nacht \(index + 1): \(reason)") }
            }
        }
        return .success(HeraSleepRead(file: file, skipped: skipped))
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

    init(from decoder: Decoder) throws {
        do {
            value = try T(from: decoder)
            error = nil
        } catch let bad as HeraSleepField.BadDay {
            value = nil
            error = "\u{201E}\(bad.day)\u{201C} ist kein Tag (erwartet JJJJ-MM-TT)."
        } catch {
            value = nil
            self.error = HeraSleepField.error(error).reason
        }
    }
}

/// Tolerant field reading for the types above.
enum HeraSleepField {
    struct BadDay: Error {
        let day: String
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

    /// A score 0–100 (clamped); nil when missing or unreadable.
    static func score<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int? {
        int(c, key).map { min(100, max(0, $0)) }
    }

    /// A whole number that must be there.
    static func required<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, _ decoder: Decoder) throws -> Int {
        guard let value = int(c, key) else {
            if c.contains(key) {
                throw DecodingError.typeMismatch(Int.self, .init(codingPath: decoder.codingPath + [key],
                                                                 debugDescription: "\(key.stringValue) is not a number"))
            }
            throw missing(key.stringValue, decoder)
        }
        return value
    }

    static func missing(_ name: String, _ decoder: Decoder) -> DecodingError {
        DecodingError.keyNotFound(AnyKey(name), .init(codingPath: decoder.codingPath, debugDescription: "missing \(name)"))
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
