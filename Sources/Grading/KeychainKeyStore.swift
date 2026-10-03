public import Domain
import Foundation
import Security

/// Keeps the API key in the Keychain, on this device only (it is never synced or backed up).
public struct KeychainKeyStore: APIKeyStore {
    private let service: String
    private let account = "anthropic-api-key"

    public init(service: String = "com.mdm.Cards.anthropic") {
        self.service = service
    }

    public func load() throws -> String? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &item) {
        case errSecSuccess: return (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
        case errSecItemNotFound: return nil
        case let status: throw AppError.storage("Keychain read failed (\(status))")
        }
    }

    /// Replaces the saved key in place, so a failed write never loses the key that was already there.
    public func save(_ key: String) throws {
        let value = Data(key.utf8)
        var status = SecItemUpdate(identity as CFDictionary, [kSecValueData as String: value] as CFDictionary)
        if status == errSecItemNotFound {
            var item = identity
            item[kSecValueData as String] = value
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AppError.storage("Keychain write failed (\(status))") }
    }

    public func delete() throws {
        let status = SecItemDelete(identity as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AppError.storage("Keychain delete failed (\(status))")
        }
    }

    private var identity: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
