import Foundation
import Testing
@testable import SerenaCore

private let qlAt = ExchangeDate.parse("2026-12-23T07:10:00+01:00")!

@Suite("Question log")
struct QuestionLogTests {
    @Test func answersHaveTheirTitles() {
        #expect(QuestionAnswer.allCases.map(\.title) == ["Ja", "Nein", "Weiß nicht", "Nicht mehr fragen"])
        #expect(QuestionAnswer.allCases.map(\.rawValue) == ["yes", "no", "unsure", "mute"])
        #expect(QuestionLog.storageKey == "serena.buddy.questions")
    }

    /// One question per wake day, pinned the day before and never swapped.
    @Test func aDayKeepsItsFirstPin() {
        var log = QuestionLog()
        do {
            let changed = log.pin("alcohol", for: "2026-12-23", on: "2026-12-22")
            #expect(changed)
        }
        do {
            let changed = log.pin("noise", for: "2026-12-23", on: "2026-12-22")
            #expect(!changed)
        }
        do {
            let changed = log.pin("noise", for: "not a day", on: "2026-12-22")
            #expect(!changed)
        }
        do {
            let changed = log.pin("", for: "2026-12-24", on: "2026-12-23")
            #expect(!changed)
        }
        #expect(log.pinned(for: "2026-12-23")?.questionID == "alcohol")
        #expect(log.pinned(for: "2026-12-23")?.pinnedOn == "2026-12-22")
        #expect(log.pinned(for: "2026-12-23")?.isOpen == true)
        #expect(log.entries.count == 1)
    }

    @Test func recordingIsIdempotentAndWinsOverADrop() {
        var log = QuestionLog()
        log.pin("alcohol", for: "2026-12-23", on: "2026-12-22")
        do {
            let changed = log.record(.no, questionID: "alcohol", wakeDay: "2026-12-23", at: qlAt, moment: .morning)
            #expect(changed)
        }
        do {
            let changed = log.record(.no, questionID: "alcohol", wakeDay: "2026-12-23", at: qlAt.addingTimeInterval(60))
            #expect(!changed)
        }
        #expect(log.pinned(for: "2026-12-23")?.answer == .no)
        #expect(log.pinned(for: "2026-12-23")?.moment == .morning)
        // A changed answer (the watch said "Ja" later) replaces it.
        do {
            let changed = log.record(.yes, questionID: "alcohol", wakeDay: "2026-12-23", at: qlAt)
            #expect(changed)
        }
        #expect(log.pinned(for: "2026-12-23")?.answer == .yes)
        // Drops never touch an answer; an answer clears a drop.
        do {
            let changed = log.drop(wakeDay: "2026-12-23", because: .tagged)
            #expect(!changed)
        }
        log.pin("noise", for: "2026-12-24", on: "2026-12-23")
        do {
            let changed = log.drop(wakeDay: "2026-12-24", because: .measured)
            #expect(changed)
        }
        do {
            let changed = log.drop(wakeDay: "2026-12-24", because: .tagged)
            #expect(!changed)
        }
        do {
            let changed = log.record(.unsure, questionID: "noise", wakeDay: "2026-12-24", at: qlAt)
            #expect(changed)
        }
        #expect(log.pinned(for: "2026-12-24")?.dropped == nil)
        // A watch answer for a day without a pin gets one (pinned the day before).
        do {
            let changed = log.record(.no, questionID: "stress", wakeDay: "2026-12-20", at: qlAt)
            #expect(changed)
        }
        #expect(log.pinned(for: "2026-12-20")?.pinnedOn == "2026-12-19")
        do {
            let changed = log.record(.no, questionID: "stress", wakeDay: "Montag", at: qlAt)
            #expect(!changed)
        }
        #expect(log.entries.map(\.wakeDay) == ["2026-12-20", "2026-12-23", "2026-12-24"])
    }

    @Test func undoKeepsThePin() {
        var log = QuestionLog()
        log.pin("worry", for: "2026-12-23", on: "2026-12-22")
        log.record(.yes, questionID: "worry", wakeDay: "2026-12-23", at: qlAt, moment: .morning)
        do {
            let changed = log.undo(wakeDay: "2026-12-23")
            #expect(changed)
        }
        do {
            let changed = log.undo(wakeDay: "2026-12-23")
            #expect(!changed)
        }
        let entry = log.pinned(for: "2026-12-23")
        #expect(entry?.questionID == "worry")
        #expect(entry?.answer == nil)
        #expect(entry?.answeredAt == nil)
        #expect(entry?.isOpen == true)
        do {
            let changed = log.pin("noise", for: "2026-12-23", on: "2026-12-22")
            #expect(!changed)
        }
    }

    @Test func statsAndStreaks() {
        var log = QuestionLog()
        let days = ["2026-11-01", "2026-11-05", "2026-11-09", "2026-11-13", "2026-11-17"]
        let answers: [QuestionAnswer?] = [.yes, .no, nil, .no, .no]
        for (day, answer) in zip(days, answers) {
            log.pin("alcohol", for: day, on: BinisoftExchange.day(day, adding: -1)!)
            if let answer { log.record(answer, questionID: "alcohol", wakeDay: day, at: qlAt) }
        }
        log.pin("alcohol", for: "2026-11-20", on: "2026-11-19")
        log.drop(wakeDay: "2026-11-20", because: .measured)
        let stats = log.stats("alcohol")
        #expect(stats.lastYes == "2026-11-01")
        #expect(stats.noStreak == 3)
        #expect(stats.unsureStreak == 0)
        #expect(stats.lastAnswered == "2026-11-17")
        // A Health drop isn't an offer.
        #expect(stats.lastOffered == "2026-11-17")
        #expect(log.stats("noise") == QuestionStats())
        // A tag that was already set counts like "Ja"; a check-in settles it as asked.
        log.pin("noise", for: "2026-11-21", on: "2026-11-20")
        log.drop(wakeDay: "2026-11-21", because: .tagged)
        log.pin("stress", for: "2026-11-22", on: "2026-11-21")
        log.drop(wakeDay: "2026-11-22", because: .checkIn)
        #expect(log.stats("noise").lastYes == "2026-11-21")
        #expect(log.stats("noise").lastOffered == "2026-11-21")
        #expect(log.stats("stress").lastOffered == "2026-11-22")
        #expect(log.stats("stress").lastYes == nil)
    }

    /// Eight "Nein" in a row without a "Ja" for 60 days: irrelevant, paused for 30 days. Three "Weiß nicht": 14.
    @Test func pausesFromTheQuestionsOwnAnswers() {
        var log = QuestionLog()
        var day = "2026-09-01"
        for _ in 0..<8 {
            log.record(.no, questionID: "light", wakeDay: day, at: qlAt)
            day = BinisoftExchange.day(day, adding: 4)!
        }
        let last = "2026-09-29"
        #expect(log.stats("light").noStreak == 8)
        #expect(log.irrelevantTags(today: "2026-10-01") == ["light"])
        #expect(log.resumesOn("light") == BinisoftExchange.day(last, adding: 30))
        // A recent "Ja" keeps it relevant.
        var recent = log
        recent.record(.yes, questionID: "light", wakeDay: "2026-08-20", at: qlAt)
        #expect(recent.stats("light").noStreak == 8)
        #expect(recent.irrelevantTags(today: "2026-10-01").isEmpty)
        #expect(recent.resumesOn("light") == nil)
        // Seven "Nein" aren't enough.
        var seven = QuestionLog()
        day = "2026-09-01"
        for _ in 0..<7 {
            seven.record(.no, questionID: "light", wakeDay: day, at: qlAt)
            day = BinisoftExchange.day(day, adding: 4)!
        }
        #expect(seven.resumesOn("light") == nil)

        var unsure = QuestionLog()
        for wake in ["2026-12-01", "2026-12-06", "2026-12-11"] {
            unsure.record(.unsure, questionID: "worry", wakeDay: wake, at: qlAt)
        }
        #expect(unsure.stats("worry").unsureStreak == 3)
        #expect(unsure.resumesOn("worry") == "2026-12-25")
        unsure.record(.yes, questionID: "worry", wakeDay: "2026-12-16", at: qlAt)
        #expect(unsure.resumesOn("worry") == nil)
        // "Nicht mehr fragen" is neither part of a streak nor an answer the stats look at.
        unsure.record(.mute, questionID: "worry", wakeDay: "2026-12-20", at: qlAt)
        #expect(unsure.stats("worry").lastAnswered == "2026-12-16")
    }

    /// Three asked days in a row without any answer: no questions for 7 days.
    @Test func ignoredQuestionsPauseAllQuestions() {
        var log = QuestionLog()
        for day in ["2026-12-18", "2026-12-19", "2026-12-20"] {
            log.pin("alcohol", for: day, on: BinisoftExchange.day(day, adding: -1)!)
        }
        #expect(log.globalResumesOn(today: "2026-12-21") == "2026-12-27")
        #expect(!log.allowsQuestions(on: "2026-12-22", today: "2026-12-21"))
        #expect(log.allowsQuestions(on: "2026-12-27", today: "2026-12-26"))
        // The day itself doesn't count yet: on the morning of the third day it can still be answered.
        #expect(log.globalResumesOn(today: "2026-12-20") == nil)
        // One answer breaks the run; so does a check-in that settled it; a Health drop doesn't count at all.
        var answered = log
        answered.record(.no, questionID: "alcohol", wakeDay: "2026-12-19", at: qlAt)
        #expect(answered.globalResumesOn(today: "2026-12-21") == nil)
        var checkedIn = log
        checkedIn.drop(wakeDay: "2026-12-20", because: .checkIn)
        #expect(checkedIn.globalResumesOn(today: "2026-12-21") == nil)
        var measured = log
        measured.drop(wakeDay: "2026-12-20", because: .measured)
        #expect(measured.globalResumesOn(today: "2026-12-21") == nil)
        measured.pin("noise", for: "2026-12-17", on: "2026-12-16")
        #expect(measured.globalResumesOn(today: "2026-12-21") == "2026-12-26")
    }

    /// A drop notes its time; an answer clears it with the drop.
    @Test func dropsNoteTheirTime() {
        var log = QuestionLog()
        log.pin("alcohol", for: "2026-12-23", on: "2026-12-22")
        do {
            let changed = log.drop(wakeDay: "2026-12-23", because: .checkIn, at: qlAt)
            #expect(changed)
        }
        #expect(log.pinned(for: "2026-12-23")?.droppedAt == qlAt)
        // A second drop never moves the time.
        do {
            let changed = log.drop(wakeDay: "2026-12-23", because: .tagged, at: qlAt.addingTimeInterval(3600))
            #expect(!changed)
        }
        #expect(log.pinned(for: "2026-12-23")?.droppedAt == qlAt)
        #expect(QuestionLog.decoded(log.encoded()) == log)
        log.record(.yes, questionID: "alcohol", wakeDay: "2026-12-23", at: qlAt)
        #expect(log.pinned(for: "2026-12-23")?.dropped == nil)
        #expect(log.pinned(for: "2026-12-23")?.droppedAt == nil)
        // Without a time (stored before it was kept) it reads as nil; a time without a drop is ignored.
        let json = #"""
        {"entries":[
          {"questionID":"noise","wakeDay":"2026-12-20","dropped":"tagged"},
          {"questionID":"light","wakeDay":"2026-12-21","droppedAt":1798000000},
          {"questionID":"stress","wakeDay":"2026-12-22","dropped":"checkIn","droppedAt":"gestern"}
        ]}
        """#
        let old = QuestionLog.decoded(Data(json.utf8))
        #expect(old.entries.count == 3)
        #expect(old.pinned(for: "2026-12-20")?.dropped == .tagged)
        #expect(old.pinned(for: "2026-12-20")?.droppedAt == nil)
        #expect(old.pinned(for: "2026-12-21")?.droppedAt == nil)
        #expect(old.pinned(for: "2026-12-22")?.dropped == .checkIn)
        #expect(old.pinned(for: "2026-12-22")?.droppedAt == nil)
    }

    /// The log follows the settings' mutes, so a watch mute older than the last time a question was allowed again
    /// never mutes it again – and every other watch mute counts, whatever the night's answer says.
    @Test func mutesAreFollowed() {
        let early = qlAt.addingTimeInterval(-3600)
        let lifted = qlAt
        let late = qlAt.addingTimeInterval(3600)
        var log = QuestionLog()
        #expect(log.acceptsMute("alcohol", tappedAt: early))
        do {
            let changed = log.followMutes(["noise", " alcohol ", "", "noise"], at: early)
            #expect(changed)
        }
        #expect(log.knownMutes == ["alcohol", "noise"])
        #expect(log.mutesLifted.isEmpty)
        // The same mutes in another order change nothing.
        do {
            let changed = log.followMutes(["alcohol", "noise"], at: lifted)
            #expect(!changed)
        }
        // "Stummgeschaltete Fragen wieder erlauben" (or „Rückgängig“) for alcohol.
        do {
            let changed = log.followMutes(["noise"], at: lifted)
            #expect(changed)
        }
        #expect(log.knownMutes == ["noise"])
        #expect(log.mutesLifted == ["alcohol": lifted])
        #expect(!log.acceptsMute("alcohol", tappedAt: early))
        #expect(!log.acceptsMute(" alcohol", tappedAt: lifted))
        #expect(log.acceptsMute("alcohol", tappedAt: late))
        #expect(log.acceptsMute("stress", tappedAt: early))
        #expect(!log.acceptsMute(" ", tappedAt: late))
        // Muted and allowed again later: the newer time counts; an older look never moves it back.
        log.followMutes(["alcohol", "noise"], at: late)
        log.followMutes([], at: late.addingTimeInterval(60))
        #expect(log.mutesLifted == ["alcohol": late.addingTimeInterval(60), "noise": late.addingTimeInterval(60)])
        log.followMutes(["alcohol"], at: early)
        log.followMutes([], at: early)
        #expect(log.mutesLifted["alcohol"] == late.addingTimeInterval(60))
        // Stored and read back; a log without the fields (an older build) has no mutes.
        #expect(QuestionLog.decoded(log.encoded()) == log)
        let text = String(decoding: log.encoded(), as: UTF8.self)
        #expect(text.contains(#""mutesLifted""#))
        let old = QuestionLog.decoded(Data(#"{"entries":[{"questionID":"noise","wakeDay":"2026-12-20"}]}"#.utf8))
        #expect(old.knownMutes.isEmpty)
        #expect(old.mutesLifted.isEmpty)
        #expect(old.entries.count == 1)
        let odd = QuestionLog.decoded(Data(#"{"entries":[],"knownMutes":"noise","mutesLifted":[1,2]}"#.utf8))
        #expect(odd == QuestionLog())
        // A first look at existing mutes notes no lift.
        var fresh = QuestionLog()
        fresh.followMutes(["light"], at: late)
        #expect(fresh.mutesLifted.isEmpty)
        #expect(fresh.acceptsMute("light", tappedAt: early))
    }

    @Test func pruneKeeps180Days() {
        var log = QuestionLog()
        log.pin("alcohol", for: "2026-05-01", on: "2026-04-30")
        log.pin("noise", for: "2026-06-30", on: "2026-06-29")
        log.pin("stress", for: "2026-12-24", on: "2026-12-23")
        do {
            let changed = log.prune(today: "2026-12-23")
            #expect(changed)
        }
        #expect(log.entries.map(\.wakeDay) == ["2026-06-30", "2026-12-24"])
        do {
            let changed = log.prune(today: "2026-12-23")
            #expect(!changed)
        }
        do {
            let changed = log.prune(today: "kein Tag")
            #expect(!changed)
        }
    }

    @Test func storageRoundTripsAndIsLenient() throws {
        var log = QuestionLog()
        log.pin("alcohol", for: "2026-12-22", on: "2026-12-21")
        log.record(.yes, questionID: "alcohol", wakeDay: "2026-12-22", at: qlAt, moment: .evening)
        log.pin("noise", for: "2026-12-23", on: "2026-12-22")
        log.drop(wakeDay: "2026-12-23", because: .checkIn)
        let data = log.encoded()
        #expect(QuestionLog.decoded(data) == log)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""answer":"yes""#))
        #expect(text.contains(#""dropped":"checkIn""#))
        #expect(QuestionLog.decoded(nil) == QuestionLog())
        #expect(QuestionLog.decoded(Data()) == QuestionLog())
        #expect(QuestionLog.decoded(Data("kaputt".utf8)) == QuestionLog())
        #expect(QuestionLog.decoded(Data(#"{"entries":"nope"}"#.utf8)) == QuestionLog())
        // Unknown answers and moments read as missing, broken entries are skipped, duplicates keep the last.
        let json = #"""
        {"entries":[
          {"questionID":"stress","wakeDay":"2026-12-20","answer":"vielleicht","moment":"mittags","dropped":"weg"},
          {"questionID":"worry","wakeDay":"2026-12-21","pinnedOn":"2026-12-20","answer":"no","answeredAt":1798000000},
          {"questionID":"noise"},
          {"wakeDay":"2026-12-22"},
          {"questionID":"light","wakeDay":"22.12.2026"},
          {"questionID":"alcohol","wakeDay":"2026-12-21","answer":"unsure"},
          {"questionID":"nap","wakeDay":"2026-12-19","future":true}
        ]}
        """#
        let lenient = QuestionLog.decoded(Data(json.utf8))
        #expect(lenient.entries.map(\.wakeDay) == ["2026-12-19", "2026-12-20", "2026-12-21"])
        let stress = try #require(lenient.pinned(for: "2026-12-20"))
        #expect(stress.answer == nil)
        #expect(stress.moment == nil)
        #expect(stress.dropped == nil)
        #expect(stress.pinnedOn == "2026-12-20")
        #expect(lenient.pinned(for: "2026-12-21")?.questionID == "alcohol")
        #expect(lenient.pinned(for: "2026-12-21")?.answer == .unsure)
    }
}
