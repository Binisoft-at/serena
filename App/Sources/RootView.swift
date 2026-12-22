import SwiftUI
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
            Tab("Tonight", systemImage: "moon.stars", value: AppTab.tonight) {
                NavigationStack { TonightView() }
            }
            Tab("Sleep", systemImage: "bed.double", value: AppTab.sleep) {
                NavigationStack { SleepView() }
            }
            Tab("Recovery", systemImage: "bolt.heart", value: AppTab.recovery) {
                NavigationStack { RecoveryView() }
            }
            Tab("Library", systemImage: "headphones", value: AppTab.library) {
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
    @Query(filter: #Predicate<Night> { $0.deletedAt == nil && $0.wokeAt == nil && $0.inBedAt != nil },
           sort: \Night.modifiedAt, order: .reverse)
    private var openNights: [Night]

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
                Text(openNight == nil ? "Going to bed" : "I'm up")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.moon)
            .foregroundStyle(Color.black.opacity(0.85))
            .sensoryFeedback(.impact(weight: .light), trigger: openNights.count)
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
            return "In bed since \(SerenaFormat.clock(start, clock: .current))"
        }
        guard let tonight = app.analysis.brief.tonight, let wake = tonight.wakeAt else { return "No alarm" }
        return tonight.alarmOn ? "Alarm \(SerenaFormat.clock(wake, clock: .current))" : "Wake \(SerenaFormat.clock(wake, clock: .current)) · alarm off"
    }

    private var subtitle: String {
        if openNight != nil { return "Sleep well" }
        guard let lightsOut = app.analysis.brief.tonight?.lightsOutAt else { return "Tap to set your alarms" }
        return "Lights out \(SerenaFormat.clock(lightsOut, clock: .current))"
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
        case .logNap:
            NapEditorView()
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
        CreateSheet(title: "Add", options: options,
                    footnote: "Serena keeps your diary, routines and programs in your iCloud. Apple Health data stays on this iPhone.")
    }

    private var options: [CreateOption] {
        let open = app.store.openNight() != nil
        let latest = app.analysis.latest?.wakeDay ?? DayClock.current.day(Date())
        return [
            CreateOption(id: "bed", title: open ? "I'm up" : "Going to bed",
                         subtitle: open ? "End the night and check in" : "Start the night – Serena measures how long you take to fall asleep",
                         symbol: open ? "sun.max.fill" : "bed.double.fill", tint: Palette.moon, isFeatured: true) {
                app.sheet = nil
                if open { app.wakeUp() } else { app.goingToBed() }
            },
            CreateOption(id: "check-in", title: "Check in", subtitle: "Rate last night, add tags and a note",
                         symbol: "sun.horizon.fill", tint: Palette.temperature) {
                app.sheet = .checkIn(latest)
            },
            CreateOption(id: "night", title: "Log a night", subtitle: "Bedtime and wake-up by hand",
                         symbol: "moon.fill", tint: Palette.core) {
                app.sheet = .editNight(nil)
            },
            CreateOption(id: "nap", title: "Log a nap", subtitle: "Naps count toward the next night",
                         symbol: "powersleep", tint: Palette.rem) {
                app.sheet = .logNap
            },
            CreateOption(id: "routine", title: "New routine", subtitle: "A habit of your own, with steps",
                         symbol: "checklist", tint: Palette.good, isFeatured: false) {
                app.sheet = .routineEditor(nil)
            },
            CreateOption(id: "alarm", title: "Alarms", subtitle: "Wake times, smart wake, where it rings",
                         symbol: "alarm.fill", tint: Palette.awake, isFeatured: false) {
                app.sheet = .alarms
            },
            CreateOption(id: "ai", title: "Ask an AI for a program", subtitle: "Copy a prompt, paste the answer back",
                         symbol: "sparkles", tint: Palette.breath, isFeatured: false) {
                app.sheet = .aiPrompt
            },
            CreateOption(id: "import", title: "Import a file", subtitle: "Nights, programs, guides or settings (CSV)",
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
