import Foundation
import Security

/// The session cookie in the macOS Keychain (design §5, §13): generic
/// password item, never in the repository or logs. Every Sec* failure is
/// swallowed — a broken Keychain degrades to anonymous, delayed data rather
/// than a crash.
public final class KeychainCookieStore: CookieStoring, @unchecked Sendable {
    private let service = "SmallCapScanner"
    private let account = "tv-sessionid"

    public init() {}

    public func loadCookie() -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func saveCookie(_ value: String) {
        guard !value.isEmpty else {
            deleteCookie()
            return
        }
        let data = Data(value.utf8)
        var update = baseQuery()
        update[kSecValueData as String] = data

        let status = SecItemUpdate(baseQuery() as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            SecItemAdd(update as CFDictionary, nil)
        }
    }

    public func deleteCookie() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
