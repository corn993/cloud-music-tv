import Foundation

enum Provider: String, Codable, CaseIterable, Identifiable {
    case baidu = "baidu"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .baidu: return "百度网盘"
        }
    }

    var appHint: String {
        switch self {
        case .baidu: return "百度网盘 App 或百度 App"
        }
    }
}

struct Account: Codable, Identifiable {
    let provider: Provider
    /// 百度开放平台 refresh_token
    var refreshToken: String
    /// 百度开放平台 access_token
    var accessToken: String
    var driveID: String?
    var updatedAt: Date

    var id: String { provider.rawValue }
}

/// 用户手动添加的音乐目录（保存百度网盘完整目录路径）
struct MusicFolder: Codable, Identifiable, Hashable {
    let id: String
    let provider: Provider
    let name: String
    /// 完整目录路径，如「/我的资源/音乐」
    let path: String
    /// 目录路径（与 path 相同）
    let itemID: String

    init(provider: Provider, name: String, path: String, itemID: String) {
        self.provider = provider
        self.name = name
        self.path = path
        self.itemID = itemID
        self.id = "\(provider.rawValue):\(itemID)"
    }

    var cloudItem: CloudItem {
        CloudItem(
            id: itemID, name: name, isDir: true, size: 0,
            provider: provider,
            parentID: itemID,
            path: itemID,
            thumbnail: nil
        )
    }
}

struct CloudItem: Identifiable, Codable, Hashable {
    let id: String          // 百度 fs_id
    let name: String
    let isDir: Bool
    let size: Int64
    let provider: Provider
    let parentID: String    // 百度父目录路径
    let path: String        // 百度完整路径
    let thumbnail: String?

    var lowercaseExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    var isAudio: Bool {
        AudioEngine.supportedExtensions.contains(lowercaseExtension)
    }
}

struct Track: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let title: String
    let artist: String
    let album: String
    let size: Int64
    let provider: Provider
    let item: CloudItem
    var artworkURL: String?
    /// 同目录同名 .lrc 歌词文件的 fs_id
    var lyricFSID: String?

    static func from(_ item: CloudItem, album: String = "", lyricFSID: String? = nil) -> Track {
        let base = (item.name as NSString).deletingPathExtension
        var artist = ""
        var title = base
        let parts = base.components(separatedBy: " - ")
        if parts.count >= 2 {
            artist = parts[0].trimmingCharacters(in: .whitespaces)
            title = Array(parts.dropFirst()).joined(separator: " - ").trimmingCharacters(in: .whitespaces)
        }
        return Track(
            id: item.id,
            name: item.name,
            title: title.isEmpty ? item.name : title,
            artist: artist,
            album: album.isEmpty ? (item.path as NSString).deletingLastPathComponent : album,
            size: item.size,
            provider: item.provider,
            item: item,
            artworkURL: item.thumbnail,
            lyricFSID: lyricFSID
        )
    }
}

struct LyricLine: Identifiable, Hashable {
    let id = UUID()
    let time: Double
    let text: String
}

enum LibraryError: LocalizedError {
    case notLoggedIn(Provider)
    case badResponse(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notLoggedIn(let p): return "尚未登录 \(p.title)，请先在「设置」中扫码登录"
        case .badResponse(let s): return "网盘返回异常：\(s)"
        case .network(let s): return "网络请求失败：\(s)"
        }
    }
}
