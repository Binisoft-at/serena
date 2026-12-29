import Foundation
import Observation
import Security
import UIKit
import BinisoftKit

/// The person's GitHub token for „An Claude senden“: in this device's keychain only (not synced, not in backups'
/// plain data), never in the app or the repository.
enum FeedbackKeychain {
    private static let service = "at.binisoft.serena.testnotes"
    private static let account = "github-token"

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static var token: String? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
              let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return text
    }

    /// Stores the token, or removes it with nil or an empty text. Returns whether it worked.
    @discardableResult
    static func setToken(_ token: String?) -> Bool {
        SecItemDelete(base as CFDictionary)
        guard let token = token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else { return true }
        var add = base
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        add[kSecValueData as String] = Data(token.utf8)
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

/// „An Claude senden“ for the test notes: the setup (repository and token) and sending the notes that haven't been
/// sent yet with their pictures and, if wanted, the log (`FeedbackGitHub`). Notes stay in the list, marked as
/// sent, until the person clears them.
@MainActor
@Observable
final class FeedbackSender {
    static let repositoryKey = "serena.feedback.repository"

    private(set) var repository: String
    private(set) var hasToken: Bool
    private(set) var isSending = false
    /// The last result, for the screen: „Gesendet um 18:05 …“ or why it didn't work.
    private(set) var status: String?
    private(set) var failed = false

    init() {
        repository = UserDefaults.standard.string(forKey: Self.repositoryKey) ?? ""
        hasToken = FeedbackKeychain.token != nil
    }

    var isSetUp: Bool { !repository.isEmpty && hasToken }

    /// Checks the repository and the token against GitHub (the inbox must exist), then keeps both. Returns the
    /// error text, or nil when it worked.
    func setUp(repository text: String, token: String) async -> String? {
        guard let repository = FeedbackGitHub.repository(from: text) else {
            return FeedbackSendError.badRepository.errorDescription
        }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (FeedbackKeychain.token ?? "") : token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return "Bitte den Schlüssel (Token) eintragen." }
        do {
            _ = try await FeedbackGitHub(repository: repository, token: token).inbox()
        } catch {
            AppLog.notice("Test notes: setup not checked (\(Self.kind(error)))", category: "feedback")
            return error.localizedDescription
        }
        guard FeedbackKeychain.setToken(token) else { return "Der Schlüssel ließ sich nicht im Schlüsselbund sichern." }
        self.repository = repository
        UserDefaults.standard.set(repository, forKey: Self.repositoryKey)
        hasToken = true
        status = nil
        AppLog.info("Test notes: sending to GitHub set up", category: "feedback")
        return nil
    }

    func removeSetup() {
        FeedbackKeychain.setToken(nil)
        UserDefaults.standard.removeObject(forKey: Self.repositoryKey)
        repository = ""
        hasToken = false
        status = nil
    }

    /// Sends every note not sent yet. Keeps running for a short while if the app goes to the background.
    func send(store: FeedbackStore, withLog: Bool) async {
        guard !isSending else { return }
        guard isSetUp, let token = FeedbackKeychain.token else {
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
