import Foundation
import BinisoftKitCore

/// What the tour's practice page looks like right now (built from the practice store and the open
/// screen after every change).
public struct SerenaTourSnapshot: Equatable, Sendable {
    public var isNeedOpen = false
    /// A night is in progress ("Going to bed" tapped).
    public var nightStarted = false
    public var isAlarmsOpen = false
    public var isNightOpen = false
    /// Nights with a morning rating.
    public var checkIns = 0
    public var isInsightsOpen = false
    public var onRecovery = false
    public var onLibrary = false

    public init() {}
}

/// Serena's interactive tour: hands on, on a practice store with six weeks of made-up nights. Each step
/// says why the feature is there, not just where it is. To teach a new feature: add a step with
/// `since: version + 1` and bump `version`; people who took the tour get just the new steps.
public enum SerenaTour {
    public static let version = 1

    public static let catalog = TourCatalog<SerenaTourSnapshot>.standard(
        appName: "Serena",
        version: version,
        practiceNoun: "nights",
        replayHint: "Settings → Serena Tour",
        steps: [
            TourStep(
                id: "need", symbol: "moon.stars", title: "Tonight's plan",
                body: "Serena works out how much sleep you need tonight – your base need, plus extra after hard training or short nights, minus naps – and when to turn the lights off for it. Tap \u{201C}Tonight's sleep needed\u{201D} to see how it adds up.",
                macBody: "Click \u{201C}Tonight's sleep needed\u{201D} to see how tonight's need adds up.",
                goal: .isTrue(\.isNeedOpen)
            ),
            TourStep(
                id: "bed", symbol: "bed.double", title: "Going to bed",
                body: "Tap Going to bed when you turn the lights off. Your watch can't tell lying awake from sleeping – this tap lets Serena measure how long you take to fall asleep. In the morning, tap I'm up (or stop the alarm).",
                macBody: "Click Going to bed when you turn the lights off – Serena then measures how long you take to fall asleep.",
                goal: .isTrue(\.nightStarted)
            ),
            TourStep(
                id: "alarm", symbol: "alarm", title: "A gentle, smart alarm",
                body: "Tap the alarm clock at the top. Serena wakes you in a window before your alarm time, when you sleep lightest, with a slowly rising tap on your wrist – and your iPhone rings as a backup if the watch can't.",
                macBody: "Open Alarms: Serena wakes you gently in a window before your alarm time.",
                goal: .isTrue(\.isAlarmsOpen)
            ),
            TourStep(
                id: "night", symbol: "chart.bar.xaxis", title: "Your night, explained",
                body: "Open the Sleep tab and tap the score ring. Every part of the night – time asleep, deep and REM sleep, heart rate dip, awakenings – is rated against your own typical range, with the reason next to it.",
                macBody: "Open Sleep and click the score ring to see every part of the night rated, with the reason.",
                goal: .isTrue(\.isNightOpen)
            ),
            TourStep(
                id: "check-in", symbol: "sun.max", title: "A 20-second check-in",
                body: "Rate a night and add tags like late caffeine, alcohol or stress (Sleep tab → a night → Your notes). Serena learns which of them change your sleep – the more you log, the clearer it gets.",
                macBody: "Rate a night and add tags – Serena learns which of them change your sleep.",
                goal: .increased(\.checkIns)
            ),
            TourStep(
                id: "insights", symbol: "sparkles", title: "What changes your sleep",
                body: "On the Sleep tab tap View insights. You see how each habit and tag moves your sleep score – only once there are enough nights with and without it to be sure.",
                macBody: "Open Insights to see how each habit and tag moves your sleep score.",
                goal: .isTrue(\.isInsightsOpen)
            ),
            TourStep(
                id: "recovery", symbol: "bolt.heart", title: "Ready for the day?",
                body: "The Recovery tab compares last night's heart rate variability, sleeping heart rate and breathing with your own baseline, and shows your energy curve for today – when you'll feel sharp and when the dip comes.",
                macBody: "Recovery compares last night's vitals with your baseline and shows today's energy curve.",
                goal: .isTrue(\.onRecovery)
            ),
            TourStep(
                id: "library", symbol: "headphones", title: "Wind down",
                body: "The Library has wind-down guides, calm sounds with a sleep timer, sleep programs and your routines. Ask any AI to write a program for you and import it.",
                macBody: "The Library has guides, sounds, programs and routines.",
                goal: .isTrue(\.onLibrary)
            ),
            TourStep(
                id: "everywhere", symbol: "applewatch", title: "Everywhere you are",
                body: "Your diary, routines and programs sync through your iCloud with your Apple Watch and iPad. Everything Serena reads from Apple Health stays on this iPhone. Widgets show tonight's bedtime; the watch rings, ticks habits and takes your check-in.",
                macBody: "Your diary syncs through iCloud; Health data stays on your iPhone.",
                goal: .none
            ),
        ]
    )
}
