import Foundation
import Security

/// Keychain-backed store for the ModelScope hosted-inference API token.
///
/// The token is a server-side credential: it is written only when the owner
/// saves it from the connection wizard, and it is read only to authorize a
/// request to the reviewed ModelScope base URL. It is never logged, never
/// rendered in the UI, and never placed in a source literal.
///
/// A boolean `configured` is provided so views can show state without ever
/// materializing the token. Reading the Keychain can block on a macOS consent
/// prompt, so callers that only need to know *whether* a token exists should
/// prefer `configured` over `read()`.
enum ComputeCredentials {
    static let service = "ai-studio-compute"
    static let account = "modelscope-api-token"

    /// True when a non-empty token is stored. This does not return the token.
    static var configured: Bool {
        guard let token = read(), !token.isEmpty else { return false }
        return true
    }

    /// Read the stored token, or nil when nothing is stored. The value is
    /// returned trimmed; callers must not log or display it.
    static func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        let token = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (token?.isEmpty ?? true) ? nil : token
    }

    /// Save (or replace) the token. Empty input deletes instead of storing an
    /// empty secret. Returns true on success.
    @discardableResult
    static func save(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return delete() }

        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        // Replace any existing item so a re-save never duplicates.
        SecItemDelete(base as CFDictionary)

        var attributes = base
        attributes[kSecValueData as String] = Data(trimmed.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        return status == errSecSuccess
    }

    /// Remove the stored token. Returns true when no item remains.
    @discardableResult
    static func delete() -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}