import Foundation
import Observation
import Security
import UIKit
import BinisoftKit

/// The connection for „An Claude senden“, shared by all Binisoft apps: one private repository and the person's
/// fine-grained token for it, entered once in any app. In the shared keychain group (service
/// `at.binisoft.test-notes`, account `github`, synced through iCloud Keychain, readable after the first unlock), as
/// JSON `{"repository":"…","token":"…"}`; never in the app or a repository. Removing it disconnects every app.
enum FeedbackKeychain {
    struct Connection: Codable, Equatable, Sendable {
        var repository: String
        var token: String
    }

    private static let service = "at.binisoft.test-notes"
    private static let account = "github"

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account,
         kSecAttrSynchronizable as String: kSecAttrSynchronizableAny]
    }

    static var connection: Connection? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
              let connection = try? JSONDecoder().decode(Connection.self, from: data),
              !connection.repository.isEmpty, !connection.token.isEmpty else { return nil }
        return connection
    }

    /// Stores the connection for all apps, or removes it with nil. Returns whether it worked.
    @discardableResult
    static func set(_ connection: Connection?) -> Bool {
        SecItemDelete(base as CFDictionary)
        guard let connection, let data = try? JSONEncoder().encode(connection) else { return true }
        var add: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                  kSecAttrService as String: service,
                                  kSecAttrAccount as String: account,
                                  kSecAttrSynchronizable as String: true,
                                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
                                  kSecValueData as String: data]
        if let group = SecureStore.sharedGroup {
            var shared = add
            shared[kSecAttrAccessGroup as String] = group
            let status = SecItemAdd(shared as CFDictionary, nil)
            if status == errSecSuccess { return true }
            // The build doesn't have the group after all: keep it for this app alone.
            guard status == errSecMissingEntitlement else { return false }
        }
        add[kSecAttrAccessGroup as String] = nil
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

/// „An Claude senden“ for the test notes: the setup (repository and token) and sending the notes that haven't been
/// sent yet with their pictures and, if wanted, the log (`FeedbackGitHub`). Notes stay in the list, marked as
/// sent, until the person clears them.
@MainActor
@Observable
final class FeedbackSender {
    private(set) var repository: String
    private(set) var hasToken: Bool
    private(set) var isSending = false
    /// The last result, for the screen: „Gesendet um 18:05 …“ or why it didn't work.
    private(set) var status: String?
    private(set) var failed = false

    init() {
        let connection = FeedbackKeychain.connection
        repository = connection?.repository ?? ""
        hasToken = connection != nil
    }

    var isSetUp: Bool { !repository.isEmpty && hasToken }

    /// Another Binisoft app may have set up or removed the shared connection since.
    func reload() {
        let connection = FeedbackKeychain.connection
        repository = connection?.repository ?? ""
        hasToken = connection != nil
    }

    /// Checks the repository and the token against GitHub (the inbox must exist), then keeps both. Returns the
    /// error text, or nil when it worked.
    func setUp(repository text: String, token: String) async -> String? {
        guard let repository = FeedbackGitHub.repository(from: text) else {
            return FeedbackSendError.badRepository.errorDescription
        }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (FeedbackKeychain.connection?.token ?? "") : token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return "Bitte den Schlüssel (Token) eintragen." }
        do {
            _ = try await FeedbackGitHub(repository: repository, token: token).inbox()
        } catch {
            AppLog.notice("Test notes: setup not checked (\(Self.kind(error)))", category: "feedback")
            return error.localizedDescription
        }
        guard FeedbackKeychain.set(.init(repository: repository, token: token)) else {
            return "Der Schlüssel ließ sich nicht im Schlüsselbund sichern."
        }
        self.repository = repository
        hasToken = true
        status = nil
        AppLog.info("Test notes: sending to GitHub set up", category: "feedback")
        return nil
    }

    /// Removes the connection – for all Binisoft apps, as they share it.
    func removeSetup() {
        FeedbackKeychain.set(nil)
        repository = ""
        hasToken = false
        status = nil
    }

    /// Sends every note not sent yet. Keeps running for a short while if the app goes to the background.
    func send(store: FeedbackStore, withLog: Bool) async {
        guard !isSending else { return }
        reload()
        guard isSetUp, let token = FeedbackKeychain.connection?.token else {
            report(FeedbackSendError.notSetUp.errorDescription ?? "", failed: true)
            return
        }
        let unsent = store.entries.filter { $0.sentAt == nil }
        guard !unsent.isEmpty else {
            report("Alle Notizen sind schon gesendet.", failed: false)
            return
        }
        isSending = true
        status = nil
        let background = UIApplication.shared.beginBackgroundTask(withName: "Test notes") {}
        defer {
            isSending = false
            if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
        }
        let header = ["App: Serena \(AppVersion.main.display)",
                      "Gerät: \(UIDevice.current.systemName) \(UIDevice.current.systemVersion) · \(PlatformInfo.model)"]
        let log = withLog
            ? AppLog.shared.export(minimum: .debug).components(separatedBy: "\n").suffix(FeedbackPDF.logLines)
                .joined(separator: "\n")
            : nil
        let packet = FeedbackPacket.make(entries: unsent, image: { store.imageData($0) }, header: header, log: log,
                                         now: Date(), timeZone: .current)
        do {
            try await FeedbackGitHub(repository: repository, token: token).send(packet)
            let now = Date()
            store.markSent(Set(unsent.map(\.id)), at: now)
            let pictures = packet.pictureCount > 0 ? ", \(FeedbackPacket.pictures(packet.pictureCount))" : ""
            report("Gesendet um \(Self.time(now)): \(FeedbackPacket.notes(packet.noteCount))\(pictures). Claude hat sie jetzt im Chat.",
                   failed: false)
            AppLog.info("Test notes sent (\(packet.noteCount) notes, \(packet.pictureCount) pictures)", category: "feedback")
        } catch {
            report(error.localizedDescription, failed: true)
            AppLog.warning("Test notes not sent (\(Self.kind(error)))", category: "feedback")
        }
    }

    private func report(_ text: String, failed: Bool) {
        status = text
        self.failed = failed
    }

    /// The error's kind for the log, never the token or the repository.
    private static func kind(_ error: Error) -> String {
        guard let error = error as? FeedbackSendError else { return "other" }
        return switch error {
        case .notSetUp: "not set up"
        case .badRepository: "bad repository"
        case .unauthorized: "401"
        case .forbidden: "403"
        case .notFound: "404"
        case .noInbox: "no inbox"
        case .notPrivate: "not private"
        case .tooLarge: "413"
        case .network: "network"
        case .http(let status, _): "\(status)"
        case .unexpected: "unexpected"
        }
    }

    private static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_AT")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
