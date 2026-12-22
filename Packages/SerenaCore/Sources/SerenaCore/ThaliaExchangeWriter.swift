import Foundation

/// Writes Serena's day files and `source.json` (Binisoft exchange v1) into `appFolder` = `<Group>/Serena`.
/// Foundation only, so the whole file logic is tested on Linux with a temporary folder.
public enum ThaliaExchangeWriter {
    /// A day file could not be written. The other days and the clean-up still ran; the next pass tries again.
    public struct SyncFailure: Error {
        /// The first error.
        public let error: any Error
        /// Other files on disk changed in the same pass (Thalia should still be told).
        public let changed: Bool
    }

    /// `facts`: all facts of the last 62 days from Serena's own synced store, by day ("2026-11-22").
    /// Writes only days whose facts changed (compared without `generatedAt`), writes `"facts":[]` for a day
    /// that had a file and now has nothing, never creates a file for a day that never had anything, and
    /// removes files older than 62 days. Returns true when something on disk changed. A day file that can't
    /// be written doesn't stop the other days: they and the clean-up run first, then `SyncFailure` is thrown.
    @discardableResult
    public static func sync(_ facts: [String: [ExchangeFact]], source: String, appFolder: URL, today: String,
                            now: Date = Date(), timeZone: TimeZone = .current) throws -> Bool {
        let manager = FileManager.default
        var changed = false
        var firstError: (any Error)?
        for offset in 0...BinisoftExchange.keepDays {
            guard let day = BinisoftExchange.day(today, adding: -offset) else { continue }
            let url = BinisoftExchange.dayFileURL(appFolder: appFolder, day: day)
            let sorted = ThaliaFeed.sorted(facts[day] ?? [])
            let old = try? Data(contentsOf: url)
            if old == nil && sorted.isEmpty { continue }
            if let old, case .success(let read) = ExchangeReader.dayFile(old),
               let same = try? ExchangeDayFile(source: source, day: day, generatedAt: read.file.generatedAt,
                                               facts: sorted).encoded(),
               same == old { continue }
            let file = ExchangeDayFile(source: source, day: day, generatedAt: ExchangeDate.string(now, timeZone: timeZone),
                                       facts: sorted)
            do {
                try BinisoftExchange.write(file.encoded(), to: url)
                changed = true
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        let days = BinisoftExchange.daysFolder(appFolder: appFolder)
        let names = (try? manager.contentsOfDirectory(atPath: days.path)) ?? []
        for name in BinisoftExchange.expiredDayFiles(names, today: today) {
            if (try? manager.removeItem(at: days.appendingPathComponent(name))) != nil { changed = true }
        }
        if let firstError { throw SyncFailure(error: firstError, changed: changed) }
        return changed
    }

    /// `source.json`: written at once when the refs or the app version changed, otherwise at most once a
    /// day (heartbeat – Thalia shows "last seen"). Returns true when written.
    @discardableResult
    public static func writeSource(refs: [ExchangeRef], app: String, appVersion: String, appFolder: URL,
                                   now: Date = Date(), timeZone: TimeZone = .current) throws -> Bool {
        let source = BinisoftExchange.sourceID(app)
        let url = BinisoftExchange.exchangeFolder(appFolder: appFolder).appendingPathComponent(BinisoftExchange.sourceFileName)
        let today = ExchangeDate.day(now, timeZone: timeZone)
        let sortedRefs = refs.sorted { $0.id < $1.id }
        if let old = try? Data(contentsOf: url), case .success(let info) = ExchangeReader.source(old),
           info.source == source, info.appVersion == appVersion, info.refs == sortedRefs,
           let written = info.generatedDate, ExchangeDate.day(written, timeZone: timeZone) == today {
            return false
        }
        let info = ExchangeSourceInfo(source: source, app: app, appVersion: appVersion,
                                      generatedAt: ExchangeDate.string(now, timeZone: timeZone), refs: sortedRefs)
        try BinisoftExchange.write(BinisoftExchange.encode(info), to: url)
        return true
    }

    /// The days a sync covers: today and the 62 days before.
    public static func coveredDays(today: String) -> [String] {
        (0...BinisoftExchange.keepDays).compactMap { BinisoftExchange.day(today, adding: -$0) }
    }
}
