import SwiftUI
import Charts
import SerenaCore

// Reusable charts of the Sleep screens: the hypnogram, the mini stage bar, the overnight vitals line,
// the trend chart and the sleep debt chart. Drawn with Swift Charts in Serena's palette.

/// One value on one wake day (trend and debt charts).
struct SleepDayValue: Identifiable, Equatable {
    let day: String
    let date: Date
    let value: Double

    var id: String { day }
}

// MARK: - Hypnogram

/// The night's stages over clock time: awake on the top row, then REM, core and deep sleep.
struct SleepHypnogramChart: View {
    let segments: [StageSegment]
    let clock: DayClock
    /// Without axes, for the Sleep tab's card.
    var compact = false

    fileprivate struct Block: Identifiable {
        let id: Int
        let start: Date
        let end: Date
        let stage: SleepStage
        /// 3 = top row (awake) … 0 = bottom row (deep).
        var level: Double { Double(3 - stage.row) }
    }

    fileprivate struct Step: Identifiable {
        let id: Int
        let at: Date
        let from: Double
        let to: Double
    }

    private var blocks: [Block] {
        let sorted = segments.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        var result: [Block] = []
        for segment in sorted {
            result.append(Block(id: result.count, start: segment.start, end: segment.end, stage: segment.stage))
        }
        return result
    }

    private var steps: [Step] {
        let list = blocks
        guard list.count > 1 else { return [] }
        var result: [Step] = []
        for index in 1..<list.count where list[index].level != list[index - 1].level {
            result.append(Step(id: index, at: list[index].start, from: list[index - 1].level + 0.5,
                               to: list[index].level + 0.5))
        }
        return result
    }

    private var domain: ClosedRange<Date>? {
        guard let first = blocks.first?.start, let last = blocks.map(\.end).max(), last > first else { return nil }
        return first...last
    }

    var body: some View {
        let domain = self.domain
        Group {
            if compact {
                chart
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
            } else {
                chart
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .hour, count: 2)) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let date = value.as(Date.self), SleepAxis.labelFits(date, in: domain, share: 0.1) {
                                    Text(SerenaFormat.clock(date, clock: clock))
                                }
                            }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading, values: [0.5, 1.5, 2.5, 3.5]) { value in
                            AxisValueLabel {
                                if let level = value.as(Double.self) {
                                    Text(Self.rowTitle(level))
                                }
                            }
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Schlafphasen")
        .accessibilityValue(summary)
    }

    private var chart: some View {
        let blocks = self.blocks
        let steps = self.steps
        return Chart {
            ForEach(steps) { step in
                RuleMark(x: .value("Wechsel", step.at),
                         yStart: .value("Von", step.from),
                         yEnd: .value("Bis", step.to))
                    .foregroundStyle(Palette.inkSoft.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(blocks) { block in
                RectangleMark(xStart: .value("Beginn", block.start),
                              xEnd: .value("Ende", block.end),
                              yStart: .value("Unten", block.level + 0.14),
                              yEnd: .value("Oben", block.level + 0.86))
                    .foregroundStyle(Palette.stage(block.stage).opacity(block.stage == .inBed ? 0.45 : 1))
                    .cornerRadius(compact ? 2 : 3)
            }
        }
        .chartYScale(domain: 0.0...4.0)
        .modifier(SleepDateDomain(domain: domain))
    }

    /// The row's name on the y axis (top to bottom: awake, REM, core, deep).
    static func rowTitle(_ level: Double) -> String {
        switch Int(level) {
        case 3: SleepStage.awake.title
        case 2: SleepStage.rem.title
        case 1: SleepStage.core.title
        default: SleepStage.deep.title
        }
    }

    /// "Tiefschlaf 1 h 12 min, REM-Schlaf 1 h 40 min, …" for VoiceOver.
    private var summary: String {
        var minutes: [SleepStage: Double] = [:]
        for block in blocks {
            minutes[block.stage, default: 0] += block.end.timeIntervalSince(block.start) / 60
        }
        let order: [SleepStage] = [.deep, .core, .rem, .asleep, .awake]
        let parts = order.compactMap { stage -> String? in
            guard let value = minutes[stage], value >= 1 else { return nil }
            return "\(stage.title) \(SerenaFormat.duration(value))"
        }
        guard let first = blocks.first?.start, let last = blocks.map(\.end).max() else { return "Keine Daten" }
        let span = "\(SerenaFormat.clock(first, clock: clock)) bis \(SerenaFormat.clock(last, clock: clock))"
        return ([span] + parts).joined(separator: ", ")
    }
}

/// Fixes a chart's x axis to a date range when there is one.
private struct SleepDateDomain: ViewModifier {
    let domain: ClosedRange<Date>?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let domain {
            content.chartXScale(domain: domain)
        } else {
            content
        }
    }
}

/// X-axis helpers. Swift Charts cuts a date label that has no room before the plot's trailing edge to
/// "…", so such a label is left out (its grid line stays).
private enum SleepAxis {
    /// Whether a label that starts at `date` fits: at least `share` of the axis (about the label's width)
    /// is left after it.
    static func labelFits(_ date: Date, in domain: ClosedRange<Date>?, share: Double) -> Bool {
        guard let domain else { return true }
        let total = domain.upperBound.timeIntervalSince(domain.lowerBound)
        guard total > 0 else { return true }
        return domain.upperBound.timeIntervalSince(date) >= total * share
    }

    /// The whole days a chart of day values spans (each value sits at its wake day's noon).
    static func days(_ first: Date?, _ last: Date?) -> ClosedRange<Date>? {
        guard let first, let last, last >= first else { return nil }
        return first.addingTimeInterval(-12 * 3600)...last.addingTimeInterval(12 * 3600)
    }
}

// MARK: - Mini stage bar

/// A thin bar of the night's stages in time order (history rows).
struct SleepStageBar: View {
    let segments: [StageSegment]
    var height: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            let parts = segments.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
            guard let first = parts.first?.start, let last = parts.map(\.end).max(), last > first else { return }
            let total = last.timeIntervalSince(first)
            for part in parts {
                let x = size.width * CGFloat(part.start.timeIntervalSince(first) / total)
                let width = max(1, size.width * CGFloat(part.end.timeIntervalSince(part.start) / total))
                let rect = CGRect(x: x, y: 0, width: width, height: size.height)
                context.fill(Path(rect), with: .color(Palette.stage(part.stage)))
            }
        }
        .frame(height: height)
        .background(Palette.hairline)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

// MARK: - Overnight vitals

/// An overnight reading as a line (or dots) with the night's average and your typical band.
struct SleepVitalsChart: View {
    let values: [TimedValue]
    let color: Color
    let clock: DayClock
    var average: Double?
    var band: ClosedRange<Double>?
    /// A reference line (SpO2: 90 %).
    var guide: Double?
    /// Dots instead of a line (SpO2).
    var showsDots = false
    /// Multiplies every reading for display (SpO2: 0…1 → %).
    var scale: Double = 1

    fileprivate struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }

    private var points: [Point] {
        let sorted = values.filter { $0.value.isFinite }.sorted { $0.start < $1.start }
        var result: [Point] = []
        for value in sorted {
            result.append(Point(id: result.count, date: value.midpoint, value: value.value * scale))
        }
        return result
    }

    private var yDomain: ClosedRange<Double> {
        var all = points.map(\.value)
        if let average { all.append(average) }
        if let band { all.append(contentsOf: [band.lowerBound, band.upperBound]) }
        if let guide { all.append(guide) }
        guard var low = all.min(), var high = all.max() else { return 0...1 }
        if high - low < 1 {
            low -= 1
            high += 1
        }
        let pad = (high - low) * 0.12
        return (low - pad)...(high + pad)
    }

    var body: some View {
        let points = self.points
        let first = points.first?.date
        let last = points.last?.date
        let xDomain: ClosedRange<Date>? = first.flatMap { start in
            last.flatMap { end in end > start ? start...end : nil }
        }
        Chart {
            if let band, let first, let last, last > first {
                RectangleMark(xStart: .value("Beginn", first),
                              xEnd: .value("Ende", last),
                              yStart: .value("Typisch von", band.lowerBound),
                              yEnd: .value("Typisch bis", band.upperBound))
                    .foregroundStyle(color.opacity(0.14))
            }
            if let guide {
                RuleMark(y: .value("Richtwert", guide))
                    .foregroundStyle(Palette.inkSoft.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            if showsDots {
                ForEach(points) { point in
                    PointMark(x: .value("Zeit", point.date), y: .value("Wert", point.value))
                        .foregroundStyle(color)
                        .symbolSize(18)
                }
            } else {
                ForEach(points) { point in
                    LineMark(x: .value("Zeit", point.date), y: .value("Wert", point.value))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
            if let average {
                RuleMark(y: .value("Durchschnitt", average))
                    .foregroundStyle(color.opacity(0.85))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
        }
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 2)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self), SleepAxis.labelFits(date, in: xDomain, share: 0.1) {
                        Text(SerenaFormat.clock(date, clock: clock))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(SleepTrendFormat.axisNumber(number))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Trends

/// A metric over days: bars or a line, your typical band, the rolling average and the selected day.
struct SleepTrendChart: View {
    let metric: TrendMetric
    let values: [SleepDayValue]
    let rolling: [SleepDayValue]
    let band: ClosedRange<Double>?
    let usesBars: Bool
    let range: SleepTrendRange
    let clock: DayClock
    @Binding var selection: Date?

    private var color: Color { Palette.metric(metric) }

    /// The value nearest to the selected date.
    var selected: SleepDayValue? {
        guard let selection else { return nil }
        return values.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    private var yDomain: ClosedRange<Double> {
        var all = values.map(\.value) + rolling.map(\.value)
        if let band { all.append(contentsOf: [band.lowerBound, band.upperBound]) }
        if usesBars || metric == .sleepBank { all.append(0) }
        guard var low = all.min(), var high = all.max() else { return 0...1 }
        if high - low < 1 {
            low -= 1
            high += 1
        }
        let pad = (high - low) * 0.1
        let bottom = usesBars && low >= 0 ? 0 : low - pad
        return bottom...(high + pad)
    }

    private func barColor(_ item: SleepDayValue) -> Color {
        let base: Color
        if metric == .sleepBank {
            base = item.value < 0 ? Palette.awake : Palette.good
        } else {
            base = color
        }
        guard let chosen = selected else { return base.opacity(0.85) }
        return chosen.day == item.day ? base : base.opacity(0.45)
    }

    var body: some View {
        let values = self.values
        let rolling = self.rolling
        let first = values.first?.date
        let last = values.last?.date
        let chosen = selected
        let yDomain = self.yDomain
        let yValues = SleepTrendFormat.axisValues(metric, in: yDomain)
        let inHours = SleepTrendFormat.stepsInHours(yValues)
        let xDomain = SleepAxis.days(first, last)
        Chart {
            if let band, let first, let last, last > first {
                RectangleMark(xStart: .value("Beginn", first),
                              xEnd: .value("Ende", last),
                              yStart: .value("Typisch von", band.lowerBound),
                              yEnd: .value("Typisch bis", band.upperBound))
                    .foregroundStyle(color.opacity(0.13))
            }
            if usesBars {
                ForEach(values) { item in
                    BarMark(x: .value("Tag", item.date, unit: .day), y: .value("Wert", item.value))
                        .foregroundStyle(barColor(item))
                        .cornerRadius(3)
                }
            } else {
                ForEach(values) { item in
                    LineMark(x: .value("Tag", item.date, unit: .day), y: .value("Wert", item.value),
                             series: .value("Reihe", "Nacht"))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    PointMark(x: .value("Tag", item.date, unit: .day), y: .value("Wert", item.value))
                        .foregroundStyle(color)
                        .symbolSize(values.count > 60 ? 8 : 22)
                }
            }
            ForEach(rolling) { item in
                LineMark(x: .value("Tag", item.date, unit: .day), y: .value("Schnitt", item.value),
                         series: .value("Reihe", "Schnitt"))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Palette.ink.opacity(0.65))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            }
            if let chosen {
                RuleMark(x: .value("Auswahl", chosen.date, unit: .day))
                    .foregroundStyle(Palette.inkSoft.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartYScale(domain: yDomain)
        .chartXSelection(value: $selection)
        .chartXAxis {
            AxisMarks(values: .stride(by: range.axisComponent, count: range.axisCount)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self),
                       SleepAxis.labelFits(date, in: xDomain, share: range.axisLabelShare) {
                        Text(SleepDates.string(date, format: range.axisFormat, clock: clock))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: yValues) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(SleepTrendFormat.axis(metric, number, hours: inHours))
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verlauf \(metric.title)")
        .accessibilityValue(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        guard !values.isEmpty else { return "Keine Daten" }
        let mean = values.map(\.value).reduce(0, +) / Double(values.count)
        var text = "\(SleepText.nights(values.count)), Durchschnitt \(metric.text(mean))"
        if let band {
            text += ", typisch \(metric.text(band.lowerBound)) bis \(metric.text(band.upperBound))"
        }
        return text
    }
}

/// The ranges of the trend detail.
enum SleepTrendRange: Int, CaseIterable, Identifiable {
    case week = 7
    case month = 30
    case quarter = 90
    case year = 365

    var id: Int { rawValue }
    var days: Int { rawValue }

    var title: String {
        switch self {
        case .week: "7 Tage"
        case .month: "30 Tage"
        case .quarter: "90 Tage"
        case .year: "1 Jahr"
        }
    }

    /// The period before, in the dative for "Gegenüber …": "den 30 Tagen davor", "dem Jahr davor".
    var previousTitle: String {
        switch self {
        case .week: "den 7 Tagen davor"
        case .month: "den 30 Tagen davor"
        case .quarter: "den 90 Tagen davor"
        case .year: "dem Jahr davor"
        }
    }

    /// Nights in the rolling average.
    var rollingWindow: Int { self == .year ? 30 : 7 }

    var axisComponent: Calendar.Component {
        switch self {
        case .week, .month: .day
        case .quarter, .year: .month
        }
    }

    var axisCount: Int {
        switch self {
        case .week: 1
        case .month: 7
        case .quarter: 1
        case .year: 2
        }
    }

    var axisFormat: String {
        switch self {
        case .week: "EEEEEE"
        case .month: "d. MMM"
        case .quarter, .year: "MMM"
        }
    }

    /// About how much of the axis width one date label takes ("Mo", "23. Nov.", "Dez.").
    var axisLabelShare: Double {
        switch self {
        case .week: 0.05
        case .month: 0.14
        case .quarter, .year: 0.1
        }
    }
}

/// Number formats of the trend screens.
enum SleepTrendFormat {
    /// Axis labels: "6 h", "15 min", "+2 h", "22:30", "85 %", "58". `hours`: the duration axis steps
    /// in whole hours, so zero reads "0 h" (else "0 min").
    static func axis(_ metric: TrendMetric, _ value: Double, hours: Bool = true) -> String {
        switch metric {
        case .bedtime, .wakeTime:
            return SerenaFormat.clock(Int(value.rounded()) + 12 * 60)
        case .timeAsleep, .rem, .deep, .latency:
            return axisDuration(value, hours: hours, signed: false)
        case .sleepBank:
            return axisDuration(value, hours: hours, signed: true)
        case .heartRateDip, .efficiency:
            return SerenaFormat.percent(value / 100)
        case .sleepScore, .recovery, .sleepingHeartRate, .hrv, .respiratoryRate:
            return axisNumber(value)
        }
    }

    /// Minutes on an axis: "8 h", "15 min", "−4 h" (signed: also "+2 h"); zero as "0 h" or "0 min".
    static func axisDuration(_ minutes: Double, hours: Bool, signed: Bool) -> String {
        let rounded = minutes.rounded()
        if rounded == 0 { return hours ? "0 h" : "0 min" }
        let text = SerenaFormat.duration(rounded)
        guard signed || rounded < 0 else { return text }
        return (rounded > 0 ? "+" : "−") + text
    }

    /// A bare axis number with a decimal comma, without a trailing ",0": 58 → "58", 14.5 → "14,5".
    static func axisNumber(_ value: Double) -> String {
        let text = SerenaFormat.oneDecimal(value)
        return text.hasSuffix(",0") ? String(text.dropLast(2)) : text
    }

    /// Where a trend chart's y axis has its marks, at most five inside `domain`: whole hours for
    /// durations (5 to 30 minute steps while the values stay under an hour), round clock times and
    /// round numbers – "0 h, 2 h, 4 h, 6 h, 8 h", "22:00, 22:30, 23:00", "0 %, 25 %, 50 %".
    static func axisValues(_ metric: TrendMetric, in domain: ClosedRange<Double>) -> [Double] {
        switch metric {
        case .timeAsleep, .rem, .deep, .latency, .sleepBank:
            return marks(in: domain, steps: [5, 10, 15, 20, 30, 60, 120, 180, 240, 360, 480, 720, 1440]) {
                abs($0) < 60 || $0.truncatingRemainder(dividingBy: 60) == 0
            }
        case .bedtime, .wakeTime:
            let round = marks(in: domain, steps: [10, 15, 20, 30, 60, 120, 180, 240, 360])
            // Times only a few minutes apart, with no round time between them: whole minutes rather than
            // an axis without labels.
            return round.isEmpty ? marks(in: domain, steps: [1, 2, 5]) : round
        case .sleepScore, .heartRateDip, .efficiency, .recovery, .sleepingHeartRate, .hrv, .respiratoryRate:
            return marks(in: domain, steps: [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000])
        }
    }

    /// Whether duration marks step in whole hours (labels "0 h", not "0 min").
    static func stepsInHours(_ values: [Double]) -> Bool {
        guard values.count > 1 else { return values.allSatisfy { abs($0) >= 60 || $0 == 0 } }
        return values[1] - values[0] >= 60
    }

    /// The multiples of the first step that puts at most `maxCount` marks inside `domain`, every one
    /// passing `accept`.
    private static func marks(in domain: ClosedRange<Double>, steps: [Double], maxCount: Int = 5,
                              accept: (Double) -> Bool = { _ in true }) -> [Double] {
        for step in steps {
            let first = (domain.lowerBound / step).rounded(.up)
            let last = (domain.upperBound / step).rounded(.down)
            guard first.isFinite, last.isFinite, last >= first, last - first < Double(maxCount) else { continue }
            let values = stride(from: first, through: last, by: 1).map { $0 * step }
            if values.allSatisfy(accept) { return values }
        }
        return []
    }

    /// A difference between two averages: "+12 min", "−3 %", "15 min später".
    static func change(_ metric: TrendMetric, _ difference: Double) -> String {
        switch metric {
        case .bedtime, .wakeTime:
            let minutes = abs(difference).rounded()
            if minutes < 1 { return "gleich" }
            return "\(SerenaFormat.duration(minutes)) \(difference > 0 ? "später" : "früher")"
        case .timeAsleep, .rem, .deep, .latency, .sleepBank:
            return SerenaFormat.signedDuration(difference)
        case .sleepScore, .heartRateDip, .efficiency, .recovery, .sleepingHeartRate, .hrv, .respiratoryRate:
            let sign = difference > 0.05 ? "+" : (difference < -0.05 ? "−" : "±")
            return sign + metric.text(abs(difference))
        }
    }
}

// MARK: - Sleep debt

/// The last 14 nights: each night's balance (slept − need) as a bar, the running debt as a line.
struct SleepDebtChart: View {
    let nights: [SleepDebt.Night]
    let clock: DayClock

    fileprivate struct Item: Identifiable {
        let day: String
        let date: Date
        let balanceHours: Double
        let debtHours: Double
        var id: String { day }
    }

    private var items: [Item] {
        nights.compactMap { night -> Item? in
            guard let date = SleepDates.date(night.wakeDay, clock: clock) else { return nil }
            return Item(day: night.wakeDay, date: date, balanceHours: night.balanceMinutes / 60,
                        debtHours: -night.debtAfterMinutes / 60)
        }
    }

    /// Whole-hour marks that take in every bar, the line and zero: "−4 h", "−2 h", "0 h", "+2 h".
    private static func hourScale(_ items: [Item]) -> (domain: ClosedRange<Double>, values: [Double]) {
        let all = items.flatMap { [$0.balanceHours, $0.debtHours] }.filter(\.isFinite) + [0]
        let low = all.min() ?? 0
        let high = all.max() ?? 0
        for step in [1.0, 2, 3, 4, 6, 8, 12, 24] {
            let first = (low / step).rounded(.down)
            var last = (high / step).rounded(.up)
            if last == first { last += 1 }
            guard last - first < 5 else { continue }
            return ((first * step)...(last * step), stride(from: first, through: last, by: 1).map { $0 * step })
        }
        return (low...max(high, low + 1), [])
    }

    var body: some View {
        let items = self.items
        let scale = Self.hourScale(items)
        let xDomain = SleepAxis.days(items.first?.date, items.last?.date)
        Chart {
            RuleMark(y: .value("Null", 0.0))
                .foregroundStyle(Palette.hairline)
            ForEach(items) { item in
                BarMark(x: .value("Nacht", item.date, unit: .day), y: .value("Bilanz", item.balanceHours))
                    .foregroundStyle(item.balanceHours >= 0 ? Palette.good.opacity(0.8) : Palette.awake.opacity(0.8))
                    .cornerRadius(2)
            }
            ForEach(items) { item in
                LineMark(x: .value("Nacht", item.date, unit: .day), y: .value("Schuld", item.debtHours),
                         series: .value("Reihe", "Schuld"))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Palette.ink.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
        .chartYScale(domain: scale.domain)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self), SleepAxis.labelFits(date, in: xDomain, share: 0.12) {
                        Text(SleepDates.string(date, format: "d.M.", clock: clock))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: scale.values) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let hours = value.as(Double.self) {
                        Text(SleepTrendFormat.axisDuration(hours * 60, hours: true, signed: true))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
