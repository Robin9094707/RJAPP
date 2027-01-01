import Foundation
import Security
import UIKit

/// The sign-in in the iCloud Keychain, so that RJ Love knows its owner again after it was deleted and installed anew.
/// Apple encrypts it from end to end. It holds the session, never the password. Everybody has only what lies in the own Apple Account.
enum CloudLogin {
    struct Kept: Codable, Equatable, Identifiable {
        var server: String, username: String, token: String
        /// The server sends notifications only to the device that signed in, so its name has to come back as well.
        var device: String
        /// "iPhone" or "iPad". An iPad never takes over the iPhone by itself.
        var model: String
        var id: String { server + "|" + username }
    }
    private static let service = "de.rj.love.login"
    /// Signed out on purpose: then nobody is signed in again without being asked.
    static let outKey = "rjlove.signed-out"
    private static func query(_ account: String? = nil) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrSynchronizable as String: kCFBooleanTrue as Any]
        if let account { query[kSecAttrAccount as String] = account }
        return query
    }
    static func all() -> [Kept] {
        var search = query(); search[kSecReturnData as String] = true; search[kSecMatchLimit as String] = kSecMatchLimitAll
        var found: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &found) == errSecSuccess, let list = found as? [Data] else { return [] }
        return list.compactMap { try? JSONDecoder().decode(Kept.self, from: $0) }.sorted { $0.id < $1.id }
    }
    /// Gives back whether it is safely there.
    @discardableResult static func keep(_ kept: Kept) -> Bool {
        let known = all(); if known.contains(kept), known.filter({ same($0.username, kept.username) }).count == 1 { return true }
        guard let data = try? JSONEncoder().encode(kept) else { return false }
        // After a new user name or a new server address the old entry would offer an account that no longer exists, and two of them never sign in by themselves.
        defer { if all().contains(kept) { for old in known where old.id != kept.id && (old.token == kept.token || same(old.username, kept.username)) { remove(old.id) } } }
        let status = SecItemUpdate(query(kept.id) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var fresh = query(kept.id); fresh[kSecValueData as String] = data; fresh[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(fresh as CFDictionary, nil) == errSecSuccess
    }
    private static func same(_ one: String, _ two: String) -> Bool { one.caseInsensitiveCompare(two) == .orderedSame }
    /// Signing out means this account, whatever address it was reached under.
    static func forget(_ username: String) { for old in all() where same(old.username, username) { remove(old.id) } }
    static func remove(_ id: String) { SecItemDelete(query(id) as CFDictionary) }
    /// Exactly one sign-in, from the same kind of device, and nobody signed out on purpose.
    @MainActor static var automatic: Kept? {
        guard !UserDefaults.standard.bool(forKey: outKey) else { return nil }
        let list = all(); return list.count == 1 && list[0].model == UIDevice.current.model ? list[0] : nil
    }
}
