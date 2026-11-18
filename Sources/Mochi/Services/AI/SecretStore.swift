import Foundation
import Security

/// Somewhere to keep a secret. The app uses the Keychain; tests use memory.
protocol SecretStore: AnyObject, Sendable {
    /// The secret, or nil when there is none. Throws when it couldn't be
    /// read right now (the Keychain prompt was cancelled or denied), so the
    /// caller asks again later instead of concluding there is no secret.
    func read() throws -> String?
    /// Saves `value`, or deletes the secret when it is nil or blank.
    @discardableResult func write(_ value: String?) -> Bool
}

/// The Gemini key as a generic password in the login Keychain. Never in
/// `UserDefaults`, never logged.
final class KeychainSecretStore: SecretStore, @unchecked Sendable {
    let service: String
    let account: String

    init(service: String = (Bundle.main.bundleIdentifier ?? "mochi") + ".ai", account: String = "gemini-api-key") {
        self.service = service
        self.account = account
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    struct Unavailable: Error { let status: OSStatus }

    func read() throws -> String? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Unavailable(status: status) }
        guard let data = result as? Data, let text = String(data: data, encoding: .utf8),
              !text.isEmpty else { return nil }
        return text
    }

    @discardableResult
    func write(_ value: String?) -> Bool {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let data = Data(trimmed.utf8)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrLabel as String] = "Mochi Gemini API key"
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}
