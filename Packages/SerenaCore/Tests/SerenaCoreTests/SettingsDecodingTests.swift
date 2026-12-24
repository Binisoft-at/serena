import Foundation
import Testing
@testable import SerenaCore

/// The synced settings JSON stays readable across builds: missing fields keep their defaults, unknown values
/// fall back, and new fields travel with the rest.
@Suite("Settings decoding")
struct SettingsDecodingTests {
    @Test func olderSettingsGetTheNewDefaults() throws {
        // Written by a build that knew neither the Hera switch nor the Buddy setting.
        let old = #"{"sleepGoalMinutes":450,"thaliaDeliver":false,"smartWake":false,"modifiedAt":1795327800}"#
        let settings = try #require(SerenaSettings.decoded(Data(old.utf8)))
        #expect(settings.sleepGoalMinutes == 450)
        #expect(!settings.thaliaDeliver)
        #expect(!settings.smartWake)
        #expect(settings.heraDeliver)
        #expect(settings.buddyPresence == .compact)
        #expect(settings.nightMessage)
        #expect(settings.buddyQuestions)
        #expect(settings.mutedQuestions.isEmpty)
        #expect(settings.reportWeekday == 7)
        #expect(SerenaSettings.decoded(Data("{}".utf8)) == SerenaSettings())
        #expect(SerenaSettings().heraDeliver)
        #expect(SerenaSettings().buddyPresence == .compact)
        #expect(SerenaSettings().nightMessage)
        #expect(SerenaSettings().buddyQuestions)
        #expect(SerenaSettings().mutedQuestions.isEmpty)
        #expect(SerenaSettings().reportWeekday == 7)
    }

    /// "Mitteilung zur Nacht" syncs with the other settings; a build that doesn't know it reads it as on.
    @Test func nightMessageRoundTripsAndFallsBack() throws {
        var settings = SerenaSettings()
        settings.nightMessage = false
        let data = settings.encoded()
        #expect(String(decoding: data, as: UTF8.self).contains(#""nightMessage":false"#))
        let copy = try #require(SerenaSettings.decoded(data))
        #expect(!copy.nightMessage)
        #expect(copy == settings)
        let odd = try #require(SerenaSettings.decoded(Data(#"{"nightMessage":"off","morningCheckIn":false}"#.utf8)))
        #expect(odd.nightMessage)
        #expect(!odd.morningCheckIn)
        #expect(SerenaSettings.decoded(Data(#"{"nightMessage":0}"#.utf8))?.nightMessage == true)
    }

    /// Like the morning check-in, the night message is a CSV setting (`night_message`, yes/no).
    @Test func nightMessageInTheCSV() {
        var settings = SerenaSettings()
        #expect(settings.csvEntries.first { $0.key == "night_message" }?.value == "yes")
        settings.nightMessage = false
        let entries = settings.csvEntries
        let keys = entries.map(\.key)
        #expect(entries.first { $0.key == "night_message" }?.value == "no")
        #expect(keys.firstIndex(of: "night_message") == keys.firstIndex(of: "morning_check_in").map { $0 + 1 })
        let back = SerenaSettings().applying(entries)
        #expect(back.problems.isEmpty)
        #expect(back.settings == settings)
        #expect(back.changes == [SettingChange(key: "night_message", title: "Mitteilung zur Nacht", old: "yes", new: "no")])
        #expect(SerenaSettings.settingTitle("night_message") == "Mitteilung zur Nacht")
        #expect(SerenaSettings.settingValueText("night_message", "no") == "Aus")
        #expect(SerenaSettings.settingValueText("night_message", "yes") == "An")
        var other = SerenaSettings()
        #expect(other.apply(SettingEntry(key: "Night_Message", value: "off")) == nil)
        #expect(!other.nightMessage)
        #expect(other.apply(SettingEntry(key: "night_message", value: "vielleicht")) == "night_message: erlaubt sind yes oder no")
        #expect(!other.nightMessage)
        #expect(AIPrompts.settingKeyHelp.joined().contains("night_message (yes/no)"))
    }

    @Test func newFieldsRoundTrip() throws {
        var settings = SerenaSettings()
        settings.heraDeliver = false
        settings.buddyPresence = .quiet
        let data = settings.encoded()
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""heraDeliver":false"#))
        #expect(text.contains(#""buddyPresence":"quiet""#))
        let copy = try #require(SerenaSettings.decoded(data))
        #expect(copy == settings)
        #expect(!copy.heraDeliver)
        #expect(copy.buddyPresence == .quiet)
        for presence in BuddyPresence.allCases {
            settings.buddyPresence = presence
            #expect(SerenaSettings.decoded(settings.encoded())?.buddyPresence == presence)
        }
    }

    @Test func badValuesFallBackWithoutLosingTheRest() throws {
        let json = #"{"sleepGoalMinutes":500,"heraDeliver":"maybe","buddyPresence":"loud"}"#
        let settings = try #require(SerenaSettings.decoded(Data(json.utf8)))
        #expect(settings.sleepGoalMinutes == 500)
        #expect(settings.heraDeliver)
        #expect(settings.buddyPresence == .compact)
        let number = try #require(SerenaSettings.decoded(Data(#"{"buddyPresence":2,"heraDeliver":false}"#.utf8)))
        #expect(number.buddyPresence == .compact)
        #expect(!number.heraDeliver)
    }

    /// The Buddy's questions and report day sync with the rest; questions are on by default.
    @Test func buddyQuestionSettingsRoundTripAndFallBack() throws {
        var settings = SerenaSettings()
        settings.buddyQuestions = false
        settings.muteQuestion(" alcohol ")
        settings.muteQuestion("noise")
        settings.muteQuestion("alcohol")
        settings.muteQuestion("  ")
        settings.reportWeekday = 2
        #expect(settings.mutedQuestions == ["alcohol", "noise"])
        #expect(settings.isQuestionMuted("alcohol"))
        #expect(settings.isQuestionMuted(" noise"))
        #expect(!settings.isQuestionMuted("stress"))
        let data = settings.encoded()
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""buddyQuestions":false"#))
        #expect(text.contains(#""mutedQuestions":["alcohol","noise"]"#))
        #expect(text.contains(#""reportWeekday":2"#))
        let copy = try #require(SerenaSettings.decoded(data))
        #expect(copy == settings)
        settings.unmuteQuestions()
        #expect(settings.mutedQuestions.isEmpty)
        #expect(!settings.isQuestionMuted("alcohol"))

        // Wrong types and values fall back to the defaults without losing the rest.
        let odd = #"{"sleepGoalMinutes":500,"buddyQuestions":"yes","mutedQuestions":"alcohol","reportWeekday":9}"#
        let fallback = try #require(SerenaSettings.decoded(Data(odd.utf8)))
        #expect(fallback.sleepGoalMinutes == 500)
        #expect(fallback.buddyQuestions)
        #expect(fallback.mutedQuestions.isEmpty)
        #expect(fallback.reportWeekday == 7)
        for (raw, expected) in [("0", 7), ("1", 1), ("7", 7), ("-3", 7), ("\"Mo\"", 7)] {
            let json = #"{"reportWeekday":"# + raw + "}"
            #expect(SerenaSettings.decoded(Data(json.utf8))?.reportWeekday == expected, "\(raw)")
        }
        // Blanks and repeats are cleaned up on decoding.
        let messy = try #require(SerenaSettings.decoded(Data(#"{"mutedQuestions":["noise"," noise ","","stress"]}"#.utf8)))
        #expect(messy.mutedQuestions == ["noise", "stress"])
    }

    // Device preferences for other apps and the Buddy are not part of the CSV export.
    @Test func notInTheCSVExport() {
        var settings = SerenaSettings()
        settings.heraDeliver = false
        settings.buddyPresence = .quiet
        settings.buddyQuestions = false
        settings.muteQuestion("alcohol")
        settings.reportWeekday = 1
        let keys = settings.csvEntries.map(\.key)
        #expect(!keys.contains { $0.lowercased().contains("hera") || $0.lowercased().contains("buddy") })
        #expect(!keys.contains { $0.lowercased().contains("question") || $0.lowercased().contains("report") })
        #expect(settings.csvEntries == SerenaSettings().csvEntries)
    }
}
