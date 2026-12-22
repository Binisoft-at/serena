import Foundation

/// One measurement for one day: last night's HRV, today's exercise minutes, …
///
/// For night values the day is the night's wake-up day (`DayClock`'s rule), so a baseline "before today"
/// never contains the night that is being judged.
public struct BaselineSample: Codable, Equatable, Hashable, Sendable {
    /// "2026-11-22"
    public var day: String
    public var value: Double

    public init(day: String, value: Double) {
        self.day = day
        self.value = value
    }
}

/// How values are transformed before they are averaged.
public enum BaselineTransform: String, Codable, Sendable {
    /// Plain arithmetic mean and SD (heart rate, breathing rate, temperature, activity).
    case none
    /// Natural logarithm first: HRV is right-skewed and its night-to-night spread grows with its level, so
    /// the HRV literature compares ln values (Plews et al. 2012, Buchheit 2014). Values ≤ 0 are skipped.
    case log
}

/// How wide "your normal" is around a baseline.
public enum BaselineRange: String, Codable, Sendable {
    /// Mean ± 1 SD: about two thirds of your days fall inside – the band Oura and Apple's Vitals draw.
    case oneSD
    /// Mean ± 0.5 SD, the "smallest worthwhile change": a day outside it is a real change, not noise
    /// (Hopkins 2000; used for HRV-guided training by Plews et al. 2013 and Buchheit 2014).
    case smallestWorthwhileChange

    public var multiplier: Double {
        switch self {
        case .oneSD: 1
        case .smallestWorthwhileChange: 0.5
        }
    }
}

/// Where a value lies relative to a person's normal range.
public enum BaselinePosition: String, Codable, Sendable {
    case below
    case within
    case above
}

/// A personal baseline: the rolling mean and spread of one measure over the last days, today excluded.
///
/// Why personal: resting heart rate, HRV and wrist temperature differ far more between people than from
/// one night to the next for the same person, so a value only means something against that person's own
/// history (Plews et al. 2013; Apple's wrist temperature and Vitals use the same idea). Why "today
/// excluded": the night being judged must not pull its own reference towards itself.
///
/// Mean and SD live on the transformed scale (ln for HRV); `typical` and `normalRange` are back in the
/// original units.
public struct Baseline: Codable, Equatable, Sendable {
    /// Days with a value in the window (several values on one day are averaged first).
    public var count: Int
    /// Mean on the transformed scale.
    public var mean: Double
    /// Sample standard deviation (n − 1) on the transformed scale; 0 with a single day.
    public var standardDeviation: Double
    public var transform: BaselineTransform
    /// The window the baseline was taken from (days before the judged day).
    public var windowDays: Int

    /// Fewer days than this and a baseline isn't trusted at all. Five matches Apple's wrist temperature,
    /// which shows deviations after five nights.
    public static let minimumCount = 5
    /// From this many days on the baseline counts fully: about two weeks covers a weekly rhythm twice,
    /// the calibration time Oura and WHOOP name for their baselines.
    public static let fullConfidenceCount = 14
    /// About a month: long enough to smooth single bad nights, short enough to follow training phases
    /// and seasons (WHOOP and Oura use 30-day and 2-month windows).
    public static let defaultWindowDays = 30

    public init(count: Int, mean: Double, standardDeviation: Double, transform: BaselineTransform = .none,
                windowDays: Int = Baseline.defaultWindowDays) {
        self.count = count
        self.mean = mean
        self.standardDeviation = standardDeviation
        self.transform = transform
        self.windowDays = windowDays
    }

    /// Enough days to compare against (≥ `minimumCount`).
    public var isCalibrated: Bool { count >= Self.minimumCount }

    /// Fully calibrated (≥ `fullConfidenceCount` days).
    public var isFullyCalibrated: Bool { count >= Self.fullConfidenceCount }

    /// 0 before calibration, 0.5 at `minimumCount` days rising linearly to 1 at `fullConfidenceCount`.
    /// Scores multiply a contributor's weight by it, so a young baseline has a smaller say.
    public var confidence: Double {
        guard isCalibrated else { return 0 }
        let span = Double(Self.fullConfidenceCount - Self.minimumCount)
        return min(1, 0.5 + 0.5 * Double(count - Self.minimumCount) / span)
    }

    /// The typical value in original units (for HRV the geometric mean, which is what "your usual" means
    /// on a log scale).
    public var typical: Double { original(mean) }

    /// Night-to-night variation relative to the typical value (0.12 = 12 %). For log baselines this is the
    /// coefficient of variation of a log-normal value, √(e^{SD²} − 1). nil with fewer than two days or a
    /// non-positive mean.
    public var coefficientOfVariation: Double? {
        guard count >= 2 else { return nil }
        switch transform {
        case .none:
            guard mean > 0 else { return nil }
            return standardDeviation / mean
        case .log:
            return (exp(standardDeviation * standardDeviation) - 1).squareRoot()
        }
    }

    /// A value on the baseline's scale (ln for HRV); nil when it can't be transformed.
    public func transformed(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        switch transform {
        case .none: return value
        case .log: return value > 0 ? log(value) : nil
        }
    }

    /// How many SDs `value` lies from the mean. `minimumSD` (on the transformed scale) keeps a very steady
    /// history from turning tiny differences into huge z-scores. nil with fewer than two days or no spread.
    public func zScore(_ value: Double, minimumSD: Double = 0) -> Double? {
        guard count >= 2, let x = transformed(value) else { return nil }
        let sd = max(standardDeviation, minimumSD)
        guard sd > 0 else { return nil }
        return (x - mean) / sd
    }

    /// `value` minus the typical value, in original units (+4 bpm, −0.3 °C).
    public func deviation(_ value: Double) -> Double { value - typical }

    /// Your normal range in original units: mean ± 1 SD or ± 0.5 SD, back-transformed.
    public func normalRange(_ range: BaselineRange = .oneSD, minimumSD: Double = 0) -> ClosedRange<Double> {
        let half = max(standardDeviation, minimumSD) * range.multiplier
        let low = original(mean - half)
        let high = original(mean + half)
        return min(low, high)...max(low, high)
    }

    /// Below, within or above the normal range.
    public func position(of value: Double, range: BaselineRange = .smallestWorthwhileChange,
                         minimumSD: Double = 0) -> BaselinePosition {
        let normal = normalRange(range, minimumSD: minimumSD)
        if value < normal.lowerBound { return .below }
        if value > normal.upperBound { return .above }
        return .within
    }

    func original(_ value: Double) -> Double {
        switch transform {
        case .none: return value
        case .log: return exp(value)
        }
    }

    /// The baseline for `day` from `samples`: the days in [day − windowDays, day − 1]. Several values on one
    /// day are averaged (on the transformed scale) so one day never weighs more than another. nil when no
    /// day in the window has a usable value.
    public static func compute(_ samples: [BaselineSample], before day: String,
                               windowDays: Int = Baseline.defaultWindowDays,
                               transform: BaselineTransform = .none) -> Baseline? {
        guard let today = BinisoftExchange.civilDays(day), windowDays > 0 else { return nil }
        let probe = Baseline(count: 0, mean: 0, standardDeviation: 0, transform: transform, windowDays: windowDays)
        var byDay: [Int: [Double]] = [:]
        for sample in samples {
            guard let ordinal = BinisoftExchange.civilDays(sample.day) else { continue }
            let age = today - ordinal
            guard age >= 1, age <= windowDays, let x = probe.transformed(sample.value) else { continue }
            byDay[ordinal, default: []].append(x)
        }
        let values = byDay.values.map { $0.reduce(0, +) / Double($0.count) }
        guard !values.isEmpty else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        var sd = 0.0
        if values.count >= 2 {
            let squares = values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +)
            sd = (squares / Double(values.count - 1)).squareRoot()
        }
        return Baseline(count: values.count, mean: mean, standardDeviation: sd, transform: transform,
                        windowDays: windowDays)
    }

    /// Convenience for a dictionary of values per day.
    public static func compute(_ values: [String: Double], before day: String,
                               windowDays: Int = Baseline.defaultWindowDays,
                               transform: BaselineTransform = .none) -> Baseline? {
        compute(values.map { BaselineSample(day: $0.key, value: $0.value) }, before: day, windowDays: windowDays,
                transform: transform)
    }
}

/// Small text and math helpers shared by the scores (internal; prefixed to stay unique in the module).
enum ScoringFormat {
    /// 440 → "7 h 20 min", 480 → "8 h", 45 → "45 min".
    static func duration(_ minutes: Double) -> String {
        let total = Int(abs(minutes).rounded())
        let h = total / 60
        let m = total % 60
        if h == 0 { return "\(m) min" }
        if m == 0 { return "\(h) h" }
        return "\(h) h \(m) min"
    }

    /// 0.917 → "92 %" (de_AT: space before the sign).
    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded())) %"
    }

    /// A decimal number with a decimal comma: 14.66 → "14,7". `String(format:)` always writes a point
    /// (POSIX), so the result is the same on Linux and Apple platforms.
    static func decimal(_ value: Double, decimals: Int = 1) -> String {
        String(format: "%.\(decimals)f", value).replacingOccurrences(of: ".", with: ",")
    }

    /// One decimal with an explicit sign: 0.34 → "+0,3", −1.25 → "−1,3" (typographic minus).
    static func signed(_ value: Double, decimals: Int = 1) -> String {
        let factor = pow(10, Double(decimals))
        let rounded = (value * factor).rounded() / factor
        let body = decimal(abs(rounded), decimals: decimals)
        if rounded > 0 { return "+" + body }
        if rounded < 0 { return "−" + body }
        return body
    }

    /// A count with the right noun form: (1, "Wachphase", "Wachphasen") → "1 Wachphase", 3 → "3 Wachphasen".
    static func plural(_ count: Int, _ one: String, _ many: String) -> String {
        "\(count) \(count == 1 ? one : many)"
    }

    /// How often: 1 → "einmal", 2 → "2-mal".
    static func times(_ count: Int) -> String {
        count == 1 ? "einmal" : "\(count)-mal"
    }

    /// Piecewise-linear curve through `points` (x ascending); flat outside them.
    static func curve(_ x: Double, _ points: [(Double, Double)]) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for i in 1..<points.count where x <= points[i].0 {
            let (x0, y0) = points[i - 1]
            let (x1, y1) = points[i]
            guard x1 > x0 else { return y1 }
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
        }
        return last.1
    }

    static func clamp(_ x: Double, _ low: Double = 0, _ high: Double = 100) -> Double {
        min(high, max(low, x))
    }
}
