import SwiftUI
import BinisoftKit
import SerenaCore

/// The Buddy's short question on the iPhone (`BuddyQuestionService`): "Kurze Frage" in the morning and the
/// daytime (Heute's „Dein Gefühl“ once the check-in is saved; the Bericht with `standaloneOnly`), "Noch eine kurze
/// Frage" in the Abendroutine. The question, „Ja“ and „Nein“, a menu with „Weiß nicht“ and „Nicht mehr fragen“,
/// and „Warum diese Frage?“. After an answer "Danke, ist notiert." with „Rückgängig“ until the part of the day
/// changes – except for a „Ja“ given inside the morning check-in (`AnsweredQuestion.isCheckInAnswer`), which the
/// check-in confirms.
///
/// A plain card: no Buddy figure, no animation, no points, nothing at night (Core offers no question then). Draws
/// nothing when there is no question. `.plain` has no background of its own (inside a card or a list row),
/// `.card` brings one.
struct BuddyQuestionCard: View {
    enum Style {
        /// No background (inside another card or a list row).
        case plain
        /// A card of its own.
        case card
    }

    let moment: QuestionMoment
    /// The time the screen shows (a minute timeline's date); nil: `app.now`.
    var now: Date?
    var style: Style = .plain
    /// Only a question of its own: never one of the check-in's quick tags (`QuestionOffer.inCheckIn`), which the
    /// morning check-in asks (the Bericht).
    var standaloneOnly = false

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Counts answers and undos, for the one quiet haptic.
    @State private var taps = 0
    @State private var saveFailed = false

    var body: some View {
        let now = self.now ?? app.now
        let phase = app.sleepPhase(at: now)
        let service = app.buddyQuestions
        Group {
            if let done = service.answered(moment, phase: phase, now: now) {
                // An answer given inside the check-in is confirmed there ("Check-in gespeichert"), and its tag is
                // the check-in's: no card shows a "Danke" with „Rückgängig“ for it.
                if !done.isCheckInAnswer {
                    framed(thanks(done))
                }
            } else if let offer = service.offer(moment, phase: phase, now: now), !(standaloneOnly && offer.inCheckIn) {
                framed(question(offer, phase: phase, now: now))
            }
        }
        .sensoryFeedback(.selection, trigger: taps)
    }

    @ViewBuilder
    private func framed(_ content: some View) -> some View {
        switch style {
        case .plain: content
        case .card: content.serenaCard()
        }
    }

    // MARK: The question

    private func question(_ offer: QuestionOffer, phase: BuddyPhase, now: Date) -> some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            CaptionLabel(title: moment == .evening ? QuestionCopy.eveningCaption : QuestionCopy.caption,
                         symbol: "questionmark.bubble", color: Palette.accent)
            Text(offer.text)
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            answers(offer, phase: phase, now: now)
            DisclosureGroup {
                Text(offer.why)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            } label: {
                Text(QuestionCopy.whyTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.accent)
            }
            .tint(Palette.accent)
            if saveFailed {
                failedText
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// „Ja“ and „Nein“ side by side (under each other at the accessibility sizes), then the menu with the others.
    private func answers(_ offer: QuestionOffer, phase: BuddyPhase, now: Date) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.tight))
            : AnyLayout(HStackLayout(spacing: Spacing.tight))
        return layout {
            answerButton(.yes, offer, phase: phase, now: now)
            answerButton(.no, offer, phase: phase, now: now)
            Menu {
                Button(QuestionAnswer.unsure.title) {
                    answer(.unsure, offer, phase: phase, now: now)
                }
                Button(QuestionAnswer.mute.title) {
                    answer(.mute, offer, phase: phase, now: now)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(Palette.accent)
                    .frame(minWidth: Spacing.touch, minHeight: Spacing.touch)
                    .contentShape(.rect)
            }
            .accessibilityLabel(QuestionCopy.moreAnswers)
        }
    }

    private func answerButton(_ answer: QuestionAnswer, _ offer: QuestionOffer, phase: BuddyPhase,
                              now: Date) -> some View {
        Button {
            self.answer(answer, offer, phase: phase, now: now)
        } label: {
            Text(answer.title)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .serenaSecondaryAction()
        .accessibilityHint("Antwort auf: \(offer.text)")
    }

    private func answer(_ answer: QuestionAnswer, _ offer: QuestionOffer, phase: BuddyPhase, now: Date) {
        // The answer's time is the tap; `now` may be a demo's pretend time, which only decides what is shown.
        guard app.buddyQuestions.answer(answer, to: offer, phase: phase, now: Date()) else {
            saveFailed = true
            return
        }
        saveFailed = false
        taps += 1
        AccessibilityNotification.Announcement(answer == .mute ? QuestionCopy.muted : QuestionCopy.thanks).post()
    }

    // MARK: After the answer

    private func thanks(_ done: AnsweredQuestion) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Label {
                Text(done.answer == .mute ? QuestionCopy.muted : QuestionCopy.thanks)
                    .foregroundStyle(Palette.textPrimary)
            } icon: {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(Palette.successText)
            }
            .font(.body.weight(.semibold))
            if done.answer == .mute {
                Text(QuestionCopy.mutedHint)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                if app.buddyQuestions.undo(done.offer.moment) {
                    saveFailed = false
                    taps += 1
                } else {
                    saveFailed = true
                }
            } label: {
                Text(QuestionCopy.undo)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: Spacing.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityHint("Nimmt die Antwort zurück.")
            if saveFailed {
                failedText
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var failedText: some View {
        Text("Das hat gerade nicht geklappt. Versuch es bitte noch einmal.")
            .font(.subheadline)
            .foregroundStyle(Palette.warningText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension AnsweredQuestion {
    /// „Ja“ given inside the morning check-in (its highlighted quick tag, `CheckInView`): the check-in saved the tag
    /// itself, so the answer added none. A card's „Ja“ to an open question always adds the tag – an open question's
    /// tag is never on the night yet.
    var isCheckInAnswer: Bool { offer.inCheckIn && answer == .yes && !addedTag }
}

/// The question as a section of a list (the Abendroutine): a section only while there is a question or its
/// "Danke".
struct BuddyQuestionSection: View {
    let moment: QuestionMoment
    /// The time the screen shows; nil: `app.now`.
    var now: Date?
    @Environment(AppModel.self) private var app

    var body: some View {
        let now = self.now ?? app.now
        let phase = app.sleepPhase(at: now)
        let service = app.buddyQuestions
        if service.answered(moment, phase: phase, now: now) != nil || service.offer(moment, phase: phase, now: now) != nil {
            Section {
                BuddyQuestionCard(moment: moment, now: now)
                    .padding(.vertical, 4)
            }
            .listRowBackground(Palette.surface)
        }
    }
}
