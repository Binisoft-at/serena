import Foundation

/// Serena's analysis → the Hera sleep file (`HeraSleepFile`, format in HeraSleepFormat.swift).
///
/// Reads only what a night's score, need and debt say, plus when the night was and where it came from –
/// never vitals (heart rate, HRV, breathing, oxygen, temperature), stage minutes, notes, tags or ratings.
/// Hera reads those from Apple Health itself and owns everything about recovery.
///
/// Takes plain values instead of a whole `SleepAnalysis`, so tests can hand-build the nights.
public enum HeraFeed {
    /// Version of the sleep-score formula (`SleepScore`) the file's nights are computed with. Bump it whenever
    /// the formula changes (weights, contributors, curves): Hera then knows that every night was recomputed.
    /// - 1 = the formula Serena 1.0 ships with (duration 40, continuity 25, timing 25 incl. wake-time
    ///   consistency, depth 5, latency 5).
    /// - 2 = continuity counts only what was measured. One asleep block with nothing around it (no in-bed
    ///   window, no awake time, no stages, no second block; `NightMetrics.efficiencyMeasured` false) has no
    ///   continuity: the part is left out and the others are re-weighted, like a missing depth or latency
    ///   (was: efficiency 100 % → continuity 100). A night whose time awake was typed in as a total
    ///   (`NightLog.awakeMinutes` ≥ 1, with or without parts; `NightMetrics.awakeningsMeasured` false) has an
    ///   unknown number of wake-ups: continuity is (0.40 · efficiency + 0.35 · wake after sleep onset) / 0.75
    ///   (was: + 0.25 · awakenings, the typed total counted as one wake-up). A night in parts without typed
    ///   minutes still counts its breaks. Curves, weights and everything else are unchanged.
    /// - 3: stricter, chosen by the owner. Weights duration 40 · continuity 20 · timing 10 · depth 25 ·
    ///   latency 5 (were 40 · 25 · 25 · 5 · 5). Duration: each 10 % short of the need costs 20 points
    ///   (`100 − 200 · (1 − asleep/need)`, was 150). Depth: deep 60 % · REM 40 % (was 50 · 50), and a share
    ///   below its healthy range scores `100 · (share / lower)²` (was linear `100 · share / lower`). Continuity,
    ///   timing, latency curves, labels and re-weighting are unchanged.
    public static let scoreVersion = 3

    /// The file for `now`: every analysed night of today and the 62 days before (nights after `today` stay in,
    /// as the analysis has them), ascending by day, plus tonight.
    /// - Parameters:
    ///   - nights: the analysed nights (`SleepAnalysis.nights.values`), any order. Nights without metrics,
    ///     score or need are left out.
    ///   - tonight: `SleepAnalysis.tonight`.
    ///   - today: the local day of `now` ("2026-12-22").
    ///   - appVersion: Serena's marketing version.
    public static func file(nights: [NightAnalysis], tonight: TonightOutlook?, today: String, now: Date,
                            clock: DayClock, appVersion: String) -> HeraSleepFile {
        let first = clock.day(today, adding: -HeraSleep.keepDays)
        let entries = nights
            .filter { $0.wakeDay >= first }
            .sorted { $0.wakeDay < $1.wakeDay }
            .compactMap { night($0, clock: clock) }
        return HeraSleepFile(appVersion: appVersion, generatedAt: clock.stamp(now), timeZone: clock.timeZone.identifier,
                             scoreVersion: scoreVersion, nights: entries, tonight: tonight.map(self.tonight))
    }

    /// One night as Hera gets it; nil without metrics, score or need.
    public static func night(_ night: NightAnalysis, clock: DayClock) -> HeraSleepFile.Night? {
        guard let metrics = night.metrics, let score = night.score, let need = night.need else { return nil }
        func part(_ factor: SleepScore.Factor) -> Int? { score.contributor(factor)?.score }
        let components = HeraSleepFile.Components(duration: part(.duration), continuity: part(.continuity),
                                                  timing: part(.timing), depth: part(.depth), latency: part(.latency))
        let debt = night.debt.flatMap { $0.hasData ? whole($0.minutes) : nil }
        return HeraSleepFile.Night(day: night.wakeDay, score: score.score, components: components,
                                   asleepMin: whole(metrics.asleepMinutes), needMin: need.totalMinutes,
                                   baseNeedMin: need.base.minutes, debtMin: debt,
                                   bankMin: SleepTrends.bank(night).map(whole),
                                   sleepStart: clock.stamp(metrics.sleepOnset), sleepEnd: clock.stamp(metrics.finalWake),
                                   source: night.isDiaryOnly ? "diary" : "health")
    }

    /// The coming night: its need and the debt it starts with.
    public static func tonight(_ tonight: TonightOutlook) -> HeraSleepFile.Tonight {
        HeraSleepFile.Tonight(day: tonight.wakeDay, needMin: tonight.need.totalMinutes,
                              baseNeedMin: tonight.need.base.minutes,
                              debtMin: tonight.debt.hasData ? whole(tonight.debt.minutes) : nil)
    }

    /// Minutes as a whole number (to nearest, halves away from zero: 437.5 → 438); 0 for anything not finite.
    static func whole(_ minutes: Double) -> Int {
        guard minutes.isFinite else { return 0 }
        return Int(max(-1e9, min(1e9, minutes)).rounded())
    }
}
