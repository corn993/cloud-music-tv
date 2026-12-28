import Foundation
import UIKit
import CoreImage

/// 百度网盘 / 阿里云盘官方二维码登录引擎。
/// 全程直连网盘官方 passport 接口，不经过 OpenList 或任何自建服务器。
final class QRLoginService: ObservableObject {
    enum Status: Equatable {
        case idle
        case requesting
        case waiting
        case scanned
        case confirmed
        case expired
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var qrImage: UIImage?
    @Published private(set) var detail: String = ""
    @Published private(set) var provider: Provider = .baidu
    /// 百度开放平台设备码授权的用户码（可在手机浏览器手动输入）
    @Published private(set) var userCode: String?

    /// 登录成功并拿到有效凭据
    var onSuccess: ((Account) -> Void)?
    /// 手机已确认，但换取凭据失败：仍进入目录页，由目录页展示具体错误并允许重新扫码
    var onConfirmedWithoutCredentials: ((Provider, String) -> Void)?

    /// 使用独立 Cookie 存储的会话，保证 getqrcode → unicast → qrbdusslogin 共享 BAIDUID 等会话 Cookie
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        let jar = HTTPCookieStorage()
        jar.cookieAcceptPolicy = .always
        cfg.httpCookieStorage = jar
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return URLSession(configuration: cfg)
    }()

    private var pollTask: Task<Void, Never>?
    private var baiduDeviceCode: String?
    private var baiduInterval: TimeInterval = 5
    private var aliCK: String = ""
    private var aliT: String = ""
    private var generation = 0
    private var pollCount = 0
    private var lastPollNote: String = ""

    private static let pcUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

    deinit { cancel() }

    // MARK: - 启动 / 取消

    func start(provider: Provider) {
        cancel()
        self.provider = provider
        self.status = .requesting
        self.detail = "正在获取 \(provider.title) 登录二维码…"
        self.qrImage = nil
        self.userCode = nil
        self.pollCount = 0
        let gen = generation
        Task { @MainActor in
            do {
                switch provider {
                case .baidu: try await startBaidu(gen: gen)
                case .aliyun: try await startAliyun(gen: gen)
                }
            } catch {
                if gen == self.generation {
                    self.status = .failed(error.localizedDescription)
                    self.detail = error.localizedDescription
                }
            }
        }
    }

    func cancel() {
        generation += 1
        stopPoll()
        status = .idle
        qrImage = nil
        userCode = nil
        baiduDeviceCode = nil
        detail = ""
    }

    private func stopPoll() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// 使用 Swift Concurrency 异步循环轮询，不依赖 RunLoop mode：
    /// tvOS 上焦点引擎/滚动会让 Timer 的 .default mode 暂停，导致手机确认后电视不查状态。
    private func schedulePoll(gen: Int) {
        stopPoll()
        pollTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            while gen == self.generation && !Task.isCancelled {
                await self.pollOnce(gen: gen)
                guard gen == self.generation && !Task.isCancelled else { return }
                let interval: TimeInterval = self.provider == .baidu ? self.baiduInterval : 2.0
                try? await Task.sleep(nanoseconds: UInt64(max(1, interval) * 1_000_000_000))
            }
        }
    }

    // MARK: - 二维码生成

    /// 百度开放平台官方设备码模式（专为 TV 等弱输入设备设计，无需回调服务器）
    private func startBaidu(gen: Int) async throws {
        let device = try await BaiduOpenPlatform.requestDeviceCode()
        guard gen == generation else { return }
        let image = await BaiduOpenPlatform.fetchQRImage(device: device)
        guard gen == generation else { return }
        baiduDeviceCode = device.deviceCode
        baiduInterval = TimeInterval(max(6, device.interval + 1))
        userCode = device.userCode
        qrImage = image
        status = .waiting
        pollCount = 0
        detail = "等待手机授权…授权码：\(device.userCode)（正在轮询授权状态）"
        schedulePoll(gen: gen)
    }

    private func startAliyun(gen: Int) async throws {
        let url = URL(string: "https://passport.aliyundrive.com/newlogin/qrcode/generate.do?appName=aliyun_drive&fromSite=52&appEntrance=web&isMobile=false&lang=zh_CN&returnUrl=&bizParams=&_bx-v=2.0.31")!
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.alipan.com/", forHTTPHeaderField: "Referer")
        let (data, resp) = try await session.data(for: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LibraryError.badResponse("阿里云盘二维码接口无法解析（HTTP \((resp as? HTTPURLResponse)?.statusCode ?? -1)）")
        }
        guard let content = obj["content"] as? [String: Any],
              content["success"] as? Bool == true,
              let item = content["data"] as? [String: Any],
              let codeContent = item["codeContent"] as? String, !codeContent.isEmpty,
              let ck = item["ck"] as? String, !ck.isEmpty,
              let t = Self.numberString(item["t"]), !t.isEmpty else {
            throw LibraryError.badResponse(Self.aliErrorMessage(obj))
        }

        let image = Self.aliQRImage(from: codeContent)
        guard let qr = image else {
            throw LibraryError.badResponse("阿里云盘二维码生成失败，请点「重新生成二维码」")
        }
        guard gen == generation else { return }
        aliCK = ck
        aliT = t
        qrImage = qr
        status = .waiting
        pollCount = 0
        detail = "用「阿里云盘 App」扫一扫，并在手机上点「确认登录」"
        schedulePoll(gen: gen)
    }

    // MARK: - 轮询扫码状态（网络异常不中断，持续检查直到确认）

    private func pollOnce(gen: Int) async {
        guard gen == generation else { return }
        pollCount += 1
        let count = pollCount
        do {
            switch provider {
            case .baidu: try await pollBaidu(gen: gen)
            case .aliyun: try await pollAliyun(gen: gen)
            }
        } catch let err as LibraryError {
            // 明确的业务失败（如凭据换取失败）才停止并告知用户
            if gen == generation {
                stopPoll()
                status = .failed(err.localizedDescription)
                detail = err.localizedDescription
            }
        } catch {
            // 超时、连接重置、网络抖动：继续下一轮轮询，不中断扫码等待
            if gen == generation && status != .scanned {
                lastPollNote = "网络重连中"
                updateWaitingDetail(count: count)
            }
        }
    }

    private func updateWaitingDetail(count: Int) {
        let note = lastPollNote.isEmpty ? "正在轮询授权状态" : lastPollNote
        if provider == .baidu, let uc = userCode {
            detail = "等待手机授权…授权码：\(uc)（已检查 \(count) 次 · \(note)）"
        } else {
            detail = "等待 \(provider.title) 手机确认（已检查 \(count) 次 · \(note)）"
        }
    }

    private func pollBaidu(gen: Int) async throws {
        guard let code = baiduDeviceCode else { return }
        do {
            guard let token = try await BaiduOpenPlatform.pollToken(deviceCode: code) else {
                // authorization_pending / slow_down：用户尚未在手机完成授权，继续轮询
                status = .waiting
                lastPollNote = "等待手机点允许授权"
                updateWaitingDetail(count: pollCount)
                return
            }
            guard gen == generation else { return }
            stopPoll()
            status = .confirmed
            detail = "百度网盘授权成功，正在打开音乐目录…"
            let account = Account(
                provider: .baidu,
                refreshToken: token.refreshToken,
                accessToken: token.accessToken,
                driveID: nil,
                updatedAt: Date()
            )
            TokenStore.shared.save(account)
            onSuccess?(account)
        } catch let err as LibraryError {
            if err.localizedDescription.contains("过期") {
                markExpired(gen: gen, reason: "百度授权码已过期")
            } else {
                throw err
            }
        }
    }

    private func sessionCookies(for domain: String) -> [String: String] {
        var result: [String: String] = [:]
        for cookie in session.configuration.httpCookieStorage?.cookies ?? [] {
            if cookie.domain.hasSuffix(domain) || domain.hasSuffix(cookie.domain) {
                result[cookie.name] = cookie.value
            }
        }
        return result
    }

    private func baiduCookieIsValid(_ cookie: String) async throws -> Bool {
        // /api/user/getinfo 会返回 errno=2(params error)，网页端登录态以 loginStatus 为准
        let url = URL(string: "https://pan.baidu.com/api/loginStatus?clienttype=0&app_id=250528&web=1")!
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://pan.baidu.com/disk/main", forHTTPHeaderField: "Referer")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        let (data, _) = try await session.data(for: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Self.intValue(obj["errno"]) == 0 else { return false }
        if let islogin = obj["islogin"] as? String { return islogin == "1" }
        if let status = obj["status"] as? String { return status == "1" }
        return true
    }

    private func withSTOKEN(cookies: [String: String], cookie: String) async -> String {
        if cookies["STOKEN"]?.isEmpty == false { return cookie }
        let url = URL(string: "https://pan.baidu.com/api/loginStatus?clienttype=0&app_id=250528&web=1")!
        var req = URLRequest(url: url)
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        if let (_, sresp) = try? await session.data(for: req), let sh = sresp as? HTTPURLResponse {
            let extra = Self.parseCookies(from: sh)
            if extra["STOKEN"]?.isEmpty == false {
                var merged = cookies
                for (k, v) in extra { merged[k] = v }
                return Self.formatCookies(merged)
            }
        }
        return cookie
    }

    private func pollAliyun(gen: Int) async throws {
        let url = URL(string: "https://passport.aliyundrive.com/newlogin/qrcode/query.do?appName=aliyun_drive&fromSite=52&_bx-v=2.0.31")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.alipan.com/", forHTTPHeaderField: "Referer")
        let body = "t=\(Self.encode(aliT))&ck=\(Self.encode(aliCK))&appName=aliyun_drive&appEntrance=web&isMobile=false&lang=zh_CN&returnUrl=&fromSite=52&bizParams=&navlanguage=zh-CN&navPlatform=MacIntel"
        req.httpBody = Data(body.utf8)
        let (data, _) = try await session.data(for: req)
        guard gen == generation else { return }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = obj["content"] as? [String: Any],
              let item = content["data"] as? [String: Any] else { return }
        let st = (item["qrCodeStatus"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if st == "NEW" || st.isEmpty { return }
        if st == "SCANED" || st == "SCANNED" {
            status = .scanned
            detail = "已扫码，请在阿里云盘 App 点「确认登录」"
            return
        }
        if st == "EXPIRED" || st == "CANCELED" {
            markExpired(gen: gen, reason: "二维码已过期或被取消")
            return
        }
        if st == "CONFIRMED" {
            stopPoll()
            status = .confirmed
            guard let info = Self.extractAliLoginInfo(from: item["bizExt"]),
                  let refresh = info.refreshToken, !refresh.isEmpty else {
                let message = "阿里云盘已确认登录，但未解析到 Refresh Token（bizExt=\(String(describing: item["bizExt"]).prefix(120))）"
                onConfirmedWithoutCredentials?(.aliyun, message)
                return
            }
            detail = "阿里云盘登录成功，正在换取访问令牌…"
            var account = Account(
                provider: .aliyun,
                refreshToken: refresh,
                accessToken: info.accessToken ?? "",
                driveID: info.defaultDriveID,
                updatedAt: Date()
            )
            // 若 bizExt 已带 accessToken / defaultDriveId，无需再请求 token 接口，直接进入目录选择
            if account.accessToken.isEmpty {
                do {
                    account = try await CloudDriveAPI.shared.refresh(account: account)
                } catch {
                    // 即使换取访问令牌失败，也先保存 refreshToken 并进入目录页，由目录页展示明确原因
                    TokenStore.shared.save(account)
                    onSuccess?(account)
                    return
                }
            }
            guard gen == generation else { return }
            TokenStore.shared.save(account)
            onSuccess?(account)
        }
    }

    /// 二维码过期后自动换一张，避免电视一直停在失效二维码上
    private func markExpired(gen: Int, reason: String) {
        guard gen == generation else { return }
        stopPoll()
        status = .expired
        detail = "\(reason)，正在自动刷新二维码…"
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if gen == self.generation { self.start(provider: self.provider) }
        }
    }

    // MARK: - 工具

    /// 用 CIContext 渲染成 CGImage，避免 tvOS 上 UIImage(ciImage:) 空白不显示
    static func qrImage(from text: String) -> UIImage? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let context = CIContext(options: nil)
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    static func aliQRImage(from codeContent: String) -> UIImage? {
        if codeContent.hasPrefix("data:image/"), let comma = codeContent.firstIndex(of: ",") {
            let base64 = String(codeContent[codeContent.index(after: comma)...])
            if let data = Data(base64Encoded: base64) { return UIImage(data: data) }
        }
        if codeContent.hasPrefix("http") {
            return qrImage(from: codeContent)
        }
        if let data = Data(base64Encoded: codeContent.trimmingCharacters(in: .whitespacesAndNewlines)),
           let image = UIImage(data: data) {
            return image
        }
        return qrImage(from: codeContent)
    }

    static func intValue(_ value: Any?) -> Int? {
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }

    static func numberString(_ value: Any?) -> String? {
        if let n = value as? NSNumber { return n.stringValue }
        if let s = value as? String { return s }
        return nil
    }

    static func aliErrorMessage(_ obj: [String: Any]) -> String {
        let content = obj["content"] as? [String: Any] ?? [:]
        let msg = (content["resultMsg"] as? String)
            ?? (content["message"] as? String)
            ?? (obj["resultMsg"] as? String)
            ?? (obj["message"] as? String)
            ?? "接口返回结构异常"
        return "阿里云盘二维码接口：\(msg)"
    }

    /// 兼容 bizExt 为字典 / JSON 字符串 / 标准或 URL-safe Base64 等多种形式
    static func extractAliLoginInfo(from raw: Any?) -> (refreshToken: String?, accessToken: String?, defaultDriveID: String?)? {
        guard let raw = raw else { return nil }
        var dictionaries: [[String: Any]] = []
        if let dict = raw as? [String: Any] {
            dictionaries.append(dict)
        } else if let text = raw as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let dict = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) as? [String: Any] {
                dictionaries.append(dict)
            }
            let candidates = [
                Data(base64Encoded: trimmed),
                Data(base64Encoded: trimmed.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")),
                Data(base64Encoded: trimmed + String(repeating: "=", count: (4 - trimmed.count % 4) % 4))
            ].compactMap { $0 }
            for data in candidates {
                if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    dictionaries.append(dict)
                }
            }
        }
        for obj in dictionaries {
            if let found = findLoginInfo(in: obj) { return found }
        }
        return nil
    }

    private static func findLoginInfo(in obj: [String: Any], depth: Int = 0) -> (refreshToken: String?, accessToken: String?, defaultDriveID: String?)? {
        if depth > 6 { return nil }
        let rt = obj["refreshToken"] as? String ?? obj["refresh_token"] as? String
        if let rt = rt, rt.count >= 16 {
            let drive = obj["defaultDriveId"] as? String
                ?? obj["default_drive_id"] as? String
                ?? obj["driveId"] as? String
            return (rt, obj["accessToken"] as? String ?? obj["access_token"] as? String, drive)
        }
        for value in obj.values {
            if let sub = value as? [String: Any], let found = findLoginInfo(in: sub, depth: depth + 1) {
                return found
            }
            if let jsonText = value as? String, jsonText.hasPrefix("{"),
               let sub = try? JSONSerialization.jsonObject(with: Data(jsonText.utf8)) as? [String: Any],
               let found = findLoginInfo(in: sub, depth: depth + 1) {
                return found
            }
        }
        return nil
    }

    /// 手动解析 Set-Cookie：URLSession 会把多个 Set-Cookie 合并为逗号分隔的单个字符串，
    /// HTTPCookie.cookies(withResponseHeaderFields:) 在这种场景下只能解析出第一个 Cookie（BDUSS 丢失）。
    static func parseCookies(from response: HTTPURLResponse) -> [String: String] {
        var rawLines: [String] = []
        for (key, value) in response.allHeaderFields {
            guard let k = key as? String, k.lowercased() == "set-cookie" else { continue }
            if let list = value as? [String] {
                rawLines.append(contentsOf: list)
            } else if let text = value as? String {
                rawLines.append(contentsOf: splitSetCookieHeader(text))
            }
        }
        var result: [String: String] = [:]
        for line in rawLines {
            let parts = line.components(separatedBy: ";")
            guard let first = parts.first else { continue }
            let kv = first.components(separatedBy: "=")
            guard kv.count >= 2 else { continue }
            let name = kv[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = kv.dropFirst().joined(separator: "=").trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty && !value.isEmpty {
                result[name] = value
            }
        }
        return result
    }

    /// 仅在逗号后面紧跟「cookie名=」时才切分，避免把 Expires=Wed, 28 Dec 2026 切断
    private static func splitSetCookieHeader(_ header: String) -> [String] {
        let nameChars = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!#$%&'*+-.^_`|~")
        var pieces: [String] = []
        var current = ""
        let chars = Array(header)
        var i = 0
        while i < chars.count {
            if chars[i] == "," {
                var j = i + 1
                while j < chars.count && (chars[j] == " " || chars[j] == "\t") { j += 1 }
                let start = j
                while j < chars.count, let scalar = chars[j].unicodeScalars.first, nameChars.contains(scalar) { j += 1 }
                if j > start && j < chars.count && chars[j] == "=" {
                    pieces.append(current)
                    current = ""
                    i = start
                    continue
                }
            }
            current.append(chars[i])
            i += 1
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    private static func formatCookies(_ cookies: [String: String]) -> String {
        cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    private static func encode(_ text: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}
