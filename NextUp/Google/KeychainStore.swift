import Foundation
import Security

struct TokenStore: Sendable {
    static let `default` = TokenStore(service: "com.mandrigin.NextUp.google-refresh-token")

    let service: String

    private func query(account: String? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        if let account { query[kSecAttrAccount as String] = account }
        return query
    }

    func accounts() -> [String] {
        var search = query()
        search[kSecReturnAttributes as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitAll
        var item: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let items = item as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
    }

    func refreshToken(for account: String) -> String? {
        var search = query(account: account)
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func setRefreshToken(_ token: String, for account: String) throws {
        let data = Data(token.utf8)
        let updateStatus = SecItemUpdate(query(account: account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw OAuthError.keychain(updateStatus) }
        var insert = query(account: account)
        insert[kSecValueData as String] = data
        let addStatus = SecItemAdd(insert as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw OAuthError.keychain(addStatus) }
    }

    func removeRefreshToken(for account: String) {
        SecItemDelete(query(account: account) as CFDictionary)
    }
}
