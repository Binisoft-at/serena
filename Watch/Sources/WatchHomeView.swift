import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

/// The watch's home, score first. What it leads with follows the moment's `BriefFace`, Core's one table for the
/// watch and its complications:
/// - morning and day: last night's Schlafwert ("Wird ausgewertet …" until the night is there, "Keine Messung"
///   without one), then one prompt row at most (`WatchModel.homePrompt`): the morning check-in (never a sheet over
///   the score), else the Buddy's short question of its own once the check-in is saved or when it is off; on the
///   report day "Deine Woche"; then the night button;
/// - evening: tonight's lights-out and the alarm – no number, rating word or debt before sleep (DESIGN.md);
/// - night (in bed, after lights-out, before 05:00): the night button first, then a calm "Gute Nacht".
/// Then the coming alarm as a read-only row that opens `WatchAlarmView`, the one place on the watch where the
/// alarm changes, so nothing here turns by accident (R2); then the links. One list, so the Digital Crown scrolls
/// it; nothing on it animates.
struct WatchHomeView: View {
    @Environment(WatchModel.self) private var model
    // One condition keeps the predicate cheap for the type checker; the rest is filtered below.
    @Query(filter: #Predicate<Night> { $0.wokeAt == nil }, sort: \Night.modifiedAt, order: .reverse)
    private var unfinishedNights: [Night]

    init() {}

    private var openNights: [Night] {
        unfinishedNights.filter { $0.deletedAt == nil && $0.inBedAt != nil }
    }

    var body: some View {
        let openNight = openNightStart
        let face = layoutFace(openNight: openNight)
        List {
            switch face {
            case .evening(let lightsOutAt, _):
                Section {
                    WatchTonightHero(lightsOutAt: lightsOutAt)
                }
                Section {
                    WatchNightButton(openNightStart: openNight)
                }
            case .night(_, _):
                Section {
                    WatchNightButton(openNightStart: openNight)
                }
                Section {
                    WatchGoodNightRow()
                }
            case .score(_), .pending, .missing(_), .empty:
                morning(face, openNight: openNight)
            }
            Section {
                WatchAlarmRow()
            }
            Section {
                NavigationLink(value: WatchRoute.checkIn(model.checkInDay)) {
                    Label("Morgen-Check-in", systemImage: "sun.horizon.fill")
                }
                NavigationLink(value: WatchRoute.habits) {
                    Label("Gewohnheiten", systemImage: "checklist")
                }
            }
        }
        .navigationTitle("Serena")
        // No container background: the system black stays (calm at night, OLED).
        .navigationDestination(for: WatchRoute.self) { route in
            switch route {
            case .checkIn(let day):
                WatchCheckInView(wakeDay: day)
            case .habits:
                WatchHabitsView()
            case .alarm:
                WatchAlarmView()
            case .night(let day):
                WatchNightView(wakeDay: day)
            case .week:
                WatchReportView()
            case .otherAnswer:
                WatchQuestionAnswersView()
            }
        }
        // An answer's "Danke, ist notiert." stays until the home next appears.
        .onDisappear { model.clearQuestionThanks() }
        // The ring screen is presented by `WatchRootView`.
    }

    /// Morning and day: the Health card while the watch may not read sleep yet (it replaces the hero; the iPhone's
    /// number still shows below it), the hero, an older night with its day, the prompt slot (one row at most), the
    /// week on the report day, the night button. Demo launches and previews show no question and no week, so the
    /// hero stays first with nothing above it (the CI screenshot of the home).
    @ViewBuilder
    private func morning(_ face: BriefFace, openNight: Date?) -> some View {
        let asksForHealth = !model.isDemo && model.needsHealthAccess
        let showsHero = !asksForHealth || face.score != nil
        if asksForHealth {
            WatchHealthAccessCard()
        }
        if showsHero || face.previousNight != nil {
            Section {
                if showsHero {
                    WatchScoreHero(face: face, waitsForBasis: model.waitsForBasis)
                }
                if let previous = face.previousNight {
                    WatchPreviousNightRow(night: previous)
                }
            }
        }
        // The prompt slot: one row at most. The check-in first; a question of its own only once the check-in is
        // saved or when it is off (a question about a quick tag is asked inside the check-in).
        if let prompt = model.homePrompt {
            switch prompt {
            case .checkIn(let day):
                WatchCheckInPrompt(wakeDay: day)
            case .question(let question):
                WatchQuestionSection(question: question)
            case .answered(let thanks):
                WatchQuestionThanksSection(thanks: thanks)
            }
        }
        if let week = model.weekRow {
            Section {
                WatchReportRow(week: week)
            }
        }
        Section {
            WatchNightButton(openNightStart: openNight)
        }
    }

    /// The model's face (pinned to the sample's morning in demo launches and previews); a night started on the
    /// wrist a moment ago leads with the night button at once (the diary record is here before the brief knows it).
    /// An open night that this morning's measured night has ended (nobody tapped "Ich bin wach") doesn't: Core's
    /// rule (`SerenaBrief.endsOpenNight`), the same the complications follow.
    private func layoutFace(openNight: Date?) -> BriefFace {
        let face = model.scoreFace
        guard let openNight else { return face }
        if case .night(_, _) = face { return face }
        if model.brief?.endsOpenNight(since: openNight, at: Date(), clock: model.clock) == true { return face }
        return .night(alarmAt: nil, inBedSince: openNight)
    }

    /// Only a night that started in the last 18 hours counts as open.
    private var openNightStart: Date? {
        let now = Date()
        return openNights.compactMap(\.inBedAt).first { now.timeIntervalSince($0) < BriefFace.openNightReach }
    }
}

// MARK: - The face

extension BriefFace {
    /// Morning and day, the faces about last night; the evening and the night show none.
    var isMorningOrDay: Bool {
        switch self {
        case .score(_), .pending, .missing(_), .empty: true
        case .evening(_, _), .night(_, _): false
        }
    }

    /// The older night `.missing` shows, always with its day.
    var previousNight: SerenaBrief.LastNight? {
        if case .missing(let previous) = self { return previous }
        return nil
    }
}

// MARK: - Morning and day

/// The hero: last night's Schlafwert in a still ring, its word, the time asleep and one line on why (it opens
/// the night), or what stands in for it – "Wird ausgewertet …", "Keine Messung", "Nacht gemessen" (the watch has
/// the night but no basis from the iPhone to score it), the empty text. Pending and missing keep the ring's place,
/// so the number arrives without the layout jumping.
struct WatchScoreHero: View {
    let face: BriefFace
    /// `WatchModel.waitsForBasis`: the night is in, the iPhone is needed once for its number.
    var waitsForBasis = false

    @Environment(\.dynamicTypeSize) private var typeSize
    /// The ring at the default text size; grows with Dynamic Type.
    @ScaledMetric(relativeTo: .title) private var ringSize: CGFloat = 76

    var body: some View {
        switch face {
        case .score(let night):
            NavigationLink(value: WatchRoute.night(night.wakeDay)) {
                scoreContent(night)
            }
            .accessibilityHint("Zeigt, was den Wert ausmacht.")
        case .pending where waitsForBasis, .missing(_) where waitsForBasis:
            waiting(title: "Nacht gemessen",
                    text: "Für den Schlafwert braucht Serena einmal dein iPhone. Öffne Serena dort kurz.")
        case .pending:
            waiting(title: "Wird ausgewertet …",
                    text: "Sobald die Nacht ausgewertet ist, steht hier dein Schlafwert.")
        case .missing(_):
            waiting(title: "Keine Messung", text: "Für letzte Nacht hat Serena keinen Schlaf gefunden.")
        case .empty, .evening(_, _), .night(_, _):
            Text(BuddyCopy.empty)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Ring and text side by side; stacked at the accessibility sizes, so the text can grow.
    private var layout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))
    }

    private func scoreContent(_ night: SerenaBrief.LastNight) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            WatchHeroCaption()
            layout {
                WatchScoreRing(score: night.score, size: ringSize)
                VStack(alignment: .leading, spacing: 1) {
                    Text(WatchNightText.word(night))
                        .font(.headline)
                        .foregroundStyle(night.score.map { Palette.score($0) } ?? Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(SerenaFormat.duration(night.asleepMinutes))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("geschlafen")
                        .font(.caption2)
                        .foregroundStyle(Palette.textSecondary)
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
        .accessibilityLabel(Text(WatchNightText.spoken(night, intro: "Letzte Nacht")))
    }

    private func waiting(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            WatchHeroCaption()
            layout {
                WatchScoreRing(score: nil, size: ringSize)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(text)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Letzte Nacht: Noch kein Schlafwert. \(title). \(text)"))
    }
}

/// "Letzte Nacht · Schlafwert": which night, and that the number is Serena's (watchOS has a sleep score of its own).
struct WatchHeroCaption: View {
    var body: some View {
        Text("Letzte Nacht · Schlafwert")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.accent)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// An older night under "Keine Messung", always with its day ("Zuletzt: Mo., 21. Dez. · 78"); opens it.
struct WatchPreviousNightRow: View {
    @Environment(WatchModel.self) private var model
    let night: SerenaBrief.LastNight

    var body: some View {
        NavigationLink(value: WatchRoute.night(night.wakeDay)) {
            Text(text)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityLabel(Text(spoken))
        .accessibilityHint("Zeigt diese Nacht.")
    }

    private var text: String {
        let day = SerenaFormat.dayTitle(night.wakeDay, clock: model.clock)
        guard let score = night.score else { return "Zuletzt: \(day)" }
        return "Zuletzt: \(day) · \(score)"
    }

    private var spoken: String {
        let day = SerenaFormat.relativeDay(night.wakeDay, today: model.clock.day(model.now), clock: model.clock)
        guard let score = night.score else { return "Zuletzt: \(day)" }
        return "Zuletzt: \(day), Schlafwert \(score)"
    }
}

/// "Wie hast du geschlafen?" right under the score while the night isn't rated yet (`WatchModel.needsCheckIn`) –
/// a row, never a sheet that covers the score after Stopp. Opens the check-in (which asks the Buddy's question about
/// a quick tag itself).
struct WatchCheckInPrompt: View {
    let wakeDay: String

    var body: some View {
        Section {
            NavigationLink(value: WatchRoute.checkIn(wakeDay)) {
                Label("Wie hast du geschlafen?", systemImage: "sun.horizon.fill")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityHint("Öffnet den Morgen-Check-in.")
        }
    }
}

/// The watch may not read sleep from Apple Health yet: one calm card in the hero's place in the morning and the
/// day. "Erlauben" shows the system's form on the watch. Never in demo launches and previews.
struct WatchHealthAccessCard: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Schlafwert auf der Uhr")
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Erlaube Serena, deinen Schlaf auf der Uhr zu lesen. Dann siehst du deinen Wert gleich nach dem Aufwachen – auch ohne iPhone.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .listRowBackground(Color.clear)
            Button {
                model.requestHealthAccess()
            } label: {
                Label("Erlauben", systemImage: "heart.text.square")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: Spacing.touch)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.actionFill)
            .foregroundStyle(Palette.actionForeground)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .accessibilityHint("Zeigt die Freigabe für Apple Health.")
        }
    }
}

// MARK: - Evening and night

/// The evening: tonight's lights-out and the alarm. No number, no rating word, no debt.
struct WatchTonightHero: View {
    @Environment(WatchModel.self) private var model
    let lightsOutAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Heute Nacht")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.accent)
            Text(lightsOutText)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(WatchAlarmText.short(model.comingDay, clock: model.clock))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Palette.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// "Licht aus 22:30"; without a plan just a calm evening.
    private var lightsOutText: String {
        guard let lightsOutAt else { return "Ruhiger Abend" }
        return "Licht aus \(SerenaFormat.clock(lightsOutAt, clock: model.clock))"
    }
}

/// The night, under the night button: a calm "Gute Nacht" with the alarm.
struct WatchGoodNightRow: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "moon.zzz.fill")
                .font(.title3)
                .foregroundStyle(Palette.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Gute Nacht")
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                Text(WatchAlarmText.short(model.comingDay, clock: model.clock))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Alarm

/// The coming alarm, read-only: the day and time, and where the watch alarm stands. A tap opens `WatchAlarmView`,
/// where the alarm is switched and moved on purpose; no control here can change it (R2).
struct WatchAlarmRow: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let day = model.comingDay
        let status = model.alarm.status
        NavigationLink(value: WatchRoute.alarm) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Wecker", systemImage: "alarm.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                Text(value(day))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(day.occurrence == nil ? Palette.textSecondary : Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if day.occurrence == nil {
                    // "Morgen kein Wecker – übersprungen"
                    Text(AlarmPlanner.text(day, now: model.now, clock: model.clock))
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Label {
                    Text(status.text)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: status.symbol)
                }
                .font(.footnote)
                .foregroundStyle(status.isWarning ? Palette.warningText : Palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
        .accessibilityHint("Öffnet den Wecker.")
    }

    /// "Morgen 06:30", "Heute 06:30", "Samstag 07:15", or "Aus".
    private func value(_ day: AlarmDay) -> String {
        guard let occurrence = day.occurrence else { return "Aus" }
        let relative = AlarmPlanner.relativeDay(day.wakeDay, now: model.now, clock: model.clock)
        return "\(relative) \(SerenaFormat.clock(occurrence.wakeAt, clock: model.clock))"
    }
}

/// The alarm in one short line.
enum WatchAlarmText {
    /// "Wecker 06:30" or "Kein Wecker".
    static func short(_ day: AlarmDay, clock: DayClock) -> String {
        guard let occurrence = day.occurrence else { return "Kein Wecker" }
        return "Wecker \(SerenaFormat.clock(occurrence.wakeAt, clock: clock))"
    }
}

// MARK: - Night button

/// The big "Ins Bett" / "Ich bin wach" button: the primary action (actionFill with actionForeground).
struct WatchNightButton: View {
    @Environment(WatchModel.self) private var model
    let openNightStart: Date?
    @State private var taps = 0

    var body: some View {
        let isUp = openNightStart != nil || model.alarm.isAlarmActive
        Button {
            taps += 1
            if isUp { model.wakeUp() } else { model.goingToBed() }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: isUp ? "sun.max.fill" : "bed.double.fill")
                    .font(.title3)
                Text(isUp ? "Ich bin wach" : "Ins Bett")
                    .font(.headline)
                Text(subtitle(isUp: isUp))
                    .font(.caption2)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
        }
        .buttonStyle(.borderedProminent)
        .tint(Palette.actionFill)
        .foregroundStyle(Palette.actionForeground)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .sensoryFeedback(isUp ? .start : .stop, trigger: taps)
        .accessibilityHint(isUp ? "Beendet die Nacht" : "Startet die Nacht – Serena misst, wie lange du zum Einschlafen brauchst")
    }

    private func subtitle(isUp: Bool) -> String {
        let clock = model.clock
        if model.alarm.isAlarmActive { return "Stoppt den Wecker" }
        if let start = openNightStart { return "Im Bett seit \(SerenaFormat.clock(start, clock: clock))" }
        if let lightsOut = model.brief?.tonight?.lightsOutAt, lightsOut > model.now.addingTimeInterval(-3 * 3600) {
            return "Licht aus \(SerenaFormat.clock(lightsOut, clock: clock))"
        }
        return "Nacht starten"
    }
}

// MARK: - Shared pieces

/// A still score ring with the number inside (design system ring); "–" without a number.
struct WatchScoreRing: View {
    let score: Int?
    var size: CGFloat = 50

    var body: some View {
        ZStack {
            // Still: the watch is mostly looked at in the dark.
            ScoreRing(progress: Double(score ?? 0) / 100, color: Palette.score(score ?? 0), lineWidth: size * 0.12,
                      animated: false)
            Text(number)
                .font(.system(size: size * 0.36, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken))
    }

    private var number: String {
        guard let score else { return "–" }
        return "\(score)"
    }

    private var spoken: String {
        guard let score else { return "Noch kein Schlafwert" }
        return "Schlafwert \(score)"
    }
}

/// What the watch says about a night, for the hero and the night detail.
enum WatchNightText {
    /// The rating word ("Gut"); "Schlafwert" without a number.
    static func word(_ night: SerenaBrief.LastNight) -> String {
        night.label ?? night.score.map { ScoreLabel(score: $0).title } ?? "Schlafwert"
    }

    /// "Letzte Nacht: Schlafwert 82, Gut, 7 Stunden 12 Minuten geschlafen. Am meisten gekostet: Schlafzeitpunkt".
    static func spoken(_ night: SerenaBrief.LastNight, intro: String) -> String {
        var parts: [String] = []
        if let score = night.score { parts.append("Schlafwert \(score)") }
        parts.append(word(night))
        parts.append(duration(night.asleepMinutes) + " geschlafen")
        var text = "\(intro): " + parts.joined(separator: ", ") + "."
        if let why = night.whyLine { text += " \(why)" }
        return text
    }

    /// For VoiceOver: 432 → "7 Stunden 12 Minuten", 60 → "1 Stunde", 45 → "45 Minuten".
    static func duration(_ minutes: Double) -> String {
        let total = Int(abs(minutes).rounded())
        let hours = total / 60
        let rest = total % 60
        let hourText = hours == 1 ? "1 Stunde" : "\(hours) Stunden"
        let minuteText = rest == 1 ? "1 Minute" : "\(rest) Minuten"
        if hours == 0 { return minuteText }
        return rest == 0 ? hourText : "\(hourText) \(minuteText)"
    }
}

#Preview {
    let model = WatchModel.preview()
    NavigationStack {
        WatchHomeView()
    }
    .environment(model)
    .modelContainer(model.container)
}
