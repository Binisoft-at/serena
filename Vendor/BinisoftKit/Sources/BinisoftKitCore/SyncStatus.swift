import Foundation

// Plain-language sync status for Settings (from George's SyncMonitor and Theo's status text).
// The Apple side (BinisoftKit `SyncMonitor`) fills a `SyncState`; the wording lives here so it is
// the same in every app and testable on Linux.

/// Where this launch keeps its data, decided when the store is opened.
public enum StorageMode: Equatable, Sendable {
    /// Synced through the private database of this iCloud container.
    case iCloud(container: String)
    /// iCloud wasn't usable at launch (no entitlement, store error): data stays on this device.
    case local(reason: String?)
    /// Nothing could be opened: data is lost on quit.
    case memory(reason: String?)
    /// Screenshot / demo launch: sample data in memory, nothing saved, nothing synced.
    case demo

    public var title: String {
        switch self {
        case .iCloud: "Auf diesem Gerät + iCloud"
        case .local: "Nur auf diesem Gerät"
        case .memory: "Vorübergehend (nicht gespeichert)"
        case .demo: "Demodaten (nicht gespeichert)"
        }
    }

    public var isSynced: Bool {
        if case .iCloud = self { return true }
        return false
    }

    public var containerID: String? {
        if case .iCloud(let container) = self { return container }
        return nil
    }
}

/// The iCloud account as CloudKit reports it.
public enum ICloudAccount: String, Equatable, Sendable {
    case unknown, available, noAccount, restricted, temporarilyUnavailable, couldNotDetermine

    public var title: String {
        switch self {
        case .unknown: "Wird geprüft …"
        case .available: "Angemeldet"
        case .noAccount: "Nicht angemeldet"
        case .restricted: "Eingeschränkt"
        case .temporarilyUnavailable: "Vorübergehend nicht verfügbar"
        case .couldNotDetermine: "Unbekannt"
        }
    }
}

/// What a sync event did. CloudKit mirroring imports and exports separately: imports can keep
/// working while every export fails (iCloud full, a field missing in Production).
public enum SyncEventKind: String, Equatable, Sendable {
    case setup, `import`, export
}

public struct SyncState: Equatable, Sendable {
    public var mode: StorageMode
    public var account: ICloudAccount
    public var isSyncing: Bool
    /// The last time a sync finished with nothing failing.
    public var lastSync: Date?
    /// The error Settings shows: the export's first (nothing this device writes reaches the
    /// others), then set-up, then import. Kept in step by `record`.
    public var lastError: String?
    /// The errors of each kind, each cleared only by a successful event of the same kind.
    public var setupError: String?
    public var importError: String?
    public var exportError: String?

    public init(mode: StorageMode, account: ICloudAccount = .unknown, isSyncing: Bool = false,
                lastSync: Date? = nil, lastError: String? = nil) {
        self.mode = mode
        self.account = account
        self.isSyncing = isSyncing
        self.lastSync = lastSync
        self.lastError = lastError
    }

    /// The end of a sync event. `kind` nil (apps on CKSyncEngine that don't tell): a success
    /// clears every error. A failure without an error text changes nothing.
    public mutating func record(_ kind: SyncEventKind?, finished: Date, succeeded: Bool, error: String? = nil) {
        isSyncing = false
        if succeeded {
            switch kind {
            case .setup?: setupError = nil
            case .import?: importError = nil
            case .export?: exportError = nil
            case nil: setupError = nil; importError = nil; exportError = nil
            }
        } else if let error {
            switch kind {
            case .import?: importError = error
            case .export?: exportError = error
            case .setup?, nil: setupError = error
            }
        }
        lastError = exportError ?? setupError ?? importError
        if succeeded, kind != .setup, lastError == nil { lastSync = finished }
    }

    /// Green dot in Settings.
    public var isHealthy: Bool {
        mode.isSynced && lastError == nil && account != .noAccount && account != .restricted
            && account != .temporarilyUnavailable
    }

    /// One line for Settings, e.g. "An · synchronisiert vor 5 Minuten".
    /// - Parameter relative: formats `lastSync` ("vor 5 Minuten"); BinisoftKit passes the system style.
    public func summary(relative: (Date) -> String) -> String {
        switch mode {
        case .memory: return "Aus – Daten können nicht gespeichert werden"
        case .demo: return "Aus – Demodaten"
        case .local: return "Aus – nur dieses Gerät"
        case .iCloud:
            if account == .noAccount { return "Aus – melde dich bei iCloud an" }
            if account == .restricted { return "Aus – iCloud ist eingeschränkt" }
            if account == .temporarilyUnavailable { return "iCloud braucht deine Hilfe – öffne Einstellungen → dein Name" }
            if let exportError {
                return SyncErrorText.isStorageFull(exportError) ? "Kein Upload – iCloud-Speicher voll" : "Kein Upload"
            }
            if lastError != nil { return "Synchronisiert nicht" }
            if isSyncing { return "Synchronisiert …" }
            if let lastSync { return "An · synchronisiert \(relative(lastSync))" }
            return "An"
        }
    }
}

/// Turns CloudKit / Core Data errors into sentences people understand, with the fix (German, Serena's copy).
public enum SyncErrorText {
    /// The error (raw or from `describe`) says the iCloud storage is full.
    public static func isStorageFull(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return lowered.contains("quota") || lowered.contains("storage is full") || lowered.contains("speicher ist voll")
    }

    public static func describe(_ raw: String, appName: String) -> String {
        let lowered = raw.lowercased()
        if lowered.contains("schema") || lowered.contains("cannot create or modify field")
            || lowered.contains("did not find record type") || lowered.contains("unknown item") {
            return "iCloud kennt die Datentypen von \(appName) noch nicht (das CloudKit-Schema ist noch nicht in Production). Deine Daten sind auf diesem Gerät sicher und werden synchronisiert, sobald das erledigt ist."
        }
        if lowered.contains("quota") { return "Dein iCloud-Speicher ist voll. \(appName) synchronisiert wieder, sobald Platz frei ist." }
        if lowered.contains("not authenticated") || lowered.contains("no account") || lowered.contains("notauthenticated") {
            return "Melde dich in den Einstellungen bei iCloud an, um zu synchronisieren."
        }
        if lowered.contains("network") || lowered.contains("offline") || lowered.contains("internet") {
            return "Keine Internetverbindung – \(appName) synchronisiert, sobald du wieder online bist."
        }
        if lowered.contains("zone") && lowered.contains("not found") {
            return "iCloud richtet gerade den Speicher für \(appName) ein. Das erledigt sich beim nächsten Sync von selbst."
        }
        return raw
    }
}
