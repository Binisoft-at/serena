import Foundation
import Testing
@testable import SerenaCore

private let buddyClock = DayClock(timeZone: TimeZone(identifier: "Europe/Vienna")!)

private func buddyAt(_ text: String) -> Date { ExchangeDate.parse(text)! }

/// Tuesday 22 Dec. 2026: wind-down 21:45, lights out 22:30; last night ended 06:50.
private let windDown = buddyAt("2026-12-22T21:45:00+01:00")
private let lightsOut = buddyAt("2026-12-22T22:30:00+01:00")
private let wokeThisMorning = buddyAt("2026-12-22T06:50:00+01:00")

private func phase(_ now: String, open: String? = nil, windDown: Date? = windDown, lightsOut: Date? = lightsOut,
                   woke: Date? = wokeThisMorning) -> BuddyPhase {
    BuddyPhase.phase(now: buddyAt(now), openNightSince: open.map(buddyAt), windDownAt: windDown, lightsOutAt: lightsOut,
                     wokeAt: woke, clock: buddyClock)
}

private func context(_ now: String, hasNights: Bool = true, lastNight: BuddyContext.LastNight? = nil,
                     open: String? = nil, healthConnected: Bool = false, lastRefresh: Date? = nil,
                     windDownDone: Bool = false, daysAway: Int? = nil, eveningAction: String? = nil,
                     plan: Bool = true, reportLine: String? = nil) -> BuddyContext {
    let date = buddyAt(now)
    let today = buddyClock.day(date)
    // The plan as the analysis gives it: before 05:00 still last evening's, from then on tonight's.
    let planDay = buddyClock.hour(date) < 5 ? buddyClock.day(today, adding: -1) : today
    return BuddyContext(now: date, clock: buddyClock, openNightSince: open.map(buddyAt), hasNights: hasNights,
                        healthConnected: healthConnected, lastRefresh: lastRefresh,
                        lastNight: lastNight ?? BuddyContext.LastNight(wakeDay: today, isComplete: true,
                                                                       headline: "Gut geschlafen"),
                        windDownAt: plan ? buddyClock.date(day: planDay, minutes: 21 * 60 + 45) : nil,
                        lightsOutAt: plan ? buddyClock.date(day: planDay, minutes: 22 * 60 + 30) : nil,
                        wokeAt: buddyClock.date(day: buddyClock.hour(date) < 5 ? buddyClock.day(today, adding: -1) : today,
                                                minutes: 6 * 60 + 50),
                        windDownDone: windDownDone, daysSinceLastOpen: daysAway, eveningAction: eveningAction,
                        reportLine: reportLine)
}

@Suite("Buddy")
struct BuddyMessageTests {
    @Test func phaseBoundaries() {
        // Day until an hour before the wind-down, evening until lights-out, then night.
        #expect(phase("2026-12-22T12:00:00+01:00") == .day)
        #expect(phase("2026-12-22T20:44:00+01:00") == .day)
        #expect(phase("2026-12-22T20:45:00+01:00") == .evening)
        #expect(phase("2026-12-22T22:29:00+01:00") == .evening)
        #expect(phase("2026-12-22T22:30:00+01:00") == .night)
        #expect(phase("2026-12-22T23:50:00+01:00") == .night)
        // "Ins Bett" makes it night at once, also early.
        #expect(phase("2026-12-22T21:10:00+01:00", open: "2026-12-22T21:05:00+01:00") == .night)
        // "Ich bin wach" after an early "Ins Bett": back to the evening.
        #expect(phase("2026-12-22T21:40:00+01:00", woke: buddyAt("2026-12-22T21:30:00+01:00")) == .evening)
        // Without a plan: the evening starts at 18:00.
        #expect(phase("2026-12-22T17:59:00+01:00", windDown: nil, lightsOut: nil) == .day)
        #expect(phase("2026-12-22T18:00:00+01:00", windDown: nil, lightsOut: nil) == .evening)
        #expect(phase("2026-12-22T23:59:00+01:00", windDown: nil, lightsOut: nil) == .evening)
        #expect(phase("2026-12-23T01:00:00+01:00", windDown: nil, lightsOut: nil) == .night)
    }

    @Test func morningStartsWithTheWakeUpAndEndsAtNoon() {
        // After lights-out it stays night until a wake-up – an early one starts the morning.
        #expect(phase("2026-12-23T04:30:00+01:00") == .night)
        #expect(phase("2026-12-23T04:30:00+01:00", woke: buddyAt("2026-12-23T04:20:00+01:00")) == .morning)
        // From 05:00 it is morning even without a recorded wake-up (the plan has moved on to tonight).
        let tonightWindDown = buddyAt("2026-12-23T21:45:00+01:00")
        let tonightLightsOut = buddyAt("2026-12-23T22:30:00+01:00")
        #expect(phase("2026-12-23T04:59:00+01:00", windDown: tonightWindDown, lightsOut: tonightLightsOut, woke: nil) == .night)
        #expect(phase("2026-12-23T05:00:00+01:00", windDown: tonightWindDown, lightsOut: tonightLightsOut, woke: nil) == .morning)
        #expect(phase("2026-12-22T11:59:00+01:00") == .morning)
        #expect(phase("2026-12-22T12:00:00+01:00") == .day)
        // An old wake-up doesn't make a morning; old evening data doesn't make an evening.
        #expect(phase("2026-12-23T13:00:00+01:00") == .day)
        #expect(phase("2026-12-23T13:00:00+01:00", lightsOut: nil) == .day)
        // A late plan: lights out at 00:30 – the evening runs past midnight.
        let late = (windDown: buddyAt("2026-12-22T23:45:00+01:00"), lightsOut: buddyAt("2026-12-23T00:30:00+01:00"))
        #expect(phase("2026-12-22T22:44:00+01:00", windDown: late.windDown, lightsOut: late.lightsOut) == .day)
        #expect(phase("2026-12-22T22:45:00+01:00", windDown: late.windDown, lightsOut: late.lightsOut) == .evening)
        #expect(phase("2026-12-23T00:10:00+01:00", windDown: late.windDown, lightsOut: late.lightsOut) == .evening)
        #expect(phase("2026-12-23T00:30:00+01:00", windDown: late.windDown, lightsOut: late.lightsOut) == .night)
        // Debt only shows in the morning and during the day.
        #expect(BuddyPhase.allCases.filter(\.showsSleepDebt) == [.morning, .day])
        #expect(context("2026-12-22T21:00:00+01:00").phase == .evening)
    }

    @Test func aPlanFromLastEveningDoesNotHoldTheMorningBack() {
        // The app still has last evening's plan (nothing recomputed since): from 05:00 it is morning anyway.
        #expect(phase("2026-12-23T04:59:00+01:00", woke: nil) == .night)
        #expect(phase("2026-12-23T05:00:00+01:00", woke: nil) == .morning)
        #expect(phase("2026-12-23T07:00:00+01:00", woke: nil) == .morning)
        #expect(phase("2026-12-23T11:59:00+01:00", woke: nil) == .morning)
        #expect(phase("2026-12-23T12:00:00+01:00", woke: nil) == .day)
        // Lights out after midnight: night until 05:00, then morning.
        let late = buddyAt("2026-12-23T01:30:00+01:00")
        #expect(phase("2026-12-23T04:30:00+01:00", windDown: nil, lightsOut: late, woke: nil) == .night)
        #expect(phase("2026-12-23T05:10:00+01:00", windDown: nil, lightsOut: late, woke: nil) == .morning)
        // An open night stays night whatever the clock says.
        #expect(phase("2026-12-23T07:00:00+01:00", open: "2026-12-22T22:40:00+01:00", woke: nil) == .night)
    }

    @Test func aNightInBedOnlyIsNamedWithItsSource() {
        let only = BuddyContext.LastNight(wakeDay: "2026-12-22", isComplete: true, inBedOnlySource: "Sleep Cycle")
        #expect(!only.isComplete)
        let message = BuddyMessage.message(for: context("2026-12-22T07:30:00+01:00", lastNight: only), presence: .compact)
        #expect(message?.kind == .incomplete)
        #expect(message?.text
            == "Für diese Nacht liegt nur die Zeit im Bett vor (Sleep Cycle) – ohne Schlafzeit gibt es keinen Schlafwert.")
        #expect(message?.action == .completeNight(wakeDay: "2026-12-22"))
        #expect(message?.pose == .supportive)
        // "Leise": no comment; the screen shows the night's own text (`InBedOnlyNight.message`).
        #expect(BuddyMessage.message(for: context("2026-12-22T07:30:00+01:00", lastNight: only), presence: .quiet) == nil)
        // An older in-bed-only night doesn't speak for this morning's.
        let older = BuddyContext.LastNight(wakeDay: "2026-12-20", isComplete: false, inBedOnlySource: "Sleep Cycle")
        #expect(BuddyMessage.message(for: context("2026-12-22T07:30:00+01:00", lastNight: older), presence: .compact)?.text
            == BuddyCopy.incomplete)
    }

    @Test func nothingAtNight() {
        for presence in BuddyPresence.allCases {
            #expect(BuddyMessage.message(for: context("2026-12-22T23:00:00+01:00"), presence: presence) == nil)
            #expect(BuddyMessage.message(for: context("2026-12-23T02:00:00+01:00"), presence: presence) == nil)
            let open = context("2026-12-22T21:30:00+01:00", open: "2026-12-22T21:20:00+01:00", healthConnected: true,
                               lastRefresh: buddyAt("2026-12-21T06:00:00+01:00"), daysAway: 9)
            #expect(open.phase == .night)
            #expect(BuddyMessage.message(for: open, presence: presence) == nil)
        }
    }

    @Test func morningOffersTheNightOrAsksForWhatIsMissing() {
        let complete = BuddyMessage.message(for: context("2026-12-22T07:30:00+01:00"), presence: .compact)
        #expect(complete == BuddyMessage(kind: .offer, pose: .morning, text: BuddyCopy.offer,
                                         action: .showNight(wakeDay: "2026-12-22")))
        #expect(complete?.text == "Die Nacht ist erfasst. Möchtest du den Verlauf ansehen oder eine kurze Notiz ergänzen?")
        #expect(complete?.action?.title == "Details ansehen")

        let partial = BuddyMessage.message(for: context("2026-12-22T07:30:00+01:00",
                                                        lastNight: .init(wakeDay: "2026-12-22", isComplete: false)),
                                           presence: .compact)
        #expect(partial?.kind == .incomplete)
        #expect(partial?.text == "Für diese Nacht liegt noch keine vollständige Aufzeichnung vor.")
        #expect(partial?.action == .completeNight(wakeDay: "2026-12-22"))
        #expect(partial?.action?.title == "Angaben ergänzen")
        #expect(partial?.pose == .supportive)

        // The latest night is older than this morning: this morning's is missing.
        let older = BuddyMessage.message(for: context("2026-12-22T08:00:00+01:00",
                                                      lastNight: .init(wakeDay: "2026-12-20", isComplete: true)),
                                         presence: .full)
        #expect(older?.kind == .incomplete)
        #expect(older?.action == .completeNight(wakeDay: "2026-12-22"))

        // No nights at all: the empty state.
        #expect(BuddyMessage.message(for: context("2026-12-22T08:00:00+01:00", hasNights: false), presence: .compact)
            == BuddyMessage.empty)
    }

    @Test func staleOnlyWhenTheLastReadIsKnownAndOld() {
        let old = buddyAt("2026-12-22T01:00:00+01:00")
        let stale = BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", healthConnected: true, lastRefresh: old),
                                         presence: .compact)
        #expect(stale?.kind == .stale)
        #expect(stale?.text == "Die angezeigten Daten sind noch nicht aktuell. Den letzten Stand findest du bei der Quelle.")
        #expect(stale?.action == .showDataStatus)
        #expect(stale?.action?.title == "Datenstand ansehen")
        // Unknown (not read yet since launch) is not stale; neither is a recent read or no Health at all.
        #expect(!context("2026-12-22T14:00:00+01:00", healthConnected: true, lastRefresh: nil).isStale)
        #expect(!context("2026-12-22T14:00:00+01:00", healthConnected: true,
                         lastRefresh: buddyAt("2026-12-22T02:30:00+01:00")).isStale)
        #expect(!context("2026-12-22T14:00:00+01:00", healthConnected: false, lastRefresh: old).isStale)
        #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", healthConnected: true, lastRefresh: nil),
                                     presence: .compact) == nil)
    }

    @Test func reentryAfterThreeDaysAway() {
        let back = BuddyMessage.message(for: context("2026-12-22T15:00:00+01:00", daysAway: 3), presence: .compact)
        #expect(back == BuddyMessage(kind: .reentry, pose: .neutral, text: BuddyCopy.reentry, action: .openRoutine))
        #expect(back?.text == "Du kannst heute wieder mit einer kleinen Abendroutine beginnen.")
        #expect(back?.action?.title == "Abendroutine öffnen")
        #expect(BuddyMessage.message(for: context("2026-12-22T15:00:00+01:00", daysAway: 2), presence: .compact) == nil)
        #expect(BuddyMessage.message(for: context("2026-12-22T21:00:00+01:00", daysAway: 5), presence: .compact)?.kind
            == .reentry)
    }

    @Test func eveningIsCalm() {
        let plain = BuddyMessage.message(for: context("2026-12-22T21:00:00+01:00"), presence: .compact)
        #expect(plain == BuddyMessage(kind: .evening, pose: .resting, text: "Deine Abendroutine ist bereit, wann immer du magst.",
                                      action: .openRoutine))
        let lever = "Licht aus heute um 22:15 – wenn du noch nicht müde bist, darf es auch etwas später werden."
        #expect(BuddyMessage.message(for: context("2026-12-22T21:00:00+01:00", eveningAction: "  \(lever) "),
                                     presence: .compact)?.text == lever)
        for pressure in ["Noch 1 h 20 min Schlafschuld – geh heute früher ins Bett.", "Hol dir 6 Punkte mehr: früher ins Bett.",
                         "Dein Schlafkonto ist im Minus.", "Garantiert klappt das heute.", "   "] {
            #expect(BuddyMessage.message(for: context("2026-12-22T21:00:00+01:00", eveningAction: pressure),
                                         presence: .full)?.text == BuddyCopy.evening)
        }
        // Once the routine is ticked off the Buddy says nothing more.
        #expect(BuddyMessage.message(for: context("2026-12-22T21:30:00+01:00", windDownDone: true), presence: .full) == nil)
        // Without nights the evening still points to the routine.
        #expect(BuddyMessage.message(for: context("2026-12-22T21:30:00+01:00", hasNights: false), presence: .compact)?.kind
            == .evening)
    }

    @Test func dayIsQuietUnlessFull() {
        #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00"), presence: .compact) == nil)
        let preview = BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00"), presence: .full)
        #expect(preview == BuddyMessage(kind: .preview, pose: .neutral, text: "Heute Abend: Abendroutine ab 21:45 · Licht aus 22:30."))
        #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", plan: false), presence: .full) == nil)
        // No nights yet: the empty state, in compact and full.
        for presence in [BuddyPresence.compact, .full] {
            #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", hasNights: false), presence: presence)
                == BuddyMessage.empty)
        }
    }

    // "Leise": no proactive message in any phase. The empty state stays as the screen's own text and action.
    @Test func quietSaysNothingButTheEmptyStateStays() {
        let times = stride(from: 0, to: 24 * 60, by: 15).map { buddyAt("2026-12-22T00:00:00+01:00").addingTimeInterval(Double($0) * 60) }
        for date in times {
            let stamp = buddyClock.stamp(date)
            for ctx in [context(stamp), context(stamp, hasNights: false), context(stamp, healthConnected: true,
                                                                                  lastRefresh: date.addingTimeInterval(-86_400)),
                        context(stamp, daysAway: 10)] {
                #expect(BuddyMessage.message(for: ctx, presence: .quiet) == nil, "\(stamp)")
            }
        }
        #expect(BuddyMessage.empty.text == "Hier erscheint deine Nacht, sobald eine Aufzeichnung vorliegt.")
        #expect(BuddyMessage.empty.action == .openRoutine)
        #expect(BuddyMessage.empty.pose == .resting)
        #expect(BuddyCopy.presenceFooter == "Leise blendet den Buddy aus. Alle Funktionen bleiben gleich.")
        #expect(BuddyPresence.allCases.map(\.title) == ["Ausführlich", "Kompakt", "Leise"])
    }

    // Every message of a whole day in every presence and situation: no debt or points in the evening or at
    // night, no banned phrase, no light-sleep claim.
    @Test func noPressureAndNoBannedPhrases() {
        var texts: [String] = []
        let times = stride(from: 0, to: 48 * 60, by: 10).map { buddyAt("2026-12-22T00:00:00+01:00").addingTimeInterval(Double($0) * 60) }
        let actions: [String?] = [nil, "Noch 2 h Schlafschuld abbauen.", "5 Punkte mehr mit früherem Licht aus.", "Licht aus um 22:15."]
        let reports: [String?] = [nil, BuddyCopy.reportReady]
        for date in times {
            let stamp = buddyClock.stamp(date)
            for (action, report) in actions.flatMap({ action in reports.map { (action, $0) } }) {
                for ctx in [context(stamp, eveningAction: action, reportLine: report), context(stamp, hasNights: false, eveningAction: action),
                            context(stamp, healthConnected: true, lastRefresh: date.addingTimeInterval(-50_000), eveningAction: action),
                            context(stamp, daysAway: 4, eveningAction: action),
                            context(stamp, lastNight: .init(wakeDay: buddyClock.day(date), isComplete: false), eveningAction: action),
                            context(stamp, lastNight: .init(wakeDay: buddyClock.day(date), isComplete: true,
                                                            inBedOnlySource: "Sleep Cycle"), eveningAction: action)] {
                    for presence in BuddyPresence.allCases {
                        guard let message = BuddyMessage.message(for: ctx, presence: presence) else { continue }
                        texts.append(message.text)
                        if let action = message.action { texts.append(action.title) }
                        if ctx.phase == .evening || ctx.phase == .night {
                            #expect(BuddyCopy.isCalmForEvening(message.text), "\(stamp): \(message.text)")
                            #expect(!message.text.contains("Schlafschuld"))
                            #expect(message.pose != .celebrating)
                        }
                    }
                }
            }
        }
        texts += [BuddyCopy.empty, BuddyCopy.reentry, BuddyCopy.incomplete, BuddyCopy.offer, BuddyCopy.stale,
                  BuddyCopy.noteSaved, BuddyCopy.saveFailed, BuddyCopy.saveRetry, BuddyCopy.reduceHints,
                  BuddyCopy.correctionSaved, BuddyCopy.evening, BuddyCopy.presenceFooter,
                  BuddyCopy.inBedOnly(source: "Sleep Cycle"), BuddyCopy.reportReady]
        texts += [BuddyAction.openRoutine, .addNote(wakeDay: "2026-12-22"), .showNight(wakeDay: "2026-12-22"),
                  .completeNight(wakeDay: "2026-12-22"), .showDataStatus, .openSettings, .addNight, .showReport].map(\.title)
        #expect(Set(texts).count >= 15)
        for text in texts {
            let lower = text.lowercased()
            for banned in BuddyCopy.bannedPhrases + ["garantiert", "versagt", "enttäusch", "du musst", "ich weiß genau"] {
                #expect(!lower.contains(banned.lowercased()), "\(text)")
            }
            #expect(!lower.contains("leicht"), "\(text)")
        }
    }

    /// The report line (the weekly report or the day's trend) speaks only during the day, in compact and full,
    /// after the stale and re-entry messages; never in the morning, the evening, at night or when quiet.
    @Test func reportLineOnlyDuringTheDay() {
        let line = "Dein Schlafwert ist in den letzten 7 Tagen um 4 Punkte gestiegen."
        for presence in [BuddyPresence.compact, .full] {
            let day = BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", reportLine: "  \(line) "), presence: presence)
            #expect(day == BuddyMessage(kind: .report, pose: .neutral, text: line, action: .showReport))
            #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", reportLine: BuddyCopy.reportReady),
                                         presence: presence)?.text == "Dein Wochenbericht ist da.")
            // Morning, evening and night keep their own messages.
            #expect(BuddyMessage.message(for: context("2026-12-22T08:00:00+01:00", reportLine: line), presence: presence)?.kind
                != .report)
            #expect(BuddyMessage.message(for: context("2026-12-22T21:00:00+01:00", reportLine: line), presence: presence)?.kind
                == .evening)
            #expect(BuddyMessage.message(for: context("2026-12-22T23:30:00+01:00", reportLine: line), presence: presence) == nil)
            // Stale data and the re-entry come first; no nights is the empty state.
            #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", healthConnected: true,
                                                      lastRefresh: buddyAt("2026-12-22T01:00:00+01:00"), reportLine: line),
                                         presence: presence)?.kind == .stale)
            #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", daysAway: 4, reportLine: line),
                                         presence: presence)?.kind == .reentry)
            #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", hasNights: false, reportLine: line),
                                         presence: presence) == BuddyMessage.empty)
            // A blank line or one with a banned phrase falls back to the usual day.
            #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", reportLine: "   "), presence: presence)?.kind
                != .report)
            #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", reportLine: "Garantiert klappt das heute."),
                                         presence: presence)?.kind != .report)
        }
        #expect(BuddyMessage.message(for: context("2026-12-22T14:00:00+01:00", reportLine: line), presence: .quiet) == nil)
        #expect(BuddyAction.showReport.title == "Bericht ansehen")
    }

    @Test func presenceDecodesLeniently() throws {
        func decode(_ json: String) throws -> BuddyPresence {
            try JSONDecoder().decode([BuddyPresence].self, from: Data("[\(json)]".utf8))[0]
        }
        #expect(try decode(#""quiet""#) == .quiet)
        #expect(try decode(#""full""#) == .full)
        #expect(try decode(#""loud""#) == .compact)
        #expect(throws: DecodingError.self) { try decode("3") }
    }
}
