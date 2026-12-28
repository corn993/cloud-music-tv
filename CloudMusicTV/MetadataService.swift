import Foundation
import UIKit

/// 封面 / 歌词 API 配置（保存在 UserDefaults）
struct MetadataConfig: Codable {
    /// 内置网易云公开接口 / 自定义 URL 模板 / 关闭
    var preset: String = "netease"
    var lyricAPI: String = ""
    var coverAPI: String = ""
    var enabled: Bool = true
}

/// 通过可配置 API 补齐专辑封面与 LRC 歌词；本地同名 .lrc / cover 优先。
final class MetadataService {
    static let shared = MetadataService()
    private let session = URLSession(configuration: .default)
    private let ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
    private var lyricCache: [String: String] = [:]
    private var artCache: [String: UIImage] = [:]

    private init() {}

    // MARK: - 对外接口

    /// 获取歌词文本（本地没有 .lrc 时调用）
    func lyrics(for track: Track) async -> String? {
        let cfg = TokenStore.shared.metadataConfig
        guard cfg.enabled else { return nil }
        if let cached = lyricCache[track.id] { return cached }
        var text: String?
        switch cfg.preset {
        case "netease":
            if let id = await neteaseSongID(track) {
                text = await neteaseLyric(id)
            }
        case "custom":
            text = await customLyric(track, template: cfg.lyricAPI)
        default:
            return nil
        }
        if let text = text, !text.isEmpty { lyricCache[track.id] = text }
        return text
    }

    /// 获取封面图（本地缩略图 / cover.jpg 缺失时调用）
    func artwork(for track: Track) async -> UIImage? {
        let cfg = TokenStore.shared.metadataConfig
        guard cfg.enabled else { return nil }
        if let cached = artCache[track.id] { return cached }
        var image: UIImage?
        switch cfg.preset {
        case "netease":
            if let id = await neteaseSongID(track), let s = await neteaseCoverURL(id) {
                image = await loadImage(s)
            }
        case "custom":
            guard let urlString = fill(cfg.coverAPI, for: track), let url = URL(string: urlString) else { return nil }
            guard let (data, resp) = try? await session.data(for: request(url)),
                  (resp as? HTTPURLResponse)?.statusCode ?? 500 < 400 else { return nil }
            if let direct = UIImage(data: data) {
                image = direct
            } else if let obj = try? JSONSerialization.jsonObject(with: data),
                      let s = firstString(in: obj, keys: ["picUrl", "cover", "coverUrl", "artwork", "pic", "image", "url"],
                                          requiresHTTP: true) {
                image = await loadImage(s)
            }
        default:
            return nil
        }
        if let image = image { artCache[track.id] = image }
        return image
    }

    private func request(_ url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        return req
    }

    private func loadImage(_ urlString: String) async -> UIImage? {
        guard let url = URL(string: urlString) else { return nil }
        guard let (data, resp) = try? await session.data(for: request(url)),
              (resp as? HTTPURLResponse)?.statusCode ?? 500 < 400 else { return nil }
        return UIImage(data: data)
    }

    // MARK: - 内置网易云公开接口

    private func neteaseSongID(_ track: Track) async -> String? {
        let q = "\(track.title) \(track.artist)".trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return nil }
        let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        let url = URL(string: "https://music.163.com/api/search/get/web?s=\(encoded)&type=1&limit=1")!
        let obj = await requestJSON(url, referer: "https://music.163.com/")
        if let dict = obj as? [String: Any],
           let result = dict["result"] as? [String: Any],
           let songs = result["songs"] as? [[String: Any]],
           let first = songs.first, let id = first["id"] {
            return "\(id)"
        }
        return nil
    }

    private func neteaseLyric(_ songID: String) async -> String? {
        let url = URL(string: "https://music.163.com/api/song/lyric?id=\(songID)&lv=1&kv=1&tv=-1")!
        let obj = await requestJSON(url, referer: "https://music.163.com/")
        return firstString(in: obj, keys: ["lyric"], requiresLRC: true)
    }

    private func neteaseCoverURL(_ songID: String) async -> String? {
        let url = URL(string: "https://music.163.com/api/song/detail/?id=\(songID)&ids=[\(songID)]")!
        let obj = await requestJSON(url, referer: "https://music.163.com/")
        return firstString(in: obj, keys: ["picUrl"], requiresHTTP: true)
    }

    // MARK: - 自定义 URL 模板

    private func fill(_ template: String, for track: Track) -> String? {
        let t = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let query = "\(track.title) \(track.artist)".trimmingCharacters(in: .whitespaces)
        let reps: [String: String] = [
            "{title}": track.title,
            "{artist}": track.artist,
            "{album}": track.album,
            "{name}": track.name,
            "{query}": query
        ]
        var out = t
        for (key, value) in reps {
            let enc = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
            out = out.replacingOccurrences(of: key, with: enc)
        }
        return URL(string: out) != nil ? out : nil
    }

    private func customLyric(_ track: Track, template: String) async -> String? {
        guard let urlString = fill(template, for: track), let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode ?? 500 < 400 else { return nil }
        if let obj = try? JSONSerialization.jsonObject(with: data),
           let s = firstString(in: obj, keys: ["lyric", "lrc", "lyrics", "content", "text"], requiresLRC: true) {
            return s
        }
        let text = String(data: data, encoding: .utf8)
        return (text?.contains("[") == true) ? text : nil
    }

    // MARK: - 工具

    private func requestJSON(_ url: URL, referer: String) async -> Any? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode ?? 500 < 400 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// 按优先级查找字符串，可按需要限定为 LRC 文本或 http 图片链接
    private func firstString(in obj: Any, keys: [String],
                             requiresLRC: Bool = false, requiresHTTP: Bool = false) -> String? {
        for key in keys {
            if let s = findString(key, in: obj) {
                if requiresLRC && !s.contains("[") { continue }
                if requiresHTTP && !s.hasPrefix("http") { continue }
                return s
            }
        }
        return nil
    }

    /// 按 key 递归查找字符串（兼容网易云 lrc.lyric、album.picUrl、自定义 JSON 包装）
    private func findString(_ key: String, in obj: Any) -> String? {
        if let dict = obj as? [String: Any] {
            if let v = dict[key] {
                if let s = v as? String, !s.isEmpty { return s }
                if let n = v as? NSNumber { return n.stringValue }
            }
            for (_, v) in dict {
                if let found = findString(key, in: v) { return found }
            }
        } else if let arr = obj as? [Any] {
            for v in arr {
                if let found = findString(key, in: v) { return found }
            }
        }
        return nil
    }
}
