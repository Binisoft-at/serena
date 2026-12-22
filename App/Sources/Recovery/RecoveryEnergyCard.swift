import SwiftUI
import Charts
import SerenaCore

/// Today's energy curve (SerenaCore `EnergyForecast`, the two-process model): a smooth line from the
/// wake-up to the usual bedtime with "Jetzt" marked, then the landmarks of the day as tiles.
struct RecoveryEnergyCard: View {
    let forecast: EnergyForecast
    let clock: DayClock

    var body: some View {
        let landmarks = RecoveryEnergyLandmark.of(forecast)
        VStack(alignment: .leading, spacing: 14) {
            CaptionLabel(title: "Energie", symbol: "bolt.fill", color: Palette.moon)
            TimelineView(.everyMinute) { context in
                RecoveryEnergyChart(forecast: forecast, landmarks: landmarks, clock: clock, now: context.date)
            }
            .frame(height: 180)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 12) {
                ForEach(landmarks) { landmark in
                    RecoveryEnergyTile(landmark: landmark, clock: clock)
                }
            }
        }
        .serenaCard()
    }
}

/// A point of the day worth knowing: grogginess over, the highs, the dip, the wind-down.
struct RecoveryEnergyLandmark: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let date: Date
    let level: Double
    let color: Color

    static func of(_ forecast: EnergyForecast) -> [RecoveryEnergyLandmark] {
        var list: [RecoveryEnergyLandmark] = []
        let groggy = forecast.grogginessEnds
        list.append(RecoveryEnergyLandmark(id: "groggy", title: "Morgenmüdigkeit bis", symbol: "sunrise.fill", date: groggy,
                                           level: forecast.level(at: groggy) ?? 0, color: Palette.core))
        if let dip = forecast.dip, forecast.peaks.count == 2 {
            let first = forecast.peaks[0]
            let second = forecast.peaks[1]
            list.append(RecoveryEnergyLandmark(id: "peak", title: "Hoch", symbol: "arrow.up.circle.fill", date: first.date,
                                               level: first.level, color: Palette.moon))
            list.append(RecoveryEnergyLandmark(id: "dip", title: "Tief", symbol: "arrow.down.circle.fill", date: dip.date,
                                               level: dip.level, color: Palette.awake))
            list.append(RecoveryEnergyLandmark(id: "second", title: "Zweites Hoch", symbol: "arrow.up.circle", date: second.date,
                                               level: second.level, color: Palette.moon))
        } else if let peak = forecast.peaks.first {
            list.append(RecoveryEnergyLandmark(id: "peak", title: "Hoch", symbol: "arrow.up.circle.fill", date: peak.date,
                                               level: peak.level, color: Palette.moon))
        }
        let windDown = forecast.windDown.start
        list.append(RecoveryEnergyLandmark(id: "wind-down", title: "Abendroutine ab", symbol: "moon.fill", date: windDown,
                                           level: forecast.level(at: windDown) ?? 0, color: Palette.rem))
        return list
    }
}

private struct RecoveryEnergyChart: View {
    let forecast: EnergyForecast
    let landmarks: [RecoveryEnergyLandmark]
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
                    .foregroundStyle(Palette.moon)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            ForEach(landmarks) { (landmark: RecoveryEnergyLandmark) in
                PointMark(x: .value("Uhrzeit", landmark.date), y: .value("Energie", landmark.level))
                    .foregroundStyle(landmark.color)
                    .symbolSize(40)
            }
            if let nowLevel {
                RuleMark(x: .value("Uhrzeit", now))
                    .foregroundStyle(Palette.inkSoft.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                PointMark(x: .value("Uhrzeit", now), y: .value("Energie", nowLevel))
                    .foregroundStyle(Palette.ink)
                    .symbolSize(90)
                    .annotation(position: .top) {
                        Text("Jetzt")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                    }
            }
        }
        .chartYScale(domain: 0.0...100.0)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 3)) { value in
                AxisGridLine()
                    .foregroundStyle(Palette.hairline)
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(SerenaFormat.clock(date, clock: clock))
                            .font(.caption2)
                            .foregroundStyle(Palette.inkSoft)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Energiekurve für heute")
        .accessibilityValue(forecast.summary(clock: clock))
    }

    /// The soft fill under the curve (kept out of the chart builder for the type checker).
    private var areaFill: LinearGradient {
        LinearGradient(colors: [Palette.moon.opacity(0.32), Palette.moon.opacity(0.02)], startPoint: .top, endPoint: .bottom)
    }
}

private struct RecoveryEnergyTile: View {
    let landmark: RecoveryEnergyLandmark
    let clock: DayClock

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: landmark.symbol)
                .foregroundStyle(landmark.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(landmark.title)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
                Text(SerenaFormat.clock(landmark.date, clock: clock))
                    .font(.system(.headline, design: .rounded))
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}
