import Foundation

/// 直接调用百度网盘 / 阿里云盘开放平台 API，无需 NAS 或任何自建后端。
/// 刷新令牌通过 OpenList 公共中继接口换取 access_token，令牌仅保存在本机 Keychain。
final class CloudDriveAPI {
    static let shared = CloudDriveAPI()
    private let session = URLSession(configuration: .default)

    private init() {}

    // MARK: - Token 刷新

    func refresh(provider: Provider, refreshToken: String) async throws -> (accessToken: String, refreshToken: String) {
        var comps = URLComponents(string: provider.renewAPI)!
        comps.queryItems = [
            URLQueryItem(name: "refresh_ui", value: refreshToken),
            URLQueryItem(name: "server_use", value: "true"),
            URLQueryItem(name: "driver_txt", value: provider.driverTag)
        ]
        guard let url = comps.url else { throw LibraryError.badResponse("无法构造刷新地址") }
        let (data, _) = try await session.data(from: url)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LibraryError.badResponse("刷新接口返回非 JSON：\(String(data: data, encoding: .utf8) ?? "")")
        }
        if let text = obj["text"] as? String, !text.isEmpty {
            throw LibraryError.badResponse(text)
        }
        guard let access = obj["access_token"] as? String, !access.isEmpty,
              let refresh = obj["refresh_token"] as? String, !refresh.isEmpty else {
            throw LibraryError.badResponse("未取得有效令牌，请确认 Refresh Token 来源正确")
        }
        return (access, refresh)
    }

    func validAccount(for provider: Provider) async throws -> Account {
        guard let saved = TokenStore.shared.account(for: provider) else {
            throw LibraryError.notLoggedIn(provider)
        }
        do {
            let refreshed = try await refresh(provider: provider, refreshToken: saved.refreshToken)
            let account = Account(
                provider: provider,
                refreshToken: refreshed.refreshToken,
                accessToken: refreshed.accessToken,
                driveID: saved.driveID,
                updatedAt: Date()
            )
            TokenStore.shared.save(account)
            return account
        } catch {
            // 网络短暂失败时，沿用尚未过期的 access_token
            if !saved.accessToken.isEmpty && !(error is LibraryError) {
                return saved
            }
            throw error
        }
    }

    // MARK: - 列目录

    func listDirectory(provider: Provider, account: Account, parent: CloudItem?) async throws -> [CloudItem] {
        switch provider {
        case .baidu:
            return try await listBaidu(account: account, dir: parent?.path ?? "/")
        case .aliyun:
            return try await listAliyun(account: account, parentID: parent?.id ?? "root")
        }
    }

    private func listBaidu(account: Account, dir: String) async throws -> [CloudItem] {
        var result: [CloudItem] = []
        let limit = 1000
        var start = 0
        while true {
            var comps = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/file")!
            comps.queryItems = [
                URLQueryItem(name: "method", value: "list"),
                URLQueryItem(name: "dir", value: dir),
                URLQueryItem(name: "start", value: String(start)),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "web", value: "web"),
                URLQueryItem(name: "access_token", value: account.accessToken)
            ]
            let (data, _) = try await session.data(from: comps.url!)
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            if let errno = obj["errno"] as? Int, errno != 0 {
                throw LibraryError.badResponse("百度网盘 errno=\(errno)")
            }
            let list = obj["list"] as? [[String: Any]] ?? []
            for f in list {
                let name = f["name"] as? String ?? ""
                let fpath = f["path"] as? String ?? ""
                let isdir = (f["isdir"] as? Int) == 1
                let size = (f["size"] as? NSNumber)?.int64Value ?? 0
                let fsid = "\(f["fs_id"] ?? fpath)"
                result.append(CloudItem(
                    id: fsid, name: name, isDir: isdir, size: size,
                    provider: .baidu, parentID: dir, path: fpath, thumbnail: nil
                ))
            }
            if list.count < limit { break }
            start += limit
        }
        return result
    }

    private func driveID(for account: Account) async throws -> String {
        if let cached = account.driveID, !cached.isEmpty { return cached }
        var req = URLRequest(url: URL(string: "https://openapi.alipan.com/adrive/v1.0/user/getDriveInfo")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(account.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data("{}".utf8)
        let (data, _) = try await session.data(for: req)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        guard let drive = obj["default_drive_id"] as? String, !drive.isEmpty else {
            throw LibraryError.badResponse("阿里云盘未返回 default_drive_id：\(String(data: data, encoding: .utf8) ?? "")")
        }
        var updated = account
        updated.driveID = drive
        TokenStore.shared.save(updated)
        return drive
    }

    private func listAliyun(account: Account, parentID: String) async throws -> [CloudItem] {
        let drive = try await driveID(for: account)
        var marker = ""
        var result: [CloudItem] = []
        repeat {
            var req = URLRequest(url: URL(string: "https://openapi.alipan.com/adrive/v1.0/openFile/list")!)
            req.httpMethod = "POST"
            req.setValue("Bearer \(account.accessToken)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = [
                "drive_id": drive,
                "parent_file_id": parentID,
                "limit": 200,
                "marker": marker,
                "order_by": "name",
                "order_direction": "ASC"
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, _) = try await session.data(for: req)
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            if let code = obj["code"], !(code is NSNull) {
                throw LibraryError.badResponse("阿里云盘错误：\(code) \(obj["message"] ?? "")")
            }
            let items = obj["items"] as? [[String: Any]] ?? []
            for f in items {
                let name = f["name"] as? String ?? ""
                let fid = f["file_id"] as? String ?? ""
                let type = f["type"] as? String ?? "file"
                let size = (f["size"] as? NSNumber)?.int64Value ?? 0
                let thumb = f["thumbnail"] as? String
                result.append(CloudItem(
                    id: fid, name: name, isDir: type == "folder", size: size,
                    provider: .aliyun, parentID: parentID,
                    path: parentID == "root" ? "/\(name)" : "/\(name)",
                    thumbnail: thumb
                ))
            }
            marker = obj["next_marker"] as? String ?? ""
        } while !marker.isEmpty && result.count < 4000
        return result
    }

    // MARK: - 播放直链

    func downloadURL(for item: CloudItem) async throws -> (url: URL, headers: [String: String]) {
        let account = try await validAccount(for: item.provider)
        switch item.provider {
        case .baidu:
            var comps = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/multimedia")!
            comps.queryItems = [
                URLQueryItem(name: "method", value: "filemetas"),
                URLQueryItem(name: "fsids", value: "[\(item.id)]"),
                URLQueryItem(name: "dlink", value: "1"),
                URLQueryItem(name: "access_token", value: account.accessToken)
            ]
            let (data, _) = try await session.data(from: comps.url!)
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            if let errno = obj["errno"] as? Int, errno != 0 {
                throw LibraryError.badResponse("百度网盘获取直链 errno=\(errno)")
            }
            guard let list = obj["list"] as? [[String: Any]],
                  let dlink = list.first?["dlink"] as? String,
                  var url = URL(string: dlink) else {
                throw LibraryError.badResponse("百度网盘未返回下载直链")
            }
            // 官方接口需要将 access_token 附到 dlink 上，并携带 pan.baidu.com UA
            var c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            c.queryItems = (c.queryItems ?? []) + [URLQueryItem(name: "access_token", value: account.accessToken)]
            url = c.url!
            return (url, ["User-Agent": "pan.baidu.com"])

        case .aliyun:
            let drive = try await driveID(for: account)
            var req = URLRequest(url: URL(string: "https://openapi.alipan.com/adrive/v1.0/openFile/getDownloadUrl")!)
            req.httpMethod = "POST"
            req.setValue("Bearer \(account.accessToken)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: [
                "drive_id": drive, "file_id": item.id, "expire_sec": 14400
            ])
            let (data, _) = try await session.data(for: req)
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            guard let urlString = obj["url"] as? String, let url = URL(string: urlString) else {
                throw LibraryError.badResponse("阿里云盘未返回下载直链：\(String(data: data, encoding: .utf8) ?? "")")
            }
            return (url, [:])
        }
    }

    // MARK: - 全盘扫描歌曲

    func scanLibrary(onProgress: ((String) -> Void)? = nil) async -> [Track] {
        var tracks: [Track] = []
        let accounts = TokenStore.shared.accounts
        for account in accounts {
            do {
                let valid = try await validAccount(for: account.provider)
                let root = CloudItem(
                    id: "root", name: valid.provider.title, isDir: true, size: 0,
                    provider: valid.provider, parentID: "", path: valid.provider == .baidu ? "/" : "root",
                    thumbnail: nil
                )
                try await walk(item: root, account: valid, depth: 0, album: "", into: &tracks, onProgress: onProgress)
            } catch {
                onProgress?("\(account.provider.title)：\(error.localizedDescription)")
            }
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
