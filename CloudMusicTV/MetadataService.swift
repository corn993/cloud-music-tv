import Foundation
import UIKit

/// 封面 / 歌词 API 配置（保存在 UserDefaults）
struct MetadataConfig: Codable {
    /// 内置网易云公开接口 / 自定义 URL 模板 / 关闭
    var preset: String = "netease"
    var lyricAPI: String = ""
    var coverAPI: String = ""
    var enabled: Bool = true
    /// 歌词/封面可独立选择来源；nil 表示沿用 preset（兼容旧配置）
    var lyricSource: String? = nil
    var coverSource: String? = nil

    var effectiveLyricSource: String { lyricSource ?? preset }
    var effectiveCoverSource: String { coverSource ?? preset }
    var isEnabled: Bool { enabled || effectiveLyricSource != "off" || effectiveCoverSource != "off" }
}

/// 通过可配置 API 补齐专辑封面与 LRC 歌词；本地同名 .lrc / cover 优先。
final class MetadataService {
    static let shared = MetadataService()
    private let session = URLSession(configuration: .default)
    private let ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
    private var lyricCache: [String: String] = [:]
    private var artCache: [String: UIImage] = [:]
    private var songCache: [String: SongMatch] = [:]

    /// 网易云歌曲匹配结果（含高分辨率专辑封面）
    private struct SongMatch {
        let id: String
        let title: String
        let artist: String
        let album: String
        let coverURL: String?
    }

    private init() {}

    /// 临时覆盖歌词来源（「更换歌词」用），切歌后自动复位
    var lyricSourceOverride: String?

    func clearLyricCache(for trackID: String) {
        lyricCache.removeValue(forKey: trackID)
    }

    func effectiveLyricSource(for cfg: MetadataConfig) -> String {
        lyricSourceOverride ?? cfg.effectiveLyricSource
    }

    /// API 配置变更后清空缓存，下一首立即生效
    func clearCache() {
        lyricCache.removeAll()
        artCache.removeAll()
        songCache.removeAll()
    }

    // MARK: - 对外接口

    /// 获取歌词文本（本地没有 .lrc 时调用）
    func lyrics(for track: Track) async -> String? {
        let cfg = TokenStore.shared.metadataConfig
        guard cfg.isEnabled else { return nil }
        if let cached = lyricCache[track.id] { return cached }
        var text: String?
        switch effectiveLyricSource(for: cfg) {
        case "netease":
            if let match = await matchSong(track), let id = Int(match.id) {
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
        guard cfg.isEnabled else { return nil }
        if let cached = artCache[track.id] { return cached }
        var image: UIImage?
        switch cfg.effectiveCoverSource {
        case "netease":
            if let match = await matchSong(track), let urlString = match.coverURL {
                image = await loadImage(urlString)
                // cloudsearch 偶尔返回失效链接，用 detail 接口再补一次
                if image == nil, let detailCover = await neteaseDetailCover(match.id) {
                    image = await loadImage(detailCover)
                }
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
        req.timeoutInterval = 7
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        return req
    }

    func loadImage(_ urlString: String) async -> UIImage? {
        guard let url = URL(string: urlString) else { return nil }
        guard let (data, resp) = try? await session.data(for: request(url)),
              (resp as? HTTPURLResponse)?.statusCode ?? 500 < 400 else { return nil }
        return UIImage(data: data)
    }

    // MARK: - 内置网易云公开接口（已实测可用）

    /// 先按「歌名 歌手」搜索并按 歌名/歌手/专辑 精确评分挑最佳匹配；
    /// 优先 cloudsearch/pc（直接返回 al.picUrl），失败再退回 search/get/web + song/detail。
    private func matchSong(_ track: Track) async -> SongMatch? {
        let key = "\(track.id)|\(track.title)|\(track.artist)|\(track.album)"
        if let cached = songCache[key] { return cached }

        let queries = [track.title + " " + track.artist, track.title].filter {
            !$0.trimmingCharacters(in: .whitespaces).isEmpty
        }
        var all: [SongMatch] = []
        for q in queries {
            let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
            // 1) cloudsearch/pc：单请求即可拿到 al.picUrl（专辑封面，非歌手占位图）
            if let url = URL(string: "https://music.163.com/api/cloudsearch/pc?s=\(encoded)&type=1&limit=5"),
               let obj = await requestJSON(url, referer: "https://music.163.com/"),
               let songs = cloudSongs(obj) {
                all.append(contentsOf: songs)
            }
            // 2) 旧版 search/get/web
            if all.isEmpty,
               let url = URL(string: "https://music.163.com/api/search/get/web?s=\(encoded)&type=1&limit=5"),
               let obj = await requestJSON(url, referer: "https://music.163.com/"),
               let songs = webSongs(obj) {
                all.append(contentsOf: songs)
            }
            // 命中候选即停止，避免为同一首歌串行发第二轮搜索，加快封面显示
            if !all.isEmpty { break }
        }
        guard let best = pickBest(all, for: track) else { return nil }
        // 旧接口没有封面，走 song/detail 明确取 album.picUrl
        var match = best
        if match.coverURL == nil, let detailCover = await neteaseDetailCover(match.id) {
            match = SongMatch(id: match.id, title: match.title, artist: match.artist,
                              album: match.album, coverURL: detailCover)
        }
        songCache[key] = match
        return match
    }

    private func cloudSongs(_ obj: Any?) -> [SongMatch]? {
        guard let dict = obj as? [String: Any],
              let result = dict["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else { return nil }
        var out: [SongMatch] = []
        for s in songs {
            guard let id = s["id"] else { continue }
            let album = s["al"] as? [String: Any]
            let artists = (s["ar"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            out.append(SongMatch(
                id: "\(id)",
                title: s["name"] as? String ?? "",
                artist: artists.joined(separator: " / "),
                album: album?["name"] as? String ?? "",
                coverURL: normalizeCoverURL(album?["picUrl"] as? String)
            ))
        }
        return out.isEmpty ? nil : out
    }

    private func webSongs(_ obj: Any?) -> [SongMatch]? {
        guard let dict = obj as? [String: Any],
              let result = dict["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else { return nil }
        var out: [SongMatch] = []
        for s in songs {
            guard let id = s["id"] else { continue }
            let album = s["album"] as? [String: Any]
            let artists = (s["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            out.append(SongMatch(
                id: "\(id)",
                title: s["name"] as? String ?? "",
                artist: artists.joined(separator: " / "),
                album: album?["name"] as? String ?? "",
                // search/get/web 的 album.picUrl 常为空；不在这里用 artists[].picUrl（那是歌手默认占位图）
                coverURL: normalizeCoverURL(album?["picUrl"] as? String)
            ))
        }
        return out.isEmpty ? nil : out
    }

    /// 按 歌名 / 歌手 / 专辑 匹配度打分，避免取到第一条「同名不同专辑」或翻唱
    private func pickBest(_ candidates: [SongMatch], for track: Track) -> SongMatch? {
        let wantTitle = norm(track.title)
        let wantArtist = norm(track.artist)
        let wantAlbum = norm(track.album)
        var best: SongMatch?
        var bestScore = -1
        for (idx, c) in candidates.enumerated() {
            let t = norm(c.title)
            let a = norm(c.artist)
            let al = norm(c.album)
            var score = 0
            if !wantTitle.isEmpty {
                if t == wantTitle { score += 10 }
                else if t.contains(wantTitle) || wantTitle.contains(t) { score += 4 }
            }
            if !wantArtist.isEmpty {
                if a == wantArtist || a.contains(wantArtist) || wantArtist.contains(a) { score += 6 }
            }
            if !wantAlbum.isEmpty {
                if al == wantAlbum { score += 5 }
                else if al.contains(wantAlbum) || wantAlbum.contains(al) { score += 2 }
            }
            if c.coverURL != nil { score += 1 }
            score -= idx  // 同分时保持搜索结果顺序
            if score > bestScore {
                bestScore = score
                best = c
            }
        }
        return best
    }

    private func norm(_ s: String) -> String {
        let lower = s.lowercased()
        return lower.components(separatedBy: .alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined()
    }

    /// 统一升级为 https 并请求 512×512 高清封面
    private func normalizeCoverURL(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.hasPrefix("http"), !raw.contains("6y-UleORITEDbvrOLV0Q8A==") else { return nil }
        var s = raw
        if s.hasPrefix("http://") { s = "https://" + s.dropFirst(7) }
        if s.contains("?") { return s }
        return s + "?param=512y512"
    }

    private func neteaseLyric(_ songID: Int) async -> String? {
        let url = URL(string: "https://music.163.com/api/song/lyric?id=\(songID)&lv=1&kv=1&tv=-1")!
        let obj = await requestJSON(url, referer: "https://music.163.com/")
        return firstString(in: obj, keys: ["lyric"], requiresLRC: true)
    }

    /// 明确从 songs[0].album.picUrl 取专辑图，绝不使用歌手默认图
    private func neteaseDetailCover(_ songID: String) async -> String? {
        let url = URL(string: "https://music.163.com/api/song/detail/?id=\(songID)&ids=[\(songID)]")!
        guard let obj = await requestJSON(url, referer: "https://music.163.com/"),
              let dict = obj as? [String: Any],
              let songs = dict["songs"] as? [[String: Any]],
              let album = songs.first?["album"] as? [String: Any] else { return nil }
        return normalizeCoverURL(album["picUrl"] as? String)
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
        req.timeoutInterval = 7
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

    /// 按优先级查找字符串，可按需要限定为 LRC 文本或 http 图片链接（用于自定义 API）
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
