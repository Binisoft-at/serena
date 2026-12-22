import Foundation
import BinisoftKitCore
import SerenaCore
#if canImport(WidgetKit)
import WidgetKit
#endif

/// The brief for widgets and complications in the shared App Group: `<group>/Serena/brief.json`.
/// Only this small summary goes there – never the app's records or raw Health samples.
enum WidgetBridge {
    nonisolated(unsafe) private static var lastPublished: SerenaBrief?

    static var folder: URL? {
        guard let group = AppIdentifiers.main.sharedAppGroup,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return root.appendingPathComponent(AppInfo.name, isDirectory: true)
    }

    /// Writes the brief and reloads the widgets when something changed.
    static func publish(_ brief: SerenaBrief) {
        guard !brief.hasSameContent(as: lastPublished), let folder else { return }
        do {
            try SnapshotFile<SerenaBrief>(folder: folder, name: SerenaBrief.fileName).write(brief)
            lastPublished = brief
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
}
