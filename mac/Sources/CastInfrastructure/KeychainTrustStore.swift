import CastDomain
import Foundation
import Security

/// A Keychain call failed with a status other than "not found".
public struct KeychainError: Error, Equatable, Sendable {
    public let status: OSStatus
}

/// The sender's pairing tokens (docs/protocol.md §2.4: `receiverId → token`) as generic passwords
/// in the login Keychain: one item per receiver, `service` names the app, `account` the receiver.
/// The item's data is the token's UTF-8 bytes.
public struct KeychainTrustStore: TrustStore {
    public static let defaultService = "dev.tvcast.pairing"

    private let service: String

    public init(service: String = KeychainTrustStore.defaultService) {
        self.service = service
    }

    public func pairingToken(forReceiver receiverId: String) -> String? {
        var query = itemQuery(receiverId)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public func save(pairingToken token: String, forReceiver receiverId: String) throws {
        let value = [kSecValueData as String: Data(token.utf8)]
        let updateStatus = SecItemUpdate(itemQuery(receiverId) as CFDictionary, value as CFDictionary)
        guard updateStatus == errSecItemNotFound else { return try check(updateStatus) }
        let addQuery = itemQuery(receiverId).merging(value) { _, new in new }
        try check(SecItemAdd(addQuery as CFDictionary, nil))
    }

    public func removeToken(forReceiver receiverId: String) throws {
        let status = SecItemDelete(itemQuery(receiverId) as CFDictionary)
        guard status != errSecItemNotFound else { return }
        try check(status)
    }

    private func itemQuery(_ receiverId: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: receiverId,
        ]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}
