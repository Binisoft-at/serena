import Foundation
import BinisoftKit
import SerenaCore

// The Buddy on the watch: this morning's short question and the week at a glance, both from the iPhone's brief
// (`SerenaBrief.buddy`, over WatchConnectivity only; `SerenaBrief.merged` keeps it from the iPhone's side whichever
// night wins, and the App Group file never carries it). The watch shows the iPhone's German texts and passes the
// answers on:
// - "Ja" writes the question's tag into the watch's own store (`SerenaStore.addTag`, or the check-in's own save):
//   the single writer of that answer. The iPhone notes it in its `QuestionLog` and never writes the tag again;
// - every answer goes to the iPhone as `WatchEvent.answered` (yes, no, unsure, mute); a mute is applied there;
// - the answered question is remembered in the watch's device-only UserDefaults (`answeredKey`, "id|wakeDay"), so
//   it stays hidden offline;
// - the AppLog notes only that something happened – never which question or which answer (a self-report).
// A question shows for today's night only, in the morning and the day (`BriefFace`), never in the evening or at
// night; never a notification and never a wake-up sign. Nothing here runs in demo launches or previews: no question
// or week shows, nothing is written or sent.

/// The one row of the home's prompt slot under the hero (`WatchModel.homePrompt`): one prompt at a time.
enum WatchHomePrompt: Equatable {
    /// "Wie hast du geschlafen?" – the check-in comes first.
    case checkIn(String)
    /// A short question of its own (not one of the check-in's quick tags: those are asked inside the check-in).
    case question(BuddyBrief.Question)
    /// The "Danke, ist notiert." of an answer just given on the home.
    case answered(WatchQuestionThanks)
}

/// An answer given on the watch a moment ago, for its confirmation in the question's place.
struct WatchQuestionThanks: Equatable {
    let questionID: String
    let wakeDay: String
    let answer: QuestionAnswer

    /// "Danke, ist notiert.", or "Diese Frage kommt nicht mehr." after "Nicht mehr fragen".
    var text: String { answer == .mute ? QuestionCopy.muted : QuestionCopy.thanks }
    /// Where a muted question can be allowed again.
    var hint: String? { answer == .mute ? QuestionCopy.mutedHint : nil }
}

@MainActor
extension WatchModel {
    /// The watch-only UserDefaults key of the question answered here ("id|wakeDay").
    static let answeredKey = "serena.watch.answered"

    /// The value stored under `answeredKey` for a question.
    static func answerKey(_ question: BuddyBrief.Question) -> String {
        question.id + "|" + question.wakeDay
    }

    /// The Buddy's part of the brief the watch shows (the iPhone's, `SerenaBrief.merged`); nil in demo launches and
    /// previews, so their home never shows a question or a week.
    var buddy: BuddyBrief? { isDemo ? nil : displayBrief?.buddy }

    // MARK: The question

    /// The home's one prompt row, in this order: the check-in while the night isn't rated (`needsCheckIn`); the
    /// "Danke" of an answer just given; a question of its own once the check-in is saved or when it is off. While
    /// the check-in is on, a question about one of its quick tags never stands here: the check-in asks it
    /// (`checkInQuestion`).
    /// nil when there is nothing to ask. Reads this morning's diary night once.
    var homePrompt: WatchHomePrompt? {
        let day = checkInDay
        let night = store.diaryNight(wakeDay: day)
        if needsCheckIn(for: night) { return .checkIn(day) }
        if let thanks = questionThanks, thanks.wakeDay == day { return .answered(thanks) }
        if let question = openQuestion(night: night), !asksInCheckIn(question) { return .question(question) }
        return nil
    }

    /// The question of its own for the "Andere Antwort" page: the one the home shows.
    var standaloneQuestion: BuddyBrief.Question? {
        guard let question = openQuestion(night: store.diaryNight(wakeDay: checkInDay)), !asksInCheckIn(question) else {
            return nil
        }
        return question
    }

    /// The question asked inside the check-in of `wakeDay` as its highlighted tag ("Heute fragt Serena"): one of the
    /// check-in's quick tags (`NightTag.quickCheckInIDs`), this morning's night, and the night not checked in yet –
    /// a check-in with a rating or the energy settles such a question (Core's `QuestionDrop.checkIn`, the same rule
    /// as the iPhone's check-in). nil otherwise.
    func checkInQuestion(wakeDay: String) -> BuddyBrief.Question? {
        guard wakeDay == checkInDay else { return nil }
        let night = store.diaryNight(wakeDay: wakeDay)
        guard let question = openQuestion(night: night), asksInCheckIn(question), !Self.isCheckedIn(night) else {
            return nil
        }
        return question
    }

    /// Asked inside the check-in: one of its quick tags while "Morgen-Check-in" is on. With the check-in off it is a
    /// question of its own on the home (Core's `QuestionOffer.inCheckIn`, the iPhone's rule).
    private func asksInCheckIn(_ question: BuddyBrief.Question) -> Bool {
        question.inCheckIn && settings.value.morningCheckIn
    }

    /// This morning's open question from the iPhone's brief: for today's night (`checkInDay`), in the morning or
    /// the day, "Kurze Fragen" on and the question not muted (the watch's synced settings, so a change shows
    /// before the next brief), not answered on this watch, and its tag not on the diary night yet (from the
    /// check-in, the iPhone or another device). Works offline from the cached brief.
    private func openQuestion(night: NightLog?) -> BuddyBrief.Question? {
        guard let question = buddy?.question, question.wakeDay == checkInDay, scoreFace.isMorningOrDay else {
            return nil
        }
        let value = settings.value
        guard value.buddyQuestions, !value.isQuestionMuted(question.id),
              answeredQuestionKey != Self.answerKey(question),
              night?.tags.contains(question.id) != true else { return nil }
        return question
    }

    /// The night has a check-in: a rating or the morning energy (`QuestionContext.checkedIn`).
    static func isCheckedIn(_ night: NightLog?) -> Bool {
        guard let night else { return false }
        return night.qualityValue != nil || (night.energy ?? 0) > 0
    }

    /// An answer on the watch's home or its "Andere Antwort" page. "Ja" first writes the tag into this watch's
    /// store (the single writer; the iPhone doesn't write it again); then the question is hidden here, its "Danke"
    /// shows, and the answer goes to the iPhone's log as `WatchEvent.answered`. False when the tag couldn't be
    /// saved – then nothing else happens – and always in demo launches and previews (nothing is written or sent).
    @discardableResult
    func answerQuestion(_ answer: QuestionAnswer, to question: BuddyBrief.Question) -> Bool {
        guard !isDemo else { return false }
        if answer == .yes, store.addTag(question.id, wakeDay: question.wakeDay) == .failed {
            AppLog.error("Buddy answer could not be saved on the watch", category: "buddy")
            return false
        }
        noteAnswered(question)
        questionThanks = WatchQuestionThanks(questionID: question.id, wakeDay: question.wakeDay, answer: answer)
        link.send(WatchEvent.answered(answer, questionID: question.id, wakeDay: question.wakeDay, at: Date()))
        AppLog.info("Buddy question answered on the watch", category: "buddy")
        return true
    }

    /// "Fertig" in the check-in that asked `question` (after the confirmed save): its tag chosen is the answer
    /// "Ja" – the check-in has saved the tag already, so only the iPhone's log learns of it. Left off, a check-in
    /// with a rating or the energy (`rated`) settles the question without an answer, never as "Nein": it is hidden
    /// here and the iPhone drops it by the same rule once the check-in reaches it. Without either it stays open.
    func checkInSaved(asking question: BuddyBrief.Question, tagged: Bool, rated: Bool) {
        guard !isDemo, tagged || rated else { return }
        noteAnswered(question)
        guard tagged else { return }
        link.send(WatchEvent.answered(.yes, questionID: question.id, wakeDay: question.wakeDay, at: Date()))
        AppLog.info("Buddy question answered in the check-in on the watch", category: "buddy")
    }

    /// The home appeared afresh (or went away): an answer's "Danke" has had its moment.
    func clearQuestionThanks() {
        if questionThanks != nil { questionThanks = nil }
    }

    /// Hides the question on this watch from now on, offline too.
    private func noteAnswered(_ question: BuddyBrief.Question) {
        let key = Self.answerKey(question)
        answeredQuestionKey = key
        UserDefaults.standard.set(key, forKey: Self.answeredKey)
    }

    // MARK: The week

    /// The week at a glance from the iPhone (the 7-day report in the day's words), whatever the day; nil without
    /// anything to show, in demo launches and previews.
    var week: BuddyBrief.Week? {
        guard let week = buddy?.week, week.summaryText != nil || !week.headline.isEmpty else { return nil }
        return week
    }

    /// "Deine Woche" on the home: on the report day only (`BuddyBrief.Week.reportDay`; a week without one shows
    /// whenever there is one), in the morning and the day – it shows a score, so never from the evening start.
    var weekRow: BuddyBrief.Week? {
        guard let week, scoreFace.isMorningOrDay else { return nil }
        if let day = week.reportDay, day != clock.day(now) { return nil }
        return week
    }
}
