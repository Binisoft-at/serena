import SwiftUI
import WatchKit
import SerenaCore

// The Buddy on the watch (`WatchModel+Questions`): this morning's short question as the home's one prompt row,
// its other answers, the highlighted tag inside the check-in, and "Deine Woche". Plain rows below the score: no
// Buddy figure, no animation, no points of its own, nothing in the evening or at night. Every text comes from the
// iPhone's brief or from Core's copy (`QuestionCopy`, `ReportCopy`).

// MARK: - The question on the home

/// "Kurze Frage": the question, "Ja" and "Nein" side by side, and "Andere Antwort" ("Weiß nicht", "Nicht mehr
/// fragen", the why-line). An answer is saved with its tap; then "Danke, ist notiert." stands in its place until the
/// home next appears (`WatchQuestionThanksSection`).
struct WatchQuestionSection: View {
    @Environment(WatchModel.self) private var model
    let question: BuddyBrief.Question
    /// "Ja" couldn't be saved: the question stays, with a note.
    @State private var saveFailed = false

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                WatchQuestionCaption(text: QuestionCopy.caption)
                Text(question.text)
                    .font(.body)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if saveFailed {
                Text(BuddyCopy.saveFailed)
                    .font(.footnote)
                    .foregroundStyle(Palette.warningText)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(Color.clear)
            }
            HStack(spacing: 6) {
                answerButton(.yes)
                answerButton(.no)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            NavigationLink(value: WatchRoute.otherAnswer) {
                Text(QuestionCopy.otherAnswer)
                    .font(.footnote)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityHint("Weiß nicht, Nicht mehr fragen und warum Serena fragt.")
        }
    }

    private func answerButton(_ answer: QuestionAnswer) -> some View {
        Button {
            if model.answerQuestion(answer, to: question) {
                saveFailed = false
                WKInterfaceDevice.current().play(.click)
            } else {
                saveFailed = !model.isDemo
            }
        } label: {
            Text(answer.title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: Spacing.touch)
        }
        .buttonStyle(.bordered)
        .tint(Palette.accent)
        .accessibilityLabel(Text("\(answer.title): \(question.text)"))
    }
}

/// The answer just given on the home: "Danke, ist notiert." (after a mute, where it can be allowed again).
struct WatchQuestionThanksSection: View {
    let thanks: WatchQuestionThanks

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                WatchQuestionCaption(text: QuestionCopy.caption)
                Label(thanks.text, systemImage: "checkmark.circle")
                    .font(.body)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let hint = thanks.hint {
                    Text(hint)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// "Andere Antwort": "Weiß nicht" and "Nicht mehr fragen" for the home's question, with "Warum diese Frage?" and the
/// why-line below. A tap saves the answer and goes back to the home, where its "Danke" shows. The question is fixed
/// when the page opens, so it doesn't change under the finger when a new brief arrives.
struct WatchQuestionAnswersView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var question: BuddyBrief.Question?
    @State private var loaded = false

    /// The answers this page offers; "Ja" and "Nein" are on the home.
    static let answers: [QuestionAnswer] = [.unsure, .mute]

    var body: some View {
        List {
            if let question {
                Section {
                    Text(question.text)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(Self.answers, id: \.self) { answer in
                        Button {
                            choose(answer, for: question)
                        } label: {
                            Text(answer.title)
                                .font(.body)
                                .foregroundStyle(Palette.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: Spacing.touch, alignment: .leading)
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(QuestionCopy.whyTitle)
                            .font(.footnote.weight(.semibold))
                        Text(question.why)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityElement(children: .combine)
                }
            } else {
                Section {
                    Text("Für heute ist keine Frage mehr offen.")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .navigationTitle(QuestionCopy.otherAnswer)
        // No container background: the system black stays (calm at night, OLED).
        .onAppear {
            guard !loaded else { return }
            loaded = true
            question = model.standaloneQuestion
        }
    }

    private func choose(_ answer: QuestionAnswer, for question: BuddyBrief.Question) {
        guard model.answerQuestion(answer, to: question) else { return }
        WKInterfaceDevice.current().play(.click)
        dismiss()
    }
}

// MARK: - The question inside the check-in

/// The question about one of the check-in's quick tags, as the first row of "Am Abend davor": "Heute fragt
/// Serena", the tag, and the question. Turned on, the tag is the answer "Ja" when the check-in is saved
/// (`WatchModel.checkInSaved`). One row, not a card of its own.
struct WatchQuestionTagRow: View {
    let question: BuddyBrief.Question
    let tag: NightTag
    @Binding var isOn: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                WatchQuestionCaption(text: QuestionCopy.checkInCaption)
                Label(tag.title, systemImage: tag.symbol)
                    .fixedSize(horizontal: false, vertical: true)
                Text(question.text)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Palette.accent)
        // Highlighted: a quiet tinted row with an accent outline, first in its section.
        .listRowBackground(shape.fill(Palette.subtleSurface).overlay { shape.strokeBorder(Palette.accent, lineWidth: 1) })
        .accessibilityLabel(Text("\(QuestionCopy.checkInCaption): \(question.text)"))
        .accessibilityHint("Eingeschaltet heißt die Antwort „Ja“.")
    }
}

/// A small accent caption above a Buddy row ("Kurze Frage", "Heute fragt Serena").
struct WatchQuestionCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.accent)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - The week

/// "Deine Woche" on the home, on the report day: "Ø 78 · +4" and the report's headline in two lines. Opens
/// `WatchReportView`.
struct WatchReportRow: View {
    let week: BuddyBrief.Week

    var body: some View {
        NavigationLink(value: WatchRoute.week) {
            VStack(alignment: .leading, spacing: 2) {
                Label(ReportCopy.weekTitle, systemImage: "chart.bar.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                if let summary = week.summaryText {
                    Text(summary)
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                if !week.headline.isEmpty {
                    Text(week.headline)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(2)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(WatchWeekText.spoken(week)))
        }
        .accessibilityHint("Zeigt deine Woche.")
    }
}

/// "Deine Woche": the window, the mean Schlafwert and its change against the 7 days before, the headline, the
/// biggest lever and the first next step – the iPhone's 7-day report in short, with the way to the whole report.
/// It shows only what the home shows: from the evening start no number shows (DESIGN.md).
struct WatchReportView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        List {
            if !model.scoreFace.isMorningOrDay {
                Section {
                    note("Deine Woche siehst du wieder am Morgen.")
                }
            } else if let week = model.week {
                Section {
                    header(week)
                }
                if !week.headline.isEmpty {
                    Section {
                        text(week.headline)
                    }
                }
                if let lever = week.lever, !lever.isEmpty {
                    Section(ReportCopy.weekLeverTitle) {
                        text(lever)
                    }
                }
                if let step = week.step, !step.isEmpty {
                    Section(ReportCopy.weekStepTitle) {
                        text(step)
                    }
                }
                Section {
                    note(ReportCopy.watchFooter)
                }
            } else {
                Section {
                    note("Für diese Woche gibt es noch keinen Bericht.")
                }
            }
        }
        .navigationTitle(ReportCopy.weekTitle)
        // No container background: the system black stays (calm at night, OLED).
    }

    private func header(_ week: BuddyBrief.Week) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if !week.windowText.isEmpty {
                Text(week.windowText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.accent)
            }
            if let mean = week.mean {
                Text("\(mean)")
                    .font(.largeTitle.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.score(mean))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(ReportCopy.meanTitle)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
            Text(WatchWeekText.changeLine(week))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(WatchWeekText.spoken(week, withHeadline: false)))
    }

    private func text(_ value: String) -> some View {
        Text(value)
            .font(.body)
            .foregroundStyle(Palette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ value: String) -> some View {
        Text(value)
            .font(.footnote)
            .foregroundStyle(Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear)
    }
}

/// What the watch says about the week glance, beside the iPhone's texts.
enum WatchWeekText {
    /// The glance always covers 7 days (the iPhone's 7-day report).
    static let days = 7

    /// "+4 gegenüber den 7 Tagen davor", "Wie in den 7 Tagen davor" (no whole point apart), "Noch kein Vergleich
    /// mit davor" – the report's change line (`TrendReport.changeLine`) from the glance's rounded change.
    static func changeLine(_ week: BuddyBrief.Week) -> String {
        guard let change = week.changeText?.trimmingCharacters(in: .whitespaces), !change.isEmpty else {
            return "Noch kein Vergleich mit davor"
        }
        // "±0": no digit but zero.
        if !change.contains(where: { $0.isNumber && $0 != "0" }) { return "Wie in den \(days) Tagen davor" }
        return "\(change) gegenüber den \(days) Tagen davor"
    }

    /// For VoiceOver: "Deine Woche, 15.–21. Dez.: Schlafwert im Schnitt 78, +4 gegenüber den 7 Tagen davor. …".
    static func spoken(_ week: BuddyBrief.Week, withHeadline: Bool = true) -> String {
        var text = ReportCopy.weekTitle
        if !week.windowText.isEmpty { text += ", \(week.windowText)" }
        var parts: [String] = []
        if let mean = week.mean { parts.append("\(ReportCopy.meanTitle) \(mean)") }
        parts.append(changeLine(week))
        text += ": " + parts.joined(separator: ", ") + "."
        if withHeadline, !week.headline.isEmpty { text += " " + week.headline }
        return text
    }
}

#Preview("Frage") {
    let model = WatchModel.preview()
    NavigationStack {
        List {
            WatchQuestionSection(question: BuddyBrief.Question(
                id: "warm_room", wakeDay: model.checkInDay, text: "War es heute Nacht im Schlafzimmer zu warm?",
                why: QuestionCopy.whyGeneral))
            WatchQuestionThanksSection(thanks: WatchQuestionThanks(questionID: "warm_room", wakeDay: model.checkInDay,
                                                                   answer: .yes))
        }
    }
    .environment(model)
    .modelContainer(model.container)
}

#Preview("Woche") {
    let model = WatchModel.preview()
    NavigationStack {
        List {
            WatchReportRow(week: BuddyBrief.Week(endDay: model.checkInDay, windowText: "Beispielwoche", mean: 78,
                                                 changeText: "+4",
                                                 headline: "Beispiel: Dein Schlafwert liegt im Schnitt 4 Punkte über den 7 Tagen davor."))
        }
    }
    .environment(model)
    .modelContainer(model.container)
}
