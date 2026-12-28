import Foundation

/// 百度网盘开放平台官方接口直连，扫码登录与凭据刷新均不经过 OpenList 或自建服务器。
final class CloudDriveAPI {
    static let shared = CloudDriveAPI()
    private let session = URLSession(configuration: .default)
    private static let pcUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

    private init() {}

    // MARK: - 凭据校验与刷新

    func refresh(account: Account) async throws -> Account {
        // 旧版网页 Cookie 账号无法用开放平台 xpan 接口，必须重新走官方设备码授权
        if BaiduOpenPlatform.isLegacyCookieAccount(account) {
            throw LibraryError.notLoggedIn(.baidu)
        }
        // 开放平台 access_token 有效期 30 天；若无 refresh_token 但有 access_token，先直接使用
        if account.refreshToken.isEmpty && !account.accessToken.isEmpty {
            return account
        }
        let token = try await BaiduOpenPlatform.refreshToken(account.refreshToken)
        return Account(
            provider: .baidu,
            refreshToken: token.refreshToken.isEmpty ? account.refreshToken : token.refreshToken,
            accessToken: token.accessToken,
            driveID: nil,
            updatedAt: Date()
        )
    }

    func validAccount(for provider: Provider) async throws -> Account {
        guard let saved = TokenStore.shared.account(for: provider) else {
            throw LibraryError.notLoggedIn(provider)
        }
        do {
            let refreshed = try await refresh(account: saved)
            TokenStore.shared.save(refreshed)
            return refreshed
        } catch {
            // 刷新失败（网络抖动 / refresh_token 暂不可用）时先沿用尚未过期的 access_token，
            // 由后续列目录接口真实校验 token 是否有效
            if !BaiduOpenPlatform.isLegacyCookieAccount(saved) {
                return saved
            }
            throw error
        }
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }

    // MARK: - 列目录

    func listDirectory(provider: Provider, account: Account, parent: CloudItem?) async throws -> [CloudItem] {
        return try await listBaidu(account: account, dir: parent?.path ?? "/")
    }

    /// 百度网盘开放平台官方列目录：GET /rest/2.0/xpan/file?method=list
    private func listBaidu(account: Account, dir: String) async throws -> [CloudItem] {
        if BaiduOpenPlatform.isLegacyCookieAccount(account) {
            throw LibraryError.notLoggedIn(.baidu)
        }
        let limit = 1000
        var result: [CloudItem] = []
        var start = 0
        while true {
            var comps = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/file")!
            comps.queryItems = [
                URLQueryItem(name: "method", value: "list"),
                URLQueryItem(name: "access_token", value: account.accessToken),
                URLQueryItem(name: "dir", value: dir),
                URLQueryItem(name: "order", value: "name"),
                URLQueryItem(name: "desc", value: "0"),
                URLQueryItem(name: "start", value: String(start)),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "web", value: "1")
            ]
            var req = URLRequest(url: comps.url!)
            req.timeoutInterval = 25
            req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
            let (data, resp) = try await session.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
            let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            if let errno = Self.intValue(obj["errno"]), errno != 0 {
                throw LibraryError.badResponse("百度开放平台列目录 errno=\(errno) \(obj["errmsg"] ?? "")（HTTP \(status)），请重新扫码授权")
            }
            let list = obj["list"] as? [[String: Any]] ?? []
            for f in list {
                let name = (f["server_filename"] as? String) ?? (f["filename"] as? String) ?? ""
                let fpath = f["path"] as? String ?? ""
                let isdir = Self.intValue(f["isdir"]) == 1
                let size = (f["size"] as? NSNumber)?.int64Value ?? 0
                let fsid = "\(f["fs_id"] ?? fpath)"
                let thumb = (f["thumbs"] as? [String: Any])?["url1"] as? String
                result.append(CloudItem(
                    id: fsid, name: name, isDir: isdir, size: size,
                    provider: .baidu, parentID: dir, path: fpath, thumbnail: thumb
                ))
            }
            if list.count < limit { break }
            start += list.count
            if start > 10000 { break }
        }
        return result
    }

    // MARK: - 播放直链

    func downloadURL(for item: CloudItem) async throws -> (url: URL, headers: [String: String]) {
        let account = try await validAccount(for: item.provider)
        // 开放平台官方直链：GET /rest/2.0/xpan/multimedia?method=filemetas&fsids=[fs_id]&dlink=1
        // 播放 dlink 时 User-Agent 必须为 pan.baidu.com（百度开放平台硬性要求）
        var comps = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/multimedia")!
        comps.queryItems = [
            URLQueryItem(name: "method", value: "filemetas"),
            URLQueryItem(name: "access_token", value: account.accessToken),
            URLQueryItem(name: "fsids", value: "[\(item.id)]"),
            URLQueryItem(name: "dlink", value: "1")
        ]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 20
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await session.data(for: req)
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if let errno = Self.intValue(obj["errno"]), errno != 0 {
            throw LibraryError.badResponse("百度开放平台获取直链 errno=\(errno) \(obj["errmsg"] ?? "")")
        }
        guard let list = obj["list"] as? [[String: Any]],
              let dlink = list.first?["dlink"] as? String,
              let url = URL(string: dlink) else {
            throw LibraryError.badResponse("百度开放平台未返回下载直链：\(String(data: data, encoding: .utf8) ?? "")")
        }
        return (url, ["User-Agent": "pan.baidu.com"])
    }

    // MARK: - 全盘扫描歌曲

    func scanLibrary(onProgress: ((String) -> Void)? = nil) async -> [Track] {
        var tracks: [Track] = []
        let provider = Provider.baidu
        do {
            let valid = try await validAccount(for: provider)
            let folders = TokenStore.shared.musicFolders(for: provider)
            if folders.isEmpty {
                // 未添加音乐目录时，兜底扫描整个网盘
                let root = CloudItem(
                    id: "root", name: valid.provider.title, isDir: true, size: 0,
                    provider: valid.provider, parentID: "", path: "/",
                    thumbnail: nil
                )
                try await walk(item: root, account: valid, depth: 0, album: "", into: &tracks, onProgress: onProgress)
            } else {
                for folder in folders {
                    onProgress?("正在扫描「\(folder.name)」…")
                    try await walk(item: folder.cloudItem, account: valid, depth: 0,
                                   album: folder.name, into: &tracks, onProgress: onProgress)
                }
            }
        } catch {
            onProgress?("\(provider.title)：\(error.localizedDescription)")
        }
        return tracks
    }

    private func walk(item: CloudItem, account: Account, depth: Int, album: String,
                      into tracks: inout [Track], onProgress: ((String) -> Void)?) async throws {
        if depth > 6 || tracks.count >= 2000 { return }
        let entries = try await listDirectory(provider: item.provider, account: account, parent: item)
        var coverURL: String?
        for e in entries where !e.isDir && ["jpg", "jpeg", "png"].contains(e.lowercaseExtension) {
            let lower = e.name.lowercased()
            if ["cover", "album", "folder", "front"].contains(where: { lower.hasPrefix($0) }) {
                coverURL = e.thumbnail
                break
            }
        }
        for e in entries {
            if e.isDir {
                if e.name.hasPrefix(".") { continue }
                try await walk(item: e, account: account, depth: depth + 1, album: e.name, into: &tracks, onProgress: onProgress)
            } else if e.isAudio {
                var track = Track.from(e, album: album)
                track.artworkURL = coverURL ?? e.thumbnail
                tracks.append(track)
                if tracks.count % 20 == 0 {
                    onProgress?("已扫描 \(tracks.count) 首歌曲…")
                }
            }
        }
    }
}
