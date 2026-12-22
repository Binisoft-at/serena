import Foundation
import Security

/// Secrets in the Keychain – for now only the optional ElevenLabs API key for the voice guides.
///
/// The key is a synchronizable generic password, so it reaches the person's other devices through the
/// iCloud Keychain. It never goes into `SerenaSettings`, SwiftData, the App Group or the app log.
///
/// Access group: the contract asks for the shared Binisoft group (`$(AppIdentifierPrefix)at.binisoft.shared`,
/// already in the entitlements). Code can only learn it from Info.plist: when the key `SharedKeychainGroup`
/// is there (`$(SHARED_KEYCHAIN_GROUP)`), new items go into that group; without it (today) they go into the
/// app's default group. Reading and deleting search every group the app may use, so both work either way.
enum SecureStore {
    /// Info.plist key with the shared keychain access group (optional).
    static let sharedGroupInfoKey = "SharedKeychainGroup"

    private static let elevenLabsService = "at.binisoft.elevenlabs"
    private static let elevenLabsAccount = "api-key"

    /// The ElevenLabs API key, or nil when none is stored.
    static var elevenLabsKey: String? {
        var query = baseQuery(service: elevenLabsService, account: elevenLabsAccount)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Stores the key (trimmed), or removes it with nil or an empty text. Returns whether it worked.
    @discardableResult
    static func setElevenLabsKey(_ key: String?) -> Bool {
        let base = baseQuery(service: elevenLabsService, account: elevenLabsAccount)
        SecItemDelete(base as CFDictionary)
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return true }
        var add = base
        add[kSecAttrSynchronizable as String] = true
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        add[kSecValueData as String] = Data(key.utf8)
        if let group = sharedGroup {
            var shared = add
            shared[kSecAttrAccessGroup as String] = group
            let status = SecItemAdd(shared as CFDictionary, nil)
            if status == errSecSuccess { return true }
            // The build doesn't have the group after all: fall back to the app's own group.
            guard status == errSecMissingEntitlement else { return false }
        }
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// The shared access group from Info.plist; nil when missing or unresolved ("$(…)").
    static var sharedGroup: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: sharedGroupInfoKey) as? String else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains("$(") else { return nil }
        return text
    }

    /// Matches synced and device-only copies in any access group the app has.
    private static func baseQuery(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
        ]
    }
}
