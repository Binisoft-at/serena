import Foundation
import BinisoftKitCore
import SerenaCore
#if canImport(WidgetKit)
import WidgetKit
#endif

/// The brief for widgets and complications in the shared App Group: `<group>/Serena/brief.json`.
/// Only this small summary goes there – never the app's records or raw Health samples. The group is shared with
/// the sibling apps, so the file holds only what this device's glanceable surfaces show
/// (`SerenaBrief.forWidgets(on:)`: no score parts, source, device or score basis; on the watch no headline, on the
/// iPhone no wake time or basis), and it is excluded from backups like every Health-derived file.
enum WidgetBridge {
    nonisolated(unsafe) private static var lastPublished: SerenaBrief?

    static var folder: URL? {
        guard let group = AppIdentifiers.main.sharedAppGroup,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return root.appendingPathComponent(AppInfo.name, isDirectory: true)
    }

    /// Writes the brief, slimmed for this device's widgets or complications, and reloads them when that changed.
    static func publish(_ brief: SerenaBrief) {
        #if os(watchOS)
        let slim = brief.forWidgets(on: .watch)
        #else
        let slim = brief.forWidgets(on: .phone)
        #endif
        guard !slim.hasSameContent(as: lastPublished), let folder else { return }
        let file = SnapshotFile<SerenaBrief>(folder: folder, name: SerenaBrief.fileName)
        do {
            try file.write(slim)
            lastPublished = slim
            // The atomic write replaces the file, and with it the flag: set it after every write.
            excludeFromBackup(file.url)
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        } catch {
            AppLog.warning("Widget brief not written: \(error.localizedDescription)", category: "widgets")
        }
    }

    static func read() -> SerenaBrief? {
        guard let folder else { return nil }
        return SnapshotFile<SerenaBrief>(folder: folder, name: SerenaBrief.fileName).read()
    }

    /// Keeps the file out of iCloud and computer backups, read back from the file system (as
    /// `HeraDelivery.excludeFromBackup` does). A failure is logged; the widgets still get the file.
    private static func excludeFromBackup(_ url: URL) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = url
        do {
            try target.setResourceValues(values)
            var check = url
            check.removeAllCachedResourceValues()
            if try check.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true {
                AppLog.warning("Widget brief: backup exclusion doesn't read back as set", category: "widgets")
            }
        } catch {
            AppLog.warning("Widget brief: backup exclusion not set: \(error.localizedDescription)", category: "widgets")
        }
    }
}
