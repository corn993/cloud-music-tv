import Foundation
import UIKit

/// 百度网盘开放平台官方 OAuth 设备码授权 + xpan 文件 API。
/// 设备码模式是百度为 TV 等弱输入设备提供的官方授权方式，无需回调服务器、无需网页 Cookie。
enum BaiduOpenPlatform {
    /// 百度网盘开放平台「tvmusic」应用凭证（AppKey = client_id，SecretKey = client_secret）
    /// 若这两个值有改动，只需替换此处两行并重新编译 IPA。
    static let appKey = "41JPJMGBs3IWRff7pUhzlUGh9vyejq32"
    static let secretKey = "ye22x6zyu5BuaZTbu1bYvjOqtBoOyxc7"

    private static let scope = "basic,netdisk"
    private static let ua = "CloudMusicTV/1.0 (tvOS)"

    struct DeviceCode: Decodable {
        let deviceCode: String
        let userCode: String
        let verificationURL: String
        let qrcodeURL: String?
        let expiresIn: Int
        let interval: Int

        enum CodingKeys: String, CodingKey {
            case deviceCode = "device_code"
            case userCode = "user_code"
            case verificationURL = "verification_url"
            case qrcodeURL = "qrcode_url"
            case expiresIn = "expires_in"
            case interval
        }
    }

    struct Token: Decodable {
        let accessToken: String
        let refreshToken: String
        let expiresIn: Int?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresIn = "expires_in"
        }

        init(accessToken: String, refreshToken: String, expiresIn: Int? = nil) {
            self.accessToken = accessToken
            self.refreshToken = refreshToken
            self.expiresIn = expiresIn
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            accessToken = (try? c.decode(String.self, forKey: .accessToken)) ?? ""
            refreshToken = (try? c.decode(String.self, forKey: .refreshToken)) ?? ""
            expiresIn = try? c.decode(Int.self, forKey: .expiresIn)
        }
    }

    /// 第 1 步：申请设备码 + 用户码 + 二维码
    static func requestDeviceCode() async throws -> DeviceCode {
        var comps = URLComponents(string: "https://openapi.baidu.com/oauth/2.0/device/code")!
        comps.queryItems = [
            URLQueryItem(name: "response_type", value: "device_code"),
            URLQueryItem(name: "client_id", value: appKey),
            URLQueryItem(name: "scope", value: scope)
        ]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 20
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LibraryError.badResponse("百度开放平台设备码接口 HTTP \(status)")
        }
        if let error = obj["error"] as? String {
            throw LibraryError.badResponse("百度开放平台设备码失败：\(error) \(obj["error_description"] ?? "")")
        }
        guard let device = try? JSONDecoder().decode(DeviceCode.self, from: data) else {
            throw LibraryError.badResponse("百度开放平台设备码响应异常：\(String(data: data, encoding: .utf8) ?? "")")
        }
        return device
    }

    /// 下载官方设备码二维码图片（兼容 http → https，并支持本地兜底）
    static func fetchQRImage(device: DeviceCode) async -> UIImage? {
        if let urlString = device.qrcodeURL, !urlString.isEmpty {
            let candidates = [
                urlString,
                urlString.replacingOccurrences(of: "http://", with: "https://")
            ]
            for text in candidates {
                guard let url = URL(string: text) else { continue }
                var req = URLRequest(url: url)
                req.timeoutInterval = 15
                req.setValue(ua, forHTTPHeaderField: "User-Agent")
                if let (data, _) = try? await URLSession.shared.data(for: req),
                   let image = UIImage(data: data) {
                    return image
                }
            }
        }
        // 兜底：把官方验证地址编码为二维码（用户可用百度 App 扫码打开授权页）
        let verify = device.verificationURL.isEmpty ? "https://openapi.baidu.com/device" : device.verificationURL
        let link = verify + (verify.contains("?") ? "&" : "?") + "code=\(device.userCode)"
        return QRLoginService.qrImage(from: link)
    }

    /// 第 2 步：轮询设备码换取 access_token / refresh_token
    /// 返回 nil 表示用户尚未确认（authorization_pending / slow_down），应继续轮询
    static func pollToken(deviceCode: String) async throws -> Token? {
        var comps = URLComponents(string: "https://openapi.baidu.com/oauth/2.0/token")!
        comps.queryItems = [
            URLQueryItem(name: "grant_type", value: "device_token"),
            URLQueryItem(name: "code", value: deviceCode),
            URLQueryItem(name: "client_id", value: appKey),
            URLQueryItem(name: "client_secret", value: secretKey)
        ]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 20
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
        let raw = String(data: data, encoding: .utf8) ?? ""
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LibraryError.badResponse("百度开放平台换取令牌响应异常（HTTP \(status)：\(raw.prefix(160))）")
        }
        if let error = obj["error"] as? String {
            switch error {
            case "authorization_pending":
                return nil
            case "slow_down":
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                return nil
            case "expired_token":
                throw LibraryError.badResponse("百度授权码已过期，请重新生成二维码")
            case "authorization_declined", "access_denied":
                throw LibraryError.badResponse("已在手机上拒绝百度授权")
            default:
                throw LibraryError.badResponse("百度开放平台换取令牌失败：\(error) \(obj["error_description"] ?? "")")
            }
        }
        guard let token = try? JSONDecoder().decode(Token.self, from: data),
              !token.accessToken.isEmpty else {
            throw LibraryError.badResponse("百度开放平台未返回 access_token（HTTP \(status)：\(raw.prefix(160))）")
        }
        return token
    }

    /// 刷新 access_token（30 天有效，refresh_token 长期有效）
    static func refreshToken(_ refresh: String) async throws -> Token {
        var comps = URLComponents(string: "https://openapi.baidu.com/oauth/2.0/token")!
        comps.queryItems = [
            URLQueryItem(name: "grant_type", value: "refresh_token"),
            URLQueryItem(name: "refresh_token", value: refresh),
            URLQueryItem(name: "client_id", value: appKey),
            URLQueryItem(name: "client_secret", value: secretKey)
        ]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 20
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LibraryError.badResponse("百度开放平台刷新令牌响应异常")
        }
        if let error = obj["error"] as? String {
            throw LibraryError.badResponse("百度开放平台刷新令牌失败：\(error) \(obj["error_description"] ?? "")")
        }
        guard let token = try? JSONDecoder().decode(Token.self, from: data),
              !token.accessToken.isEmpty else {
            throw LibraryError.badResponse("百度开放平台刷新令牌未返回 access_token")
        }
        return token
    }

    /// 判断本地保存的旧账号是否是网页 Cookie（需要重新走开放平台授权）
    static func isLegacyCookieAccount(_ account: Account) -> Bool {
        account.provider == .baidu && (account.accessToken.isEmpty || account.refreshToken.contains("BDUSS="))
    }
}
