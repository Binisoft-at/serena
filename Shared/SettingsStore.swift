import Foundation
import Observation
import BinisoftKitCore
import SerenaCore

/// Serena's settings (`SerenaSettings`), synced through iCloud key-value storage between iPhone, iPad and
/// Apple Watch, with a local copy in UserDefaults for the first launch and when iCloud is off. When two
/// devices changed them, the newer `modifiedAt` wins.
///
/// Demo launches, previews and the tour keep settings in memory only (`isEphemeral`).
@MainActor
@Observable
final class SettingsStore {
    static let shared = SettingsStore(ephemeral: LaunchOptions.current.isDemo)

    /// The current settings. Change them with `update(_:)` so they are saved and synced.
    private(set) var value: SerenaSettings
    let isEphemeral: Bool

    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let cloud = NSUbiquitousKeyValueStore.default

    init(ephemeral: Bool, initial: SerenaSettings? = nil) {
        isEphemeral = ephemeral
        if ephemeral {
            value = initial ?? SerenaSettings()
            return
        }
        let local = SerenaSettings.decoded(UserDefaults.standard.data(forKey: SerenaSettings.storageKey))
        let remote = SerenaSettings.decoded(NSUbiquitousKeyValueStore.default.data(forKey: SerenaSettings.storageKey))
        value = Self.newer(local, remote) ?? initial ?? SerenaSettings()
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.pullFromCloud() }
        }
        cloud.synchronize()
    }

    /// Changes, saves and syncs the settings.
    func update(_ change: (inout SerenaSettings) -> Void) {
        var next = value
        change(&next)
        guard next != value else { return }
        next.modifiedAt = Date()
        value = next
        save()
        NotificationCenter.default.post(name: .serenaSettingsChanged, object: nil)
    }

    /// Replaces the settings with ones received from the other device (watch ↔ phone), if they are newer.
    func adopt(_ incoming: SerenaSettings) {
        guard incoming.modifiedAt > value.modifiedAt else { return }
        value = incoming
        save()
        NotificationCenter.default.post(name: .serenaSettingsChanged, object: nil)
    }

    private func save() {
        guard !isEphemeral else { return }
        let data = value.encoded()
        defaults.set(data, forKey: SerenaSettings.storageKey)
        cloud.set(data, forKey: SerenaSettings.storageKey)
        cloud.synchronize()
    }

    private func pullFromCloud() {
        guard let remote = SerenaSettings.decoded(cloud.data(forKey: SerenaSettings.storageKey)),
              remote.modifiedAt > value.modifiedAt else { return }
        AppLog.info("Settings updated from iCloud", category: "settings")
        value = remote
        defaults.set(remote.encoded(), forKey: SerenaSettings.storageKey)
        NotificationCenter.default.post(name: .serenaSettingsChanged, object: nil)
    }

    private static func newer(_ a: SerenaSettings?, _ b: SerenaSettings?) -> SerenaSettings? {
        switch (a, b) {
        case let (a?, b?): return a.modifiedAt >= b.modifiedAt ? a : b
        case let (a?, nil): return a
        case let (nil, b?): return b
        default: return nil
        }
    }
}

extension Notification.Name {
    /// Settings changed on this device or arrived from another one.
    static let serenaSettingsChanged = Notification.Name("at.binisoft.serena.settingsChanged")
    /// Serena's own records changed (a save on this device) – analysis, widgets, watch and Thalia follow.
    static let serenaDataChanged = Notification.Name("at.binisoft.serena.dataChanged")
}
