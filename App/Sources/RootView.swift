import SwiftUI
import TipKit
import SwiftData
import BinisoftKit
import SerenaCore

/// Tab bar (a sidebar on iPad) with the night button as the bottom accessory.
/// Wecker is a tab (the only place where alarms change; a morning's editor is a sheet there); Abendroutine and
/// Schlafnotiz are sheets (`AppSheet`).
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        MainTabs()
            .modifier(AppChrome(app: app))
            .modifier(TourPresenter(app: app))
            .onOpenURL { url in app.open(url) }
            .task {
                app.startServices()
                // The test notes' floating button (TestFlight builds; never in demo launches).
                FeedbackCenter.shared.screen = { [app] in app.feedbackScreen }
                FeedbackCenter.shared.install()
                // The tour opens by itself once after install (and as "What's new" after updates).
                try? await Task.sleep(for: .milliseconds(900))
                app.offerTourIfNeeded()
            }
    }
}

/// The four tabs – Heute · Nächte · Routine · Wecker – with the night accessory (also the tour's practice
/// page). Each tab brings its settings gear on the leading side; „+“ is on Heute only.
struct MainTabs: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            Tab("Heute", systemImage: "moon.stars", value: AppTab.tonight) {
                NavigationStack { TonightView() }
            }
            Tab("Nächte", systemImage: "bed.double", value: AppTab.sleep) {
                NavigationStack { SleepView() }
            }
            Tab("Routine", systemImage: "moon.haze", value: AppTab.library) {
                NavigationStack { LibraryView() }
            }
            Tab("Wecker", systemImage: "alarm", value: AppTab.alarms) {
                NavigationStack { AlarmsView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .minimizingTabBar()
        .tabViewBottomAccessory {
            NightAccessory()
        }
        .tint(Palette.accent)
    }
}

/// The bottom accessory: the next alarm (tap: the Wecker tab) and the night button, one tap from anywhere.
/// It sits in the tab bar, so its text stops growing at the largest non-accessibility size (like the tab
/// bar's own labels); Heute shows the same times and „Ins Bett“ in full size.
struct NightAccessory: View {
    @Environment(AppModel.self) private var app
    // A single condition keeps the predicate cheap for the type checker; the rest is filtered below.
    @Query(filter: #Predicate<Night> { $0.wokeAt == nil }, sort: \Night.modifiedAt, order: .reverse)
    private var unfinishedNights: [Night]

    init() {}

    private var openNights: [Night] {
        unfinishedNights.filter { $0.deletedAt == nil && $0.inBedAt != nil }
    }

    var body: some View {
        let isOpen = openNight != nil
        HStack(spacing: Spacing.item) {
            Button {
                app.showAlarms()
            } label: {
                HStack(spacing: Spacing.item) {
                    Image(systemName: isOpen ? "moon.zzz.fill" : "alarm")
                        .foregroundStyle(Palette.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.textPrimary)
                            .monospacedDigit()
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: Spacing.touch)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet den Wecker")
            .accessibilityShowsLargeContentViewer {
                Label(title, systemImage: isOpen ? "moon.zzz.fill" : "alarm")
            }
            Button {
                if isOpen { app.wakeUp() } else { app.goingToBed() }
            } label: {
                Text(isOpen ? "Ich bin wach" : "Ins Bett")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .foregroundStyle(Palette.actionForeground)
                    .background(Palette.actionFill, in: .capsule)
                    .frame(minWidth: Spacing.touch, minHeight: Spacing.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityShowsLargeContentViewer()
            .sensoryFeedback(.impact(weight: .light), trigger: openNights.count)
            .popoverTip(SerenaTips.NightButtonTip())
        }
        .padding(.horizontal, 16)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Only a night that started in the last 18 hours counts as open.
    private var openNight: Night? {
        let now = app.now
        return openNights.first { night in
            guard let start = night.inBedAt else { return false }
            return now.timeIntervalSince(start) < 18 * 3600
        }
    }

    private var title: String {
        if let start = openNight?.inBedAt {
            return "Im Bett seit \(SerenaFormat.clock(start, clock: .current))"
        }
        guard let tonight = app.analysis.brief.tonight, let wake = tonight.wakeAt else { return "Kein Wecker" }
        return tonight.alarmOn ? "Wecker \(SerenaFormat.clock(wake, clock: .current))" : "Aufwachen \(SerenaFormat.clock(wake, clock: .current)) · Wecker aus"
    }

    private var subtitle: String {
        if openNight != nil { return "Schlaf gut" }
        guard let lightsOut = app.analysis.brief.tonight?.lightsOutAt else { return "Tippe, um den Wecker zu stellen" }
        return "Licht aus \(SerenaFormat.clock(lightsOut, clock: .current))"
    }
}

/// The sheets any screen can open, toasts and undo. Shared by the window and the tour's practice page.
struct AppChrome: ViewModifier {
    @Bindable var app: AppModel

    func body(content: Content) -> some View {
        content
            // A sheet that waited for one with input (`AppModel.present`) opens once that one is gone.
            .sheet(item: $app.sheet, onDismiss: { app.presentPending() }) { sheet in
                SheetContent(sheet: sheet)
                    .environment(app)
                    .appearanceFromSettings()
            }
            .toasts(app.toasts)
            .undoableChanges(in: app.container.mainContext)
    }
}

/// Every sheet view brings its own NavigationStack and its Done / Cancel button.
private struct SheetContent: View {
    let sheet: AppSheet

    var body: some View {
        switch sheet {
        case .create:
            SerenaCreateSheet()
        case .settings:
            SettingsView()
        case .eveningRoutine:
            EveningRoutineView()
        case .sleepNote(let day):
            SleepNoteView(wakeDay: day)
        case .checkIn(let day):
            CheckInView(wakeDay: day)
        case .editNight(let day):
            NightEditorView(wakeDay: day)
        case .nightDetail(let day):
            NightDetailView(wakeDay: day)
        case .trend(let metric, let day):
            TrendDetailView(metric: metric, wakeDay: day)
        case .insights:
            InsightsView()
        case .sleepNeed(let day):
            SleepNeedView(wakeDay: day)
        case .importData:
            ImportView()
        case .aiPrompt:
            AIPromptView()
        case .routineEditor(let id):
            RoutineEditorView(routineID: id)
        case .connectHealth:
            ConnectHealthView()
        case .alarmMorning(let day):
            AlarmsMorningEditor(wakeDay: day)
        case .report(let range):
            ReportView(range: range)
        }
    }
}

/// The + sheet: everything you can add, in one place.
struct SerenaCreateSheet: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        CreateSheet(title: "Neu", options: options,
                    footnote: "Serena speichert dein Schlaftagebuch, deine Routinen und Programme in deiner iCloud. Daten aus Apple Health bleiben auf deinen Geräten.")
    }

    private var options: [CreateOption] {
        let open = app.store.openNight(now: app.now) != nil
        let lastNight = app.lastNightWakeDay()
        let latest = lastNight ?? DayClock.current.day(app.now)
        var list = [
            CreateOption(id: "bed", title: open ? "Ich bin wach" : "Ins Bett",
                         subtitle: open ? "Nacht beenden, dann Morgen-Check-in" : "Nacht starten – Serena misst, wie lange du zum Einschlafen brauchst",
                         symbol: open ? "sun.max.fill" : "bed.double.fill", tint: Palette.accent, isFeatured: true) {
                app.sheet = nil
                if open { app.wakeUp() } else { app.goingToBed() }
            },
        ]
        if let lastNight {
            list.append(
                CreateOption(id: "note", title: "Schlafnotiz", subtitle: "Eine Notiz und Tags zur letzten Nacht",
                             symbol: "square.and.pencil", tint: Palette.accent, isFeatured: true) {
                    app.addSleepNote(wakeDay: lastNight)
                }
            )
        }
        list += [
            CreateOption(id: "check-in", title: "Morgen-Check-in", subtitle: "Letzte Nacht bewerten, Tags und Notiz hinzufügen",
                         symbol: "sun.horizon.fill", tint: Palette.accent) {
                app.sheet = .checkIn(latest)
            },
            CreateOption(id: "night", title: "Nacht eintragen", subtitle: "Schlafens- und Aufwachzeit von Hand",
                         symbol: "moon.fill", tint: Palette.accent) {
                app.sheet = .editNight(nil)
            },
            CreateOption(id: "evening-routine", title: "Abendroutine", subtitle: "Schritte für deinen Abend, eine ruhige Anleitung und Klänge",
                         symbol: "moon.haze", tint: Palette.accent, isFeatured: false) {
                app.openEveningRoutine()
            },
            CreateOption(id: "routine", title: "Neue Routine", subtitle: "Eine eigene Gewohnheit mit Schritten",
                         symbol: "checklist", tint: Palette.accent, isFeatured: false) {
                app.sheet = .routineEditor(nil)
            },
            CreateOption(id: "alarm", title: "Wecker", subtitle: "Weckzeiten, Smartes Wecken, wo er klingelt",
                         symbol: "alarm", tint: Palette.accent, isFeatured: false) {
                app.showAlarms()
            },
            CreateOption(id: "ai", title: "Programm mit einer KI erstellen", subtitle: "Prompt kopieren, Antwort wieder einfügen",
                         symbol: "sparkles", tint: Palette.accent, isFeatured: false) {
                app.sheet = .aiPrompt
            },
            CreateOption(id: "import", title: "Datei importieren", subtitle: "Nächte, Programme, Anleitungen oder Einstellungen (CSV)",
                         symbol: "square.and.arrow.down", tint: Palette.accent, isFeatured: false) {
                app.sheet = .importData
            },
        ]
        return list
    }
}

/// Full screen on iPhone and iPad.
struct TourPresenter: ViewModifier {
    @Bindable var app: AppModel

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $app.tour) { request in
            TourView(steps: request.steps, host: app) { app.finishTour() }
                .appearanceFromSettings()
        }
    }
}
