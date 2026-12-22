import SwiftUI
import Charts
import SerenaCore

/// "Energie heute" on the Nächte tab (SerenaCore `EnergyForecast`, the two-process model, from last night
/// and your rhythm): a smooth line from the wake-up to the usual bedtime with "Jetzt" marked, then the
/// landmarks of the day as tiles. Today's night only.
struct SleepEnergyCard: View {
    let forecast: EnergyForecast
    let clock: DayClock
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let landmarks = SleepEnergyLandmark.of(forecast)
        // Two columns; one at the accessibility sizes, so "Morgenmüdigkeit bis" keeps its words whole.
        let columns = dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible(), alignment: .leading)]
            : [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]
        VStack(alignment: .leading, spacing: 14) {
            CaptionLabel(title: "Energie", symbol: "bolt.fill", color: Palette.accent)
            // The "Jetzt" marker moves once a minute; nothing else on the card moves.
            TimelineView(.everyMinute) { context in
                SleepEnergyChart(forecast: forecast, landmarks: landmarks, clock: clock, now: context.date)
            }
            .frame(height: 180)
            LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.item) {
                ForEach(landmarks) { landmark in
                    SleepEnergyTile(landmark: landmark, clock: clock)
                }
            }
        }
        .serenaCard()
    }
}

/// A point of the day worth knowing: grogginess over, the highs, the dip, the wind-down.
struct SleepEnergyLandmark: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let date: Date
    let level: Double
    let color: Color

    static func of(_ forecast: EnergyForecast) -> [SleepEnergyLandmark] {
        var list: [SleepEnergyLandmark] = []
        let groggy = forecast.grogginessEnds
        list.append(SleepEnergyLandmark(id: "groggy", title: "Morgenmüdigkeit bis", symbol: "sunrise.fill", date: groggy,
                                        level: forecast.level(at: groggy) ?? 0, color: Palette.core))
        if let dip = forecast.dip, forecast.peaks.count == 2 {
            let first = forecast.peaks[0]
            let second = forecast.peaks[1]
            list.append(SleepEnergyLandmark(id: "peak", title: "Hoch", symbol: "arrow.up.circle.fill", date: first.date,
                                            level: first.level, color: Palette.accent))
            list.append(SleepEnergyLandmark(id: "dip", title: "Tief", symbol: "arrow.down.circle.fill", date: dip.date,
                                            level: dip.level, color: Palette.awake))
            list.append(SleepEnergyLandmark(id: "second", title: "Zweites Hoch", symbol: "arrow.up.circle", date: second.date,
                                            level: second.level, color: Palette.accent))
        } else if let peak = forecast.peaks.first {
            list.append(SleepEnergyLandmark(id: "peak", title: "Hoch", symbol: "arrow.up.circle.fill", date: peak.date,
                                            level: peak.level, color: Palette.accent))
        }
        let windDown = forecast.windDown.start
        list.append(SleepEnergyLandmark(id: "wind-down", title: "Abendroutine ab", symbol: "moon.fill", date: windDown,
                                        level: forecast.level(at: windDown) ?? 0, color: Palette.rem))
        return list
    }
}

private struct SleepEnergyChart: View {
    let forecast: EnergyForecast
    let landmarks: [SleepEnergyLandmark]
    let clock: DayClock
    let now: Date

    var body: some View {
        let nowLevel = forecast.level(at: now)
        Chart {
            ForEach(forecast.points, id: \.date) { (point: EnergyPoint) in
                AreaMark(x: .value("Uhrzeit", point.date), y: .value("Energie", point.level))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(areaFill)
                LineMark(x: .value("Uhrzeit", point.date), y: .value("Energie", point.level))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Palette.accent)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            ForEach(landmarks) { (landmark: SleepEnergyLandmark) in
                PointMark(x: .value("Uhrzeit", landmark.date), y: .value("Energie", landmark.level))
                    .foregroundStyle(landmark.color)
                    .symbolSize(40)
            }
            if let nowLevel {
                RuleMark(x: .value("Uhrzeit", now))
                    .foregroundStyle(Palette.textSecondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                PointMark(x: .value("Uhrzeit", now), y: .value("Energie", nowLevel))
                    .foregroundStyle(Palette.textPrimary)
                    .symbolSize(90)
                    .annotation(position: .top) {
                        Text("Jetzt")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Palette.textPrimary)
                    }
            }
        }
        .chartYScale(domain: 0.0...100.0)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 3)) { value in
                AxisGridLine()
                    .foregroundStyle(Palette.divider)
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(SerenaFormat.clock(date, clock: clock))
                            .font(.caption2)
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Energiekurve für heute")
        .accessibilityValue(forecast.summary(clock: clock))
    }

    /// The soft, solid fill under the curve (no gradient: gradients belong to the Buddy tile only).
    private var areaFill: Color {
        Palette.accent.opacity(0.14)
    }
}

private struct SleepEnergyTile: View {
    let landmark: SleepEnergyLandmark
    let clock: DayClock

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.tight) {
            Image(systemName: landmark.symbol)
                .foregroundStyle(landmark.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(landmark.title)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(SerenaFormat.clock(landmark.date, clock: clock))
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(Palette.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
