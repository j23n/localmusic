import Foundation
import Security
import SyncKit

/// Keeps SyncKit's secrets in the Keychain. They never leave this device, not
/// in a backup either, and can be read after the first unlock, so that music
/// goes on playing while the device is locked.
struct KeychainSecretStore: SecretStore {
    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"
        }
    }

    /// Only tests use another one.
    var service = "com.j23n.localmusic.synckit"

    #if os(macOS)
    /// A Mac also has the older login keychain, which backups and a new Mac
    /// get a copy of. Only a build that isn't signed by a team uses it,
    /// because such a build may not use the other one.
    private static let usesDataProtection: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "keychain-access-groups" as CFString, nil) != nil
    }()
    #endif

    private func query(_ name: String) -> [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: name
        ]
        #if os(macOS)
        // The login keychain doesn't know the attributes of the other one.
        guard Self.usesDataProtection else { return query }
        query[kSecUseDataProtectionKeychain] = true
        #endif
        query[kSecAttrSynchronizable] = false
        return query
    }

    /// `nil` only when there is no such secret. SyncKit takes that as a sign
    /// that this device lost its keys, so everything else throws.
    func read(_ name: String) throws -> Data? {
        var query = query(name)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        return data
    }

    func write(_ name: String, _ data: Data) throws {
        var values: [CFString: Any] = [kSecValueData: data]
        if query(name)[kSecAttrSynchronizable] != nil {
            values[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
        var status = SecItemUpdate(query(name) as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(name).merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func remove(_ name: String) throws {
        let status = SecItemDelete(query(name) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
