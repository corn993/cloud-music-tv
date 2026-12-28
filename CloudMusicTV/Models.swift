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

    var renewAPI: String {
        switch self {
        case .baidu: return "https://api.oplist.org/baiduyun/renewapi"
        case .aliyun: return "https://api.oplist.org/alicloud/renewapi"
        }
    }

    var driverTag: String {
        switch self {
        case .baidu: return "baiduyun_go"
        case .aliyun: return "alicloud_qr"
        }
    }

    var tokenToolURL: String { "https://api.oplist.org/" }
}

struct Account: Codable, Identifiable {
    let provider: Provider
    var refreshToken: String
    var accessToken: String
    var driveID: String?
    var updatedAt: Date

    var id: String { provider.rawValue }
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
        case .notLoggedIn(let p): return "尚未登录 \(p.title)，请先在「设置」中完成授权"
        case .badResponse(let s): return "网盘返回异常：\(s)"
        case .network(let s): return "网络请求失败：\(s)"
        }
    }
}
