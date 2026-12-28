import Foundation

/// 网盘令牌与收藏均保存在 Apple TV 本机沙盒（Keychain / UserDefaults），不经过任何自建服务器。
final class TokenStore {
    static let shared = TokenStore()
    private let service = "com.cloudmusictv.tokens"

    private init() {}

    func account(for provider: Provider) -> Account? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Account.self, from: data)
    }

    var accounts: [Account] {
        Provider.allCases.compactMap { account(for: $0) }
    }

    @discardableResult
    func save(_ account: Account) -> Bool {
        guard let data = try? JSONEncoder().encode(account) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.provider.rawValue
        ]
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return false
    }

    func remove(_ provider: Provider) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue
        ]
        _ = SecItemDelete(query as CFDictionary)
    }

    // MARK: - 收藏（完整曲目保存在本机 UserDefaults）

    private let favoritesKey = "cloudmusictv.favoriteTracks"
    private let defaults = UserDefaults.standard

    var favoriteTracks: [Track] {
        get {
            guard let data = defaults.data(forKey: favoritesKey) else { return [] }
            return (try? JSONDecoder().decode([Track].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: favoritesKey)
            }
        }
    }

    func isFavorite(_ id: String) -> Bool {
        favoriteTracks.contains { $0.id == id }
    }

    @discardableResult
    func toggleFavorite(_ track: Track) -> Bool {
        var list = favoriteTracks
        if let idx = list.firstIndex(where: { $0.id == track.id }) {
            list.remove(at: idx)
        } else {
            list.append(track)
        }
        favoriteTracks = list
        return list.contains { $0.id == track.id }
    }
}
