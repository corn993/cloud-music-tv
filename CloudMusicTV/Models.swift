import Foundation

enum Provider: String, Codable, CaseIterable, Identifiable {
    case baidu = "baidu"
    case aliyun = "aliyun"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .baidu: return "百度网盘"
        case .aliyun: return "阿里云盘"
        }
    }

    var appHint: String {
        switch self {
        case .baidu: return "百度网盘 App 或百度 App"
        case .aliyun: return "阿里云盘 App"
        }
    }
}

struct Account: Codable, Identifiable {
    let provider: Provider
    /// 百度：登录 Cookie（BDUSS/STOKEN...）；阿里云盘：网页 refreshToken
    var refreshToken: String
    /// 阿里云盘 accessToken；百度留空
    var accessToken: String
    var driveID: String?
    var updatedAt: Date

    var id: String { provider.rawValue }
}

/// 用户手动添加的音乐目录（百度保存目录路径，阿里云盘保存 file_id）
struct MusicFolder: Codable, Identifiable, Hashable {
    let id: String
    let provider: Provider
    let name: String
    /// 百度：完整目录路径，如「/我的资源/音乐」；阿里云盘：展示路径
    let path: String
    /// 百度：目录路径；阿里云盘：parent_file_id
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
            parentID: provider == .baidu ? itemID : "",
            path: provider == .baidu ? itemID : path,
            thumbnail: nil
        )
    }
}

struct CloudItem: Identifiable, Codable, Hashable {
    let id: String          // 百度 fs_id 或阿里云 file_id
    let name: String
    let isDir: Bool
    let size: Int64
    let provider: Provider
    let parentID: String    // 百度 dir 或阿里云 parent_file_id
    let path: String        // 百度完整路径 / 阿里云展示路径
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

    static func from(_ item: CloudItem, album: String = "") -> Track {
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
            artworkURL: item.thumbnail
        )
    }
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
