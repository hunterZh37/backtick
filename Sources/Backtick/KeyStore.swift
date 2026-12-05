import Foundation
import Security

/// The Anthropic API key: ANTHROPIC_API_KEY from the environment wins, else the login Keychain.
enum KeyStore {
    private static let service = "dev.hunter.backtick"
    private static let account = "anthropic"

    private static let lock = NSLock()
    private static var cached: String??

    /// Cached after the first read, so the Keychain is not hit on the main thread per capture.
    static var apiKey: String? {
        if let hit = lock.withLock({ cached }) { return hit }
        let value = readKey() // outside the lock: a Keychain prompt must not block other callers
        lock.withLock { if cached == nil { cached = .some(value) } }
        return value
    }

    /// Call once at launch, off the main thread.
    static func warmUp() { _ = apiKey }

    private static func readKey() -> String? {
        if let env = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !env.isEmpty { return env }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    static func save(_ key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        let del = SecItemDelete(base as CFDictionary)
        if del != errSecSuccess && del != errSecItemNotFound { log.error("keychain delete failed: \(del)") }
        lock.withLock { cached = .some(key.isEmpty ? nil : key) }
        guard !key.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(key.utf8)
        let status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess { log.error("keychain save failed: \(status)") }
    }
}
