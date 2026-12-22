import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

/// The interactive tour: Serena's real tabs on a throwaway practice store (six weeks of made-up nights),
/// with the coach card on top. Each step watches the practice page and ticks itself off once you've done
/// what it describes.
///
/// The practice page runs on its own `AppModel` (`isSandbox`): in-memory store and settings, no Health,
/// no alarms, no microphone, no network, no Thalia, no Hera. Meanwhile the host's menu commands act on it
/// (`AppModel.commandTarget`).
struct TourView: View {
    let steps: [TourStep<SerenaTourSnapshot>]
    /// The real app's model: it points its menu commands at the practice page meanwhile.
    let host: AppModel
    let onFinish: () -> Void

    @State private var sandbox: AppModel?

    var body: some View {
        Group {
            if let sandbox {
                TourPracticePage(steps: steps, startAt: host.launch.tourStep, onFinish: onFinish)
                    .environment(sandbox)
                    .modelContainer(sandbox.container)
                    .modifier(AppChrome(app: sandbox))
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.background)
            }
        }
        .onAppear {
            guard sandbox == nil else { return }
            let model = AppModel(container: Persistence.practiceStore(), mode: .demo, isSandbox: true)
            // The practice page's own saves (check-in, "Ins Bett") recompute its analysis. A sandbox
            // analysis has no Health source, so this never reads Apple Health.
            model.analysis.start()
            sandbox = model
            host.tourModel = model
        }
        .onDisappear { host.tourModel = nil }
    }
}

/// The four tabs of the practice model (Heute · Nächte · Routine · Wecker) with the coach. The snapshot is
/// rebuilt from the practice store, the open sheet and the shown tab after every change.
private struct TourPracticePage: View {
    let steps: [TourStep<SerenaTourSnapshot>]
    let startAt: String?
    let onFinish: () -> Void

    @Environment(AppModel.self) private var app
    /// The practice store's nights. A single condition keeps the predicate cheap for the type checker
    /// (as in `NightAccessory`); open and rated nights are filtered below.
    @Query(filter: #Predicate<Night> { $0.deletedAt == nil })
    private var nights: [Night]
    /// When the practice page opened: every seeded night already has a rating, so only ratings saved after
    /// this count as the tour's check-in.
    @State private var openedAt = Date()

    var body: some View {
        MainTabs()
            .tourCoach(steps: steps, snapshot: snapshot, startAt: startAt, onClose: onFinish)
    }

    private var snapshot: SerenaTourSnapshot {
        var snapshot = SerenaTourSnapshot()
        if let sheet = app.sheet {
            switch sheet {
            case .sleepNeed: snapshot.isNeedOpen = true
            case .eveningRoutine: snapshot.isEveningRoutineOpen = true
            case .nightDetail: snapshot.isNightOpen = true
            case .insights: snapshot.isInsightsOpen = true
            default: break
            }
        }
        // The Routine tab has the evening routine on top, so showing it counts as opening the routine.
        if app.tab == .library { snapshot.isEveningRoutineOpen = true }
        snapshot.isAlarmsOpen = app.tab == .alarms
        snapshot.onLibrary = app.tab == .library
        let now = app.now
        // Only a night that started in the last 18 hours and isn't over counts as open (as in the night
        // button).
        snapshot.nightStarted = nights.contains { night in
            guard night.wokeAt == nil, let start = night.inBedAt else { return false }
            return now.timeIntervalSince(start) < 18 * 3600
        }
        // Nights rated during the tour (check-in or "Deine Notizen" → the night editor): both set `modifiedAt`
        // on a confirmed save, so any rating saved here raises the count.
        let since = openedAt
        snapshot.checkIns = nights.filter { $0.quality > 0 && $0.modifiedAt > since }.count
        return snapshot
    }
}
