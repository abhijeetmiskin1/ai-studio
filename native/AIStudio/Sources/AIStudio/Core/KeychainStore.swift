import Foundation
import Security

/// Phase B — Native macOS Keychain Credential Store for AI Studio Plugins.
///
/// Stores API keys, tokens, and service secrets strictly in the macOS Keychain
/// (`kSecClassGenericPassword`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`).
/// Never writes plaintext secrets to SQLite, UserDefaults, plugin manifests, or logs.
enum PluginKeychainError: LocalizedError, Equatable {
    case emptySecret
    case osStatus(OSStatus)
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .emptySecret:
            return "Credential value cannot be empty."
        case .encodingFailed:
            return "Failed to encode credential value."
        case .osStatus(let status):
            let msg = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
            return "Keychain error: \(msg)"
        }
    }
}

struct PluginCredentialMeta: Identifiable, Codable, Equatable {
    let pluginID: String
    let envKey: String
    let displayLabel: String
    let storedInKeychain: Bool

    var id: String { "\(pluginID):\(envKey)" }
}

final class PluginKeychainStore: Sendable {
    static let shared = PluginKeychainStore()
    static let defaultService = "com.aistudio.plugins.credentials"

    let service: String

    init(service: String = PluginKeychainStore.defaultService) {
        self.service = service
    }

    func accountKey(pluginID: String, envKey: String) -> String {
        "\(pluginID):\(envKey)"
    }

    func save(pluginID: String, envKey: String, secret: String) throws {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PluginKeychainError.emptySecret }
        guard let data = trimmed.data(using: .utf8) else { throw PluginKeychainError.encodingFailed }

        let account = accountKey(pluginID: pluginID, envKey: envKey)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw PluginKeychainError.osStatus(addStatus)
            }
            return
        }
        throw PluginKeychainError.osStatus(updateStatus)
    }

    func retrieve(requestingPluginID: String, targetPluginID: String, envKey: String) -> String? {
        guard requestingPluginID == targetPluginID else { return nil }
        let account = accountKey(pluginID: targetPluginID, envKey: envKey)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func exists(pluginID: String, envKey: String) -> Bool {
        let account = accountKey(pluginID: pluginID, envKey: envKey)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    func delete(pluginID: String, envKey: String) throws {
        let account = accountKey(pluginID: pluginID, envKey: envKey)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw PluginKeychainError.osStatus(status)
        }
    }

    /// Redact common API key and bearer token patterns before displaying in UI or logs.
    static func redactSecrets(_ input: String) -> String {
        let patterns = [
            "Bearer\\s+[A-Za-z0-9._~+/=-]{8,}",
            "\\bsk-[A-Za-z0-9_-]{16,}\\b",
            "\\bghp_[A-Za-z0-9]{20,}\\b",
            "\\bgithub_pat_[A-Za-z0-9_]{20,}\\b",
            "\\bhf_[A-Za-z0-9]{16,}\\b",
            "\\bBSA[A-Za-z0-9_-]{16,}\\b",
            "\\bAIza[0-9A-Za-z_-]{20,}\\b",
        ]
        var out = input
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(out.startIndex..<out.endIndex, in: out)
                out = regex.stringByReplacingMatches(in: out, options: [], range: range, withTemplate: "[REDACTED]")
            }
        }
        return out
    }
}
