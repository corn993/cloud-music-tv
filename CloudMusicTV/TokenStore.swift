import Foundation

/// 网盘令牌与收藏均保存在 Apple TV 本机沙盒（Keychain / UserDefaults），不经过任何自建服务器。
final class TokenStore {
    static let shared = TokenStore()
    private let service = "com.cloudmusictv.tokens"

    private init() {
        // 清理旧版阿里云盘遗留凭据、目录与收藏（v0.2 起仅支持百度网盘）
        let legacyQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "aliyun"
        ]
        _ = SecItemDelete(legacyQuery as CFDictionary)
        if defaults.data(forKey: foldersKey) != nil {
            musicFolders = musicFolders.filter { $0.provider.rawValue != "aliyun" }
        }
        if defaults.data(forKey: favoritesKey) != nil {
            favoriteTracks = favoriteTracks.filter { $0.provider.rawValue != "aliyun" }
        }
    }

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

    // MARK: - 音乐目录（用户添加后只扫描这些目录）

    private let foldersKey = "cloudmusictv.musicFolders"
    private let defaults = UserDefaults.standard

    var musicFolders: [MusicFolder] {
        get {
            guard let data = defaults.data(forKey: foldersKey) else { return [] }
            return (try? JSONDecoder().decode([MusicFolder].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: foldersKey)
            }
        }
    }

    func musicFolders(for provider: Provider) -> [MusicFolder] {
        musicFolders.filter { $0.provider == provider }
    }

    @discardableResult
    func addMusicFolder(_ folder: MusicFolder) -> Bool {
        var list = musicFolders
        guard !list.contains(where: { $0.id == folder.id }) else { return false }
        list.append(folder)
        musicFolders = list
        return true
    }

    func removeMusicFolder(_ folder: MusicFolder) {
        musicFolders.removeAll { $0.id == folder.id }
    }

    // MARK: - 封面 / 歌词 API 配置

    private let metadataKey = "cloudmusictv.metadataConfig"

    var metadataConfig: MetadataConfig {
        get {
            guard let data = defaults.data(forKey: metadataKey) else { return MetadataConfig() }
            return (try? JSONDecoder().decode(MetadataConfig.self, from: data)) ?? MetadataConfig()
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: metadataKey)
            }
        }
    }

    // MARK: - 收藏（完整曲目保存在本机 UserDefaults）

    private let favoritesKey = "cloudmusictv.favoriteTracks"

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
