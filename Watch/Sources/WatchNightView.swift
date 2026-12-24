import SwiftUI
import SerenaCore

/// A night in detail, opened from the home's hero ("Letzte Nacht") or from an older night ("Zuletzt: …"):
/// - the Schlafwert in a still ring with its word, the time asleep and the night's times;
/// - "Was den Wert ausmacht": the score's weighted parts, most points lost first, each with its gauge, its value,
///   the points it cost and one sentence;
/// - the sleep debt (this morning's night only);
/// - where the night and the number come from (Quelle), and – without a Serena complication on the face – a tip.
/// It shows only what the home shows (the same `BriefFace`): from the evening start no number shows (DESIGN.md),
/// so the screen then says when the next one comes. A brief from an older build without the parts shows the
/// header and the source only.
struct WatchNightView: View {
    let wakeDay: String

    @Environment(WatchModel.self) private var model
    /// The ring at the default text size; grows with Dynamic Type.
    @ScaledMetric(relativeTo: .title) private var ringSize: CGFloat = 56

    /// From this much sleep debt the row shows.
    static let debtRowFrom: Double = 15

    var body: some View {
        let face = model.scoreFace
        List {
            if !face.isMorningOrDay {
                Section {
                    note("Deinen nächsten Schlafwert siehst du am Morgen.")
                }
            } else if let night = night(in: face) {
                Section {
                    header(night)
                }
                let parts = night.contributorsByLoss
                if !parts.isEmpty {
                    Section("Was den Wert ausmacht") {
                        ForEach(parts) { part in
                            WatchContributorRow(part: part)
                        }
                    }
                }
                if let debt = debtMinutes(night, face: face) {
                    Section {
                        Text("Schlafschuld · \(SerenaFormat.duration(debt))")
                            .font(.body)
                            .monospacedDigit()
                            .foregroundStyle(Palette.textPrimary)
                    }
                }
                Section {
                    note(Self.sourceText(night))
                    // Only when WidgetKit is sure (nil until known, never in demo launches).
                    if model.complicationInstalled == false {
                        note("Tipp: Leg die Komplikation „Schlafwert“ auf dein Zifferblatt. Dann steht dein Wert dort, sobald die Nacht ausgewertet ist.")
                    }
                }
            } else {
                Section {
                    note("Für diese Nacht liegt kein Schlafwert vor.")
                }
            }
        }
        .navigationTitle(title)
        // No container background: the system black stays (calm at night, OLED).
    }

    /// The night the home shows for this day: this morning's on `.score`, an older one on `.missing`.
    private func night(in face: BriefFace) -> SerenaBrief.LastNight? {
        if let night = face.lastNight, night.wakeDay == wakeDay { return night }
        if let night = face.previousNight, night.wakeDay == wakeDay { return night }
        return nil
    }

    /// The debt from the brief, with this morning's night only (an older night's debt is long out of date).
    private func debtMinutes(_ night: SerenaBrief.LastNight, face: BriefFace) -> Double? {
        guard face.lastNight?.wakeDay == night.wakeDay, let debt = model.brief?.debtMinutes,
              debt >= Self.debtRowFrom else { return nil }
        return debt
    }

    private var isToday: Bool { wakeDay == model.clock.day(model.now) }

    /// "Letzte Nacht", or the night's day ("Mo., 21. Dez.") – an older night is never called last night.
    private var title: String {
        isToday ? "Letzte Nacht" : SerenaFormat.dayTitle(wakeDay, clock: model.clock)
    }

    private func header(_ night: SerenaBrief.LastNight) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Schlafwert")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.accent)
            HStack(spacing: 10) {
                WatchScoreRing(score: night.score, size: ringSize)
                VStack(alignment: .leading, spacing: 1) {
                    Text(WatchNightText.word(night))
                        .font(.headline)
                        .foregroundStyle(night.score.map { Palette.score($0) } ?? Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(SerenaFormat.duration(night.asleepMinutes) + " geschlafen")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let times = Self.times(night, clock: model.clock) {
                        Text(times)
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            if let why = night.whyLine {
                Text(why)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken(night)))
    }

    private func spoken(_ night: SerenaBrief.LastNight) -> String {
        let intro = isToday
            ? "Letzte Nacht"
            : "Nacht auf " + SerenaFormat.relativeDay(wakeDay, today: model.clock.day(model.now), clock: model.clock)
        var text = WatchNightText.spoken(night, intro: intro)
        if let bedtime = night.bedtime, let wakeTime = night.wakeTime {
            text += " Von \(SerenaFormat.clock(bedtime, clock: model.clock)) bis \(SerenaFormat.clock(wakeTime, clock: model.clock))."
        }
        return text
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear)
    }

    /// "23:12–06:49" (in bed to the final wake-up).
    static func times(_ night: SerenaBrief.LastNight, clock: DayClock) -> String? {
        guard let bedtime = night.bedtime, let wakeTime = night.wakeTime else { return nil }
        return "\(SerenaFormat.clock(bedtime, clock: clock))–\(SerenaFormat.clock(wakeTime, clock: clock))"
    }

    /// Where the night and the number come from: "Gemessen mit Apple Watch · auf der Uhr berechnet. Sobald …" or
    /// "Gemessen mit Apple Watch · vom iPhone berechnet."; a diary night says so, and a number the watch scored
    /// with an older basis from the iPhone says it is an estimate (`LastNight.isApproximate`).
    static func sourceText(_ night: SerenaBrief.LastNight) -> String {
        let source = night.sourceName.flatMap { $0.isEmpty ? nil : $0 }
        let measured: String?
        if night.basis == .diary || source == Self.diarySourceName {
            measured = "Aus deinem Schlaftagebuch"
        } else {
            measured = source.map { "Gemessen mit \($0)" }
        }
        let computed: String
        switch night.device {
        case .watch where night.isApproximate == true:
            computed = "auf der Uhr geschätzt. Dein iPhone rechnet genauer: Sobald es die Nacht ausgewertet hat, zeigt Serena seinen Wert."
        case .watch:
            computed = "auf der Uhr berechnet. Sobald dein iPhone die Nacht ausgewertet hat, zeigt Serena seinen Wert."
        case .phone, nil:
            computed = "vom iPhone berechnet."
        }
        guard let measured else { return computed.prefix(1).uppercased() + computed.dropFirst() }
        return "\(measured) · \(computed)"
    }

    /// `NightAnalysis.sourceName` of a night from the diary alone.
    static let diarySourceName = "Schlaftagebuch"
}

/// One part of the score: its title, a gauge 0–100 in the score colours, the measured value, the points it cost
/// and one plain sentence.
struct WatchContributorRow: View {
    let part: ScoreContributor

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(part.title)
                .font(.headline)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Gauge(value: Double(min(100, max(0, part.score))), in: 0...100) {
                Text(part.title)
            }
            .gaugeStyle(.linearCapacity)
            .tint(Palette.score(part.score))
            .labelsHidden()
            Text(part.valueText)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(lostText)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
            Text(part.explanation)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(part.title): \(part.score) von 100. \(part.valueText). \(lostText). \(part.explanation)"))
    }

    /// "Hat 9 Punkte gekostet", "Hat 1 Punkt gekostet", "Volle Punkte".
    private var lostText: String {
        switch part.lostPoints {
        case ...0: "Volle Punkte"
        case 1: "Hat 1 Punkt gekostet"
        case let points: "Hat \(points) Punkte gekostet"
        }
    }
}

#Preview {
    let model = WatchModel.preview()
    NavigationStack {
        WatchNightView(wakeDay: model.clock.day(Date()))
    }
    .environment(model)
    .modelContainer(model.container)
}
