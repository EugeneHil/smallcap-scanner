import Foundation
import Security

/// The session cookie in the macOS Keychain (design §5, §13): generic
/// password item, never in the repository or logs. No Sec* failure is
/// thrown — a broken Keychain degrades to anonymous, delayed data rather
/// than a crash — but the last one is kept in `lastError` so the settings
/// window can say why the cookie is not in use.
public final class KeychainCookieStore: CookieStoring, @unchecked Sendable {
    private let service = "SmallCapScanner"
    private let account = "tv-sessionid"

    /// Access to the item is tied to the app's code signature. An ad-hoc
    /// signature changes on every rebuild, so the Keychain asks for
    /// permission on each read and refuses when nothing can answer the prompt.
    private let lock = NSLock()
    private var storedError: String?

    public init() {}

    public var lastError: String? {
        lock.lock(); defer { lock.unlock() }
        return storedError
    }

    public func loadCookie() -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            record(status == errSecItemNotFound ? nil : status)
            return nil
        }
        record(nil)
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
            record(SecItemAdd(update as CFDictionary, nil))
        } else {
            record(status)
        }
    }

    public func deleteCookie() {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        record(status == errSecItemNotFound ? nil : status)
    }

    /// `nil` means success. The status code is shown as is: SecCopyErrorMessageString
    /// would reveal nothing the number does not, and keeps the text localised
    /// by the OS at display time.
    private func record(_ status: OSStatus?) {
        lock.lock(); defer { lock.unlock() }
        storedError = status.map { locf("Keychain error %d", Int($0)) }
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
