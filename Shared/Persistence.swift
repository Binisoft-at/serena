import Foundation
import SwiftData
import BinisoftKit

/// Opens Serena's store (rules in BinisoftKit `ModelStore`): Serena's own records sync through
/// `.private(APP_CLOUDKIT_CONTAINER)`; everything read from Apple Health or recorded with the microphone
/// stays in a device-only configuration (`cloudKitDatabase: .none`, App Store guideline 5.1.3(ii)).
/// `-Demo` launches get sample data in memory; the tour gets its own practice store.
enum Persistence {
    /// Synced: only what you enter or import in Serena.
    static let models: [any PersistentModel.Type] = [
        Night.self, Routine.self, HabitLog.self, Program.self, Guide.self, CoachNote.self,
    ]
    /// Never synced: Apple Health cache and night recordings.
    static let deviceOnlyModels: [any PersistentModel.Type] = [HealthDay.self, NightRecording.self]

    #if DEBUG
    static let isDebugBuild = true
    #else
    static let isDebugBuild = false
    #endif

    @MainActor
    static func open() -> ModelStore.Opened {
        ModelStore.open(
            name: AppInfo.name,
            models: models,
            deviceOnlyModels: deviceOnlyModels,
            initializeCloudKitSchema: isDebugBuild,
            seedDemo: DemoData.seed
        )
    }

    /// The tour's practice store: in memory, seeded, never synced, gone when the tour closes.
    @MainActor
    static func practiceStore() -> ModelContainer {
        ModelStore.inMemory(name: "\(AppInfo.name)Tour", models: models + deviceOnlyModels, seed: DemoData.seedPractice)
    }
}
