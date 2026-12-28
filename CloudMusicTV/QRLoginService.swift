import Foundation
import UIKit
import CoreImage

/// 百度网盘 / 阿里云盘官方二维码登录引擎。
/// 全程直连网盘官方 passport 接口，不经过 OpenList 或任何自建服务器。
final class QRLoginService: ObservableObject {
    enum Status {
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

    var onSuccess: ((Account) -> Void)?

    private let session = URLSession(configuration: .default)
    private var pollTimer: Timer?
    private var baiduSign: String = ""
    private var aliCK: String = ""
    private var aliT: String = ""
    private var isPolling = false
    private var generation = 0

    private static let pcUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

    deinit { cancel() }

    // MARK: - 启动 / 取消

    func start(provider: Provider) {
        cancel()
        self.provider = provider
        self.status = .requesting
        self.detail = "正在获取 \(provider.title) 登录二维码…"
        self.qrImage = nil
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
        pollTimer?.invalidate()
        pollTimer = nil
        isPolling = false
        status = .idle
        qrImage = nil
        detail = ""
    }

    private func schedulePoll(gen: Int) {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.pollOnce(gen: gen)
        }
    }

    // MARK: - 二维码生成

    private func startBaidu(gen: Int) async throws {
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        let url = URL(string: "https://passport.baidu.com/v2/api/getqrcode?lp=pc&qrloginfrom=pc&apiver=v3&tt=\(ms)&tpl=netdisk")!
        var req = URLRequest(url: url)
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
        let (data, _) = try await session.data(for: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let errno = obj["errno"] as? Int, errno == 0,
              let sign = obj["sign"] as? String, !sign.isEmpty,
              let img = obj["imgurl"] as? String, !img.isEmpty else {
            throw LibraryError.badResponse("百度网盘二维码接口返回异常")
        }
        let imgURL = img.hasPrefix("http") ? img : "https://" + img
        var imgReq = URLRequest(url: URL(string: imgURL)!)
        imgReq.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        imgReq.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
        let (imgData, _) = try await session.data(for: imgReq)

        guard gen == generation else { return }
        baiduSign = sign
        qrImage = UIImage(data: imgData)
        status = .waiting
        detail = "用「百度网盘 App」或「百度 App」扫描二维码，并在手机上确认登录"
        schedulePoll(gen: gen)
    }

    private func startAliyun(gen: Int) async throws {
        let url = URL(string: "https://passport.aliyundrive.com/newlogin/qrcode/generate.do?appName=aliyun_drive&fromSite=52&appEntrance=web&isMobile=false&lang=zh_CN&returnUrl=&bizParams=&_bx-v=2.2.3")!
        var req = URLRequest(url: url)
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.alipan.com/", forHTTPHeaderField: "Referer")
        let (data, _) = try await session.data(for: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = obj["content"] as? [String: Any],
              content["success"] as? Bool == true,
              let item = content["data"] as? [String: Any],
              let codeContent = item["codeContent"] as? String, !codeContent.isEmpty,
              let ck = item["ck"] as? String, !ck.isEmpty,
              let t = item["t"] else {
            throw LibraryError.badResponse("阿里云盘二维码接口返回异常")
        }
        guard gen == generation else { return }
        aliCK = ck
        aliT = "\(t)"
        qrImage = Self.qrImage(from: codeContent)
        status = .waiting
        detail = "用「阿里云盘 App」扫描二维码，并在手机上点「确认登录」"
        schedulePoll(gen: gen)
    }

    // MARK: - 轮询扫码状态

    private func pollOnce(gen: Int) {
        guard !isPolling else { return }
        isPolling = true
        Task { @MainActor in
            defer { isPolling = false }
            do {
                switch provider {
                case .baidu: try await pollBaidu(gen: gen)
                case .aliyun: try await pollAliyun(gen: gen)
                }
            } catch {
                if let urlErr = error as? URLError, urlErr.code == .timedOut {
                    return // 百度 unicast 长轮询超时属正常等待
                }
                if gen == generation {
                    status = .failed(error.localizedDescription)
                    detail = error.localizedDescription
                    pollTimer?.invalidate()
                    pollTimer = nil
                }
            }
        }
    }

    private func pollBaidu(gen: Int) async throws {
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        let url = URL(string: "https://passport.baidu.com/channel/unicast?channel_id=\(baiduSign)&tpl=netdisk&apiver=v3&tt=\(ms)&_=\(ms)")!
        var req = URLRequest(url: url)
        req.timeoutInterval = 25
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
        let (data, _) = try await session.data(for: req)
        let text = String(data: data, encoding: .utf8) ?? ""
        guard gen == generation else { return }

        guard let brace = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), brace < end,
              let obj = try? JSONSerialization.jsonObject(with: Data(text[brace...end].utf8)) as? [String: Any] else {
            return // 等待中或长轮询超时
        }
        let errno = obj["errno"] as? Int ?? 1
        if errno == 1 { return }
        if errno != 0 {
            status = .expired
            detail = "二维码已过期或被取消，请点「重新生成二维码」"
            pollTimer?.invalidate(); pollTimer = nil
            return
        }
        var channel: [String: Any]?
        if let s = obj["channel_v"] as? String, let d = s.data(using: .utf8) {
            channel = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])
        } else {
            channel = obj["channel_v"] as? [String: Any]
        }
        guard let ch = channel else { return }
        let st = ch["status"] as? Int ?? -1
        if st == 1 {
            status = .scanned
            detail = "已扫码，请在手机上点「确认登录」"
            return
        }
        if st == 2 {
            status = .expired
            detail = "二维码已过期或被取消，请点「重新生成二维码」"
            pollTimer?.invalidate(); pollTimer = nil
            return
        }
        if st == 0, let credential = ch["v"] as? String, !credential.isEmpty {
            pollTimer?.invalidate(); pollTimer = nil
            status = .confirmed
            detail = "百度网盘登录成功，正在读取曲库…"
            let cookie = try await exchangeBaiduCookie(credential: credential)
            guard gen == generation else { return }
            let account = Account(provider: .baidu, refreshToken: cookie, accessToken: "", driveID: nil, updatedAt: Date())
            TokenStore.shared.save(account)
            onSuccess?(account)
        }
    }

    /// 用临时 bdussd 换取正式 BDUSS / STOKEN Cookie
    private func exchangeBaiduCookie(credential: String) async throws -> String {
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        let u = "https://pan.baidu.com/disk/main"
        let q = "v=\(ms)&bduss=\(Self.encode(credential))&u=\(Self.encode(u))&loginVersion=v4&qrcode=1&tpl=netdisk&apiver=v3"
        let url = URL(string: "https://passport.baidu.com/v3/login/main/qrbdusslogin?" + q)!
        var req = URLRequest(url: url)
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw LibraryError.badResponse("百度登录换取 Cookie 失败")
        }
        var cookies = Self.parseCookies(from: http)
        if cookies["BDUSS"] == nil {
            if let stored = session.configuration.httpCookieStorage?.cookies(for: URL(string: "https://pan.baidu.com")!) {
                for c in stored where c.name == "BDUSS" || c.name == "STOKEN" {
                    cookies[c.name] = c.value
                }
            }
        }
        guard let bduss = cookies["BDUSS"], !bduss.isEmpty else {
            throw LibraryError.badResponse("百度已确认登录但未取得 BDUSS，请重试")
        }
        if cookies["STOKEN"] == nil {
            // 补充 STOKEN
            let statusURL = URL(string: "https://pan.baidu.com/api/loginStatus?clienttype=0&app_id=250528&web=1")!
            var sreq = URLRequest(url: statusURL)
            sreq.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
            sreq.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
            sreq.setValue(Self.formatCookies(cookies), forHTTPHeaderField: "Cookie")
            if let (_, sresp) = try? await session.data(for: sreq), let sh = sresp as? HTTPURLResponse {
                for (k, v) in Self.parseCookies(from: sh) { cookies[k] = v }
            }
        }
        return Self.formatCookies(cookies)
    }

    private func pollAliyun(gen: Int) async throws {
        let url = URL(string: "https://passport.aliyundrive.com/newlogin/qrcode/query.do?appName=aliyun_drive&fromSite=52&_bx-v=2.2.3")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.pcUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://passport.aliyundrive.com/", forHTTPHeaderField: "Referer")
        let body = "t=\(Self.encode(aliT))&ck=\(Self.encode(aliCK))&appName=aliyun_drive&appEntrance=web&isMobile=false&lang=zh_CN&returnUrl=&fromSite=52&bizParams=&navlanguage=zh-CN&navPlatform=MacIntel"
        req.httpBody = Data(body.utf8)
        let (data, _) = try await session.data(for: req)
        guard gen == generation else { return }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = obj["content"] as? [String: Any],
              let item = content["data"] as? [String: Any] else { return }
        let st = (item["qrCodeStatus"] as? String ?? "").uppercased()
        if st == "NEW" { return }
        if st == "SCANED" || st == "SCANNED" {
            status = .scanned
            detail = "已扫码，请在阿里云盘 App 点「确认登录」"
            return
        }
        if st == "EXPIRED" || st == "CANCELED" {
            status = .expired
            detail = "二维码已过期或被取消，请点「重新生成二维码」"
            pollTimer?.invalidate(); pollTimer = nil
            return
        }
        if st == "CONFIRMED" {
            pollTimer?.invalidate(); pollTimer = nil
            guard let bizExt = item["bizExt"] as? String,
                  let refresh = Self.extractAliRefreshToken(from: bizExt), !refresh.isEmpty else {
                throw LibraryError.badResponse("阿里云盘已确认登录但未解析到 Refresh Token")
            }
            status = .confirmed
            detail = "阿里云盘登录成功，正在读取曲库…"
            var account = Account(provider: .aliyun, refreshToken: refresh, accessToken: "", driveID: nil, updatedAt: Date())
            account = try await CloudDriveAPI.shared.refresh(account: account)
            guard gen == generation else { return }
            TokenStore.shared.save(account)
            onSuccess?(account)
        }
    }

    // MARK: - 工具

    static func qrImage(from text: String) -> UIImage? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        return UIImage(ciImage: scaled)
    }

    static func extractAliRefreshToken(from bizExtBase64: String) -> String? {
        guard let raw = Data(base64Encoded: bizExtBase64.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        let texts = [String(data: raw, encoding: .utf8), String(data: raw, encoding: .isoLatin1)].compactMap { $0 }
        for text in texts {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { continue }
            if let pds = obj["pds_login_result"] as? [String: Any],
               let rt = pds["refreshToken"] as? String, rt.count >= 16 {
                return rt
            }
            if let rt = (obj["refreshToken"] as? String) ?? (obj["refresh_token"] as? String), rt.count >= 16 {
                return rt
            }
        }
        return nil
    }

    private static func parseCookies(from response: HTTPURLResponse) -> [String: String] {
        let fields = response.allHeaderFields as? [String: String] ?? [:]
        var result: [String: String] = [:]
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: response.url ?? URL(string: "https://pan.baidu.com")!) {
            result[cookie.name] = cookie.value
        }
        return result
    }

    private static func formatCookies(_ cookies: [String: String]) -> String {
        cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    private static func encode(_ text: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}
