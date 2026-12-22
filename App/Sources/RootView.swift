import SwiftUI
import TipKit
import SwiftData
import BinisoftKit
import SerenaCore

/// Tab bar (a sidebar on iPad) with the night button as the bottom accessory.
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        MainTabs()
            .modifier(AppChrome(app: app))
            .modifier(TourPresenter(app: app))
            .onOpenURL { url in app.open(url) }
            .task {
                app.startServices()
                // The tour opens by itself once after install (and as "What's new" after updates).
                try? await Task.sleep(for: .milliseconds(900))
                app.offerTourIfNeeded()
            }
    }
}

/// The four tabs with the night accessory (also the tour's practice page).
struct MainTabs: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            Tab("Heute Nacht", systemImage: "moon.stars", value: AppTab.tonight) {
                NavigationStack { TonightView() }
            }
            Tab("Schlaf", systemImage: "bed.double", value: AppTab.sleep) {
                NavigationStack { SleepView() }
            }
            Tab("Erholung", systemImage: "bolt.heart", value: AppTab.recovery) {
                NavigationStack { RecoveryView() }
            }
            Tab("Bibliothek", systemImage: "headphones", value: AppTab.library) {
                NavigationStack { LibraryView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .minimizingTabBar()
        .tabViewBottomAccessory {
            NightAccessory()
        }
        .tint(Palette.moon)
    }
}

/// The bottom accessory: the night button and the next alarm, one tap from anywhere.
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
        HStack(spacing: 12) {
            Image(systemName: openNight == nil ? "alarm" : "moon.zzz.fill")
                .foregroundStyle(Palette.moon)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                if openNight == nil { app.goingToBed() } else { app.wakeUp() }
            } label: {
                Text(openNight == nil ? "Ins Bett" : "Ich bin wach")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.moon)
            .foregroundStyle(Color.black.opacity(0.85))
            .sensoryFeedback(.impact(weight: .light), trigger: openNights.count)
            .popoverTip(SerenaTips.NightButtonTip())
        }
        .padding(.horizontal, 16)
        .contentShape(.rect)
        .onTapGesture { app.sheet = .alarms }
    }

    /// Only a night that started in the last 18 hours counts as open.
    private var openNight: Night? {
        openNights.first { night in
            guard let start = night.inBedAt else { return false }
            return Date().timeIntervalSince(start) < 18 * 3600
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
            .sheet(item: $app.sheet) { sheet in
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
        case .alarms:
            AlarmsView()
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
        }
    }
}

/// The + sheet: everything you can add, in one place.
struct SerenaCreateSheet: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        CreateSheet(title: "Neu", options: options,
                    footnote: "Serena speichert dein Schlaftagebuch, deine Routinen und Programme in deiner iCloud. Daten aus Apple Health bleiben auf diesem iPhone.")
    }

    private var options: [CreateOption] {
        let open = app.store.openNight() != nil
        let latest = app.analysis.latest?.wakeDay ?? DayClock.current.day(Date())
        return [
            CreateOption(id: "bed", title: open ? "Ich bin wach" : "Ins Bett",
                         subtitle: open ? "Nacht beenden, dann Morgen-Check-in" : "Nacht starten – Serena misst, wie lange du zum Einschlafen brauchst",
                         symbol: open ? "sun.max.fill" : "bed.double.fill", tint: Palette.moon, isFeatured: true) {
                app.sheet = nil
                if open { app.wakeUp() } else { app.goingToBed() }
            },
            CreateOption(id: "check-in", title: "Morgen-Check-in", subtitle: "Letzte Nacht bewerten, Tags und Notiz hinzufügen",
                         symbol: "sun.horizon.fill", tint: Palette.temperature) {
                app.sheet = .checkIn(latest)
            },
            CreateOption(id: "night", title: "Nacht eintragen", subtitle: "Schlafens- und Aufwachzeit von Hand",
                         symbol: "moon.fill", tint: Palette.core) {
                app.sheet = .editNight(nil)
            },
            CreateOption(id: "routine", title: "Neue Routine", subtitle: "Eine eigene Gewohnheit mit Schritten",
                         symbol: "checklist", tint: Palette.good, isFeatured: false) {
                app.sheet = .routineEditor(nil)
            },
            CreateOption(id: "alarm", title: "Wecker", subtitle: "Weckzeiten, Smartes Wecken, wo er klingelt",
                         symbol: "alarm.fill", tint: Palette.awake, isFeatured: false) {
                app.sheet = .alarms
            },
            CreateOption(id: "ai", title: "Programm mit einer KI erstellen", subtitle: "Prompt kopieren, Antwort wieder einfügen",
                         symbol: "sparkles", tint: Palette.breath, isFeatured: false) {
                app.sheet = .aiPrompt
            },
            CreateOption(id: "import", title: "Datei importieren", subtitle: "Nächte, Programme, Anleitungen oder Einstellungen (CSV)",
                         symbol: "square.and.arrow.down", tint: Palette.oxygen, isFeatured: false) {
                app.sheet = .importData
            },
        ]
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
