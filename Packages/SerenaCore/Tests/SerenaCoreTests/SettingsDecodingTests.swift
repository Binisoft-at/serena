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
        #expect(SerenaSettings.decoded(Data("{}".utf8)) == SerenaSettings())
        #expect(SerenaSettings().heraDeliver)
        #expect(SerenaSettings().buddyPresence == .compact)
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

    // Device preferences for other apps and the Buddy are not part of the CSV export.
    @Test func notInTheCSVExport() {
        var settings = SerenaSettings()
        settings.heraDeliver = false
        settings.buddyPresence = .quiet
        let keys = settings.csvEntries.map(\.key)
        #expect(!keys.contains { $0.lowercased().contains("hera") || $0.lowercased().contains("buddy") })
        #expect(settings.csvEntries == SerenaSettings().csvEntries)
    }
}
