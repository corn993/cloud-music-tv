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

    private var pollTimer: Timer?
    private var baiduSign: String = ""
    private var aliCK: String = ""
    private var aliT: String = ""
    private var isPolling = false
    private var generation = 0
    private var pollCount = 0

    private static let pcUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

    deinit { cancel() }

    // MARK: - 启动 / 取消

    func start(provider: Provider) {
        cancel()
        self.provider = provider
        self.status = .requesting
        self.detail = "正在获取 \(provider.title) 登录二维码…"
        self.qrImage = nil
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
        detail = ""
    }

    private func stopPoll() {
        pollTimer?.invalidate()
        pollTimer = nil
        isPolling = false
    }

    private func schedulePoll(gen: Int) {
        stopPoll()
        let interval: TimeInterval = provider == .baidu ? 1.5 : 2.0
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.pollOnce(gen: gen)
        }
    }

    // MARK: - 二维码生成

    private func startBaidu(gen: Int) async throws {
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        let url = URL(string: "https://passport.baidu.com/v2/api/getqrcode?lp=pc&qrloginfrom=pc&apiver=v3&tt=\(ms)&tpl=netdisk")!
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
        let (data, _) = try await session.data(for: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Self.intValue(obj["errno"]) == 0,
              let sign = obj["sign"] as? String, !sign.isEmpty,
              let img = obj["imgurl"] as? String, !img.isEmpty else {
            throw LibraryError.badResponse("百度网盘二维码接口返回异常：\(String(data: data, encoding: .utf8) ?? "")")
        }
        let imgURL = img.hasPrefix("http") ? img : "https://" + img
        var imgReq = URLRequest(url: URL(string: imgURL)!)
        imgReq.timeoutInterval = 15
        imgReq.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        imgReq.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
        let (imgData, imgResp) = try await session.data(for: imgReq)
        guard let image = UIImage(data: imgData) else {
            throw LibraryError.badResponse("百度网盘二维码图片下载失败（HTTP \((imgResp as? HTTPURLResponse)?.statusCode ?? -1)）")
        }

        guard gen == generation else { return }
        baiduSign = sign
        qrImage = image
        status = .waiting
        pollCount = 0
        detail = "用「百度网盘 App」或「百度 App」扫一扫，并在手机上点「确认登录」"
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

    private func pollOnce(gen: Int) {
        guard !isPolling, gen == generation else { return }
        isPolling = true
        pollCount += 1
        Task { @MainActor in
            defer { isPolling = false }
            do {
                switch provider {
                case .baidu: try await pollBaidu(gen: gen)
                case .aliyun: try await pollAliyun(gen: gen)
                }
            } catch let err as LibraryError {
                // 明确的业务失败（如凭据换取失败）才停止并告知用户
                if gen == self.generation {
                    stopPoll()
                    status = .failed(err.localizedDescription)
                    detail = err.localizedDescription
                }
            } catch {
                // 超时、连接重置、网络抖动：继续下一轮轮询，不中断扫码等待
                if gen == self.generation && status != .scanned {
                    detail = "正在等待 \(provider.title) 手机确认（网络重连中）…"
                }
            }
        }
    }

    private func pollBaidu(gen: Int) async throws {
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        let url = URL(string: "https://passport.baidu.com/channel/unicast?channel_id=\(baiduSign)&callback=&tpl=netdisk&apiver=v3&tt=\(ms)&_=\(ms)")!
        var req = URLRequest(url: url)
        // 短超时，避免长轮询挂起导致手机确认后迟迟不响应
        req.timeoutInterval = 8
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
        let (data, _) = try await session.data(for: req)
        let text = String(data: data, encoding: .utf8) ?? ""
        guard gen == generation else { return }

        guard let brace = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), brace < end,
              let obj = try? JSONSerialization.jsonObject(with: Data(text[brace...end].utf8)) as? [String: Any] else {
            return // 长轮询未扫码时返回空属正常
        }
        let errno = Self.intValue(obj["errno"]) ?? 1
        if errno != 0 { return }

        var channel: [String: Any]?
        if let s = obj["channel_v"] as? String, let d = s.data(using: .utf8) {
            channel = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])
        } else {
            channel = obj["channel_v"] as? [String: Any]
        }
        guard let ch = channel else { return }
        let st = Self.intValue(ch["status"]) ?? -1
        let credential = (ch["v"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // 百度协议：status=1 已扫码待确认；status=0 + v 为确认登录返回的一次性 bduss；
        // 若任何状态下都带回了足够长的 v，一律视为已确认，避免状态码差异导致卡住。
        if credential.count >= 16 {
            try await finishBaiduLogin(credential: credential, gen: gen)
            return
        }
        if st == 1 {
            status = .scanned
            detail = "已扫码，请在手机上点「确认登录」"
            return
        }
        if st == 2 || st == 3 {
            markExpired(gen: gen, reason: "二维码已过期或被取消")
            return
        }
    }

    private func finishBaiduLogin(credential: String, gen: Int) async throws {
        stopPoll()
        status = .confirmed
        detail = "百度网盘已确认登录，正在换取登录凭据…"
        do {
            let cookie = try await exchangeBaiduCookie(credential: credential)
            guard gen == generation else { return }
            let account = Account(provider: .baidu, refreshToken: cookie, accessToken: "", driveID: nil, updatedAt: Date())
            TokenStore.shared.save(account)
            onSuccess?(account)
        } catch {
            guard gen == generation else { return }
            let message = "百度已确认登录，但换取 BDUSS 失败：\(error.localizedDescription)"
            status = .failed(message)
            detail = message
            onConfirmedWithoutCredentials?(.baidu, message)
        }
    }

    /// 用一次性 bduss 换取正式 BDUSS / STOKEN Cookie
    private func exchangeBaiduCookie(credential: String) async throws -> String {
        var lastError = ""
        for attempt in 0..<3 {
            let ms = Int(Date().timeIntervalSince1970 * 1000) + attempt
            let u = "https://pan.baidu.com/disk/main"
            let q = "v=\(ms)&bduss=\(Self.encode(credential))&u=\(Self.encode(u))&loginVersion=v4&qrcode=1&tpl=netdisk&apiver=v3"
            let url = URL(string: "https://passport.baidu.com/v3/login/main/qrbdusslogin?" + q)!
            var req = URLRequest(url: url)
            req.timeoutInterval = 15
            req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
            req.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
            // 带上已有会话 Cookie（BAIDUID / PASSID / UBI），否则换取接口可能不下发 BDUSS
            let stored = Self.formatCookies(sessionCookies(for: "baidu.com"))
            if !stored.isEmpty { req.setValue(stored, forHTTPHeaderField: "Cookie") }

            let (_, response) = try await session.data(for: req)
            var cookies = (response as? HTTPURLResponse).map { Self.parseCookies(from: $0) } ?? [:]
            // URLSession 自动写入的 Cookie 也一并合并
            for (name, value) in sessionCookies(for: "baidu.com") {
                if cookies[name] == nil || name == "BDUSS" || name == "STOKEN" {
                    cookies[name] = value
                }
            }
            let candidate = Self.formatCookies(cookies)
            if let bduss = cookies["BDUSS"], bduss.count >= 32 {
                if try await baiduCookieIsValid(candidate) {
                    return await withSTOKEN(cookies: cookies, cookie: candidate)
                }
                lastError = "qrbdusslogin 返回的 BDUSS 校验未通过"
            } else {
                lastError = "qrbdusslogin 未下发 BDUSS（仅拿到 \(cookies.keys.sorted().joined(separator: ","))）"
            }
        }

        // 兜底：部分场景下 channel_v.v 已经是正式 BDUSS
        let direct = "BDUSS=\(credential)"
        if credential.count >= 100 {
            let valid = (try? await baiduCookieIsValid(direct)) == true
            if valid {
                return await withSTOKEN(cookies: ["BDUSS": credential], cookie: direct)
            }
        }
        throw LibraryError.badResponse(lastError)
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
