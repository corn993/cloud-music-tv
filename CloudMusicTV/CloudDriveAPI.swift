import Foundation

/// 百度网盘开放平台官方接口直连，扫码登录与凭据刷新均不经过 OpenList 或自建服务器。
final class CloudDriveAPI {
    static let shared = CloudDriveAPI()
    private let session = URLSession(configuration: .default)
    private static let pcUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
    /// 百度开放平台要求下载 dlink 与调用 filemetas 时使用此 UA
    private static let downloadUA = "pan.baidu.com"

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
                let thumbs = f["thumbs"] as? [String: Any]
                // 优先取最大尺寸缩略图 url3，保证专辑图清晰
                let thumb = (thumbs?["url3"] as? String)
                    ?? (thumbs?["url2"] as? String)
                    ?? (thumbs?["url1"] as? String)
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

    // MARK: - 播放 / 歌词直链

    /// 取百度开放平台官方 dlink，并按要求拼接 access_token；下载时 UA 必须为 pan.baidu.com
    private func fileDlink(fsID: String, account: Account,
                           onDiagnostic: ((String) -> Void)? = nil) async throws -> URL {
        var comps = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/multimedia")!
        comps.queryItems = [
            URLQueryItem(name: "method", value: "filemetas"),
            URLQueryItem(name: "access_token", value: account.accessToken),
            URLQueryItem(name: "fsids", value: "[\(fsID)]"),
            URLQueryItem(name: "thumb", value: "0"),
            URLQueryItem(name: "dlink", value: "1"),
            URLQueryItem(name: "extra", value: "0")
        ]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 20
        req.setValue(Self.downloadUA, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
        let raw = String(data: data, encoding: .utf8) ?? ""
        onDiagnostic?("filemetas HTTP \(status) fsids=[\(fsID)] body=\(String(raw.prefix(260)))")
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if let errno = Self.intValue(obj["errno"]), errno != 0 {
            throw LibraryError.badResponse("百度开放平台获取直链 errno=\(errno) \(obj["errmsg"] ?? "")（HTTP \(status)）")
        }
        guard let list = obj["list"] as? [[String: Any]],
              let dlink = list.first?["dlink"] as? String, !dlink.isEmpty,
              var urlComps = URLComponents(string: dlink) else {
            throw LibraryError.badResponse("百度开放平台未返回下载直链：\(String(raw.prefix(300)))")
        }
        // 关键：dlink 必须带 access_token 才能下载，否则百度返回 403
        var items = urlComps.queryItems ?? []
        if !items.contains(where: { $0.name == "access_token" }) {
            items.append(URLQueryItem(name: "access_token", value: account.accessToken))
            urlComps.queryItems = items
        }
        guard let finalURL = urlComps.url else {
            throw LibraryError.badResponse("下载直链构造失败")
        }
        onDiagnostic?("直链 host=\(finalURL.host ?? "-") UA=\(Self.downloadUA) token=已拼")
        return finalURL
    }

    func downloadURL(for item: CloudItem,
                     onDiagnostic: ((String) -> Void)? = nil) async throws -> (url: URL, headers: [String: String]) {
        let account = try await validAccount(for: item.provider)
        onDiagnostic?("凭据：access_token 长度 \(account.accessToken.count)，refresh_token 长度 \(account.refreshToken.count)")
        let url = try await fileDlink(fsID: item.id, account: account, onDiagnostic: onDiagnostic)
        return (url, [
            "User-Agent": Self.downloadUA,
            "Referer": "https://pan.baidu.com/"
        ])
    }

    /// 下载同名 .lrc 歌词文本内容
    func downloadLyric(fsID: String) async throws -> String {
        let account = try await validAccount(for: .baidu)
        let url = try await fileDlink(fsID: fsID, account: account)
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue(Self.downloadUA, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
        guard status < 400 else {
            throw LibraryError.badResponse("歌词下载 HTTP \(status)")
        }
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        // 兼容 GB18030 编码的老歌词文件
        let gbEncoding = String.Encoding(rawValue: UInt(CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x69))))
        return String(data: data, encoding: gbEncoding) ?? String(decoding: data, as: UTF8.self)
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

        // 收集本目录 .lrc 歌词并建立与音频文件的对应关系
        let lrcFiles = entries.filter { !$0.isDir && $0.lowercaseExtension == "lrc" }
        var lrcByBase: [String: String] = [:]
        for f in lrcFiles {
            lrcByBase[Self.normalizeName((f.name as NSString).deletingPathExtension)] = f.id
        }
        let fallbackLRC = lrcFiles.count == 1 ? lrcFiles[0].id : nil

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
                let base = (e.name as NSString).deletingPathExtension
                let lyricID = lrcByBase[Self.normalizeName(base)] ?? fallbackLRC
                var track = Track.from(e, album: album, lyricFSID: lyricID)
                track.artworkURL = coverURL ?? e.thumbnail
                tracks.append(track)
                if tracks.count % 20 == 0 {
                    onProgress?("已扫描 \(tracks.count) 首歌曲…")
                }
            }
        }
    }

    /// 归一化曲名用于匹配 .lrc（忽略大小写、空白、常见序号前缀）
    private static func normalizeName(_ raw: String) -> String {
        var s = raw.lowercased()
        while let first = s.first, first.isNumber || first.isWhitespace || first == "." || first == "-" || first == "_" {
            s.removeFirst()
        }
        return s.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }
}
