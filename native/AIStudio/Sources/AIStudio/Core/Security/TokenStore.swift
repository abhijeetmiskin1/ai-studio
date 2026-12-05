import Foundation
import Security

/// Stores the studio bearer token in memory and macOS Keychain.
/// The source of truth remains the 0600 token file written by the backend;
/// Keychain writes only occur when the token actually changes, avoiding IPC
/// overhead on every API request.
enum TokenStore {
    private static let service = "ai-studio-native"
    private static let account = "api-token"
    private static let lock = NSLock()
    private nonisolated(unsafe) static var cachedToken: String?
    private nonisolated(unsafe) static var lastSavedKeychainToken: String?

    private static var tokenFile: URL {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let primary = home.appendingPathComponent("AppData/Ai studio/candidate/config/api_token")
        if FileManager.default.fileExists(atPath: primary.path) { return primary }
        return home.appendingPathComponent("AI-Studio/config/api_token")
    }

    static func token() -> String? {
        lock.lock()
        if let cached = cachedToken, !cached.isEmpty {
            lock.unlock()
            return cached
        }
        lock.unlock()

        if let fromFile = readFile(), !fromFile.isEmpty {
            updateCache(fromFile)
            return fromFile
        }
        if let stored = readKeychain(), !stored.isEmpty {
            lock.lock()
            cachedToken = stored
            lastSavedKeychainToken = stored
            lock.unlock()
            return stored
        }
        return nil
    }

    @discardableResult
    static func refreshFromFile() -> String? {
        guard let fromFile = readFile(), !fromFile.isEmpty else { return nil }
        updateCache(fromFile)
        return fromFile
    }

    private static func updateCache(_ value: String) {
        lock.lock()
        cachedToken = value
        let shouldWriteKeychain = (lastSavedKeychainToken != value)
        if shouldWriteKeychain { lastSavedKeychainToken = value }
        lock.unlock()
        if shouldWriteKeychain { save(stored: value) }
    }

    private static func readFile() -> String? {
        guard let data = try? Data(contentsOf: tokenFile) else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func readKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func save(stored: String) {
        let data = Data(stored.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }
}
