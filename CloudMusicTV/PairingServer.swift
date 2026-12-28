import Foundation
import Network
import CoreImage
import UIKit
import Darwin

/// tvOS 无文本输入控件，也不支持摄像头扫码。
/// 因此在 App 前台启动一个仅局域网可见的微型 HTTP 服务，并在电视上显示配对二维码；
/// 手机扫码打开网页完成网盘授权并把 Refresh Token 提交回 Apple TV。
final class PairingServer {
    static let shared = PairingServer()

    let port: UInt16 = 8899
    private var listener: NWListener?
    private var onToken: ((Provider, String) -> Void)?

    var pairURL: String? {
        guard let ip = Self.localIPv4() else { return nil }
        return "http://\(ip):\(port)/pair"
    }

    func start(onToken: @escaping (Provider, String) -> Void) {
        self.onToken = onToken
        guard listener == nil else { return }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let l = try NWListener(using: .tcp, on: nwPort)
            l.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            l.stateUpdateHandler = { state in
                if case .failed(let err) = state {
                    NSLog("PairingServer failed: \(err)")
                }
            }
            l.start(queue: DispatchQueue(label: "cloudmusictv.pair"))
            listener = l
        } catch {
            NSLog("PairingServer start error: \(error)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: - 极简 HTTP 处理

    private func handle(_ connection: NWConnection) {
        connection.start(queue: DispatchQueue(label: "cloudmusictv.conn"))
        var buffer = Data()
        func readMore() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
                guard let self = self else { return }
                if let data = data { buffer.append(data) }
                let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8))
                if let end = headerEnd {
                    let headerText = String(data: buffer.prefix(end.lowerBound), encoding: .utf8) ?? ""
                    let lines = headerText.components(separatedBy: "\r\n")
                    let first = lines.first ?? ""
                    let parts = first.components(separatedBy: " ")
                    let method = parts.first ?? "GET"
                    let target = parts.count > 1 ? parts[1] : "/"
                    var contentLength = 0
                    for line in lines.dropFirst() {
                        if line.lowercased().hasPrefix("content-length:") {
                            contentLength = Int(Array(line.components(separatedBy: ":").dropFirst()).joined(separator: ":").trimmingCharacters(in: .whitespaces)) ?? 0
                        }
                    }
                    let bodyStart = end.upperBound
                    if buffer.count >= bodyStart + contentLength {
                        let body = String(data: buffer[bodyStart..<(bodyStart + contentLength)], encoding: .utf8) ?? ""
                        let (status, contentType, payload) = self.route(method: method, target: target, body: body)
                        let response = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType); charset=utf-8\r\nContent-Length: \(payload.utf8.count)\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\n\r\n\(payload)"
                        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                            connection.cancel()
                        })
                        return
                    }
                }
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    readMore()
                }
            }
        }
        readMore()
    }

    private func route(method: String, target: String, body: String) -> (String, String, String) {
        if target.hasPrefix("/pair") {
            return ("200 OK", "text/html", Self.pairHTML())
        }
        if target.hasPrefix("/submit") && method == "POST" {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
                  let providerRaw = obj["provider"] as? String,
                  let provider = Provider(rawValue: providerRaw),
                  let token = obj["refresh_token"] as? String,
                  !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return ("400 Bad Request", "application/json", "{\"error\":\"参数不完整\"}")
            }
            onToken?(provider, token.trimmingCharacters(in: .whitespacesAndNewlines))
            return ("200 OK", "application/json", "{\"ok\":true,\"message\":\"授权已提交到 Apple TV\"}")
        }
        if target.hasPrefix("/health") {
            return ("200 OK", "application/json", "{\"ok\":true}")
        }
        return ("404 Not Found", "text/plain", "Not Found")
    }

    private static func pairHTML() -> String {
        """
        <!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>CloudMusicTV · 连接网盘</title>
        <style>
        body{font-family:system-ui,-apple-system,"PingFang SC",sans-serif;background:#0f1117;color:#eef1f7;margin:0;padding:20px}
        .card{max-width:600px;margin:0 auto;background:#1a1e29;border:1px solid #2a3142;border-radius:16px;padding:24px}
        h1{margin:0 0 8px;font-size:21px}.sub{color:#9aa4b8;font-size:14px;margin-bottom:18px}
        ol{padding-left:20px;line-height:1.9}a{color:#6cb6ff}
        select,input{width:100%;box-sizing:border-box;padding:12px;border-radius:8px;border:1px solid #384259;background:#0f1117;color:#fff;font-size:14px;margin:6px 0}
        button{background:#2f81f7;color:#fff;border:0;border-radius:8px;padding:12px 22px;font-size:15px;font-weight:600;cursor:pointer}
        .msg{margin-top:14px;padding:12px;border-radius:8px;display:none;font-size:14px}
        .ok{background:#123322;color:#7ee2a8}.bad{background:#3a1b1b;color:#ff9b9b}
        .hint{color:#8b95a9;font-size:12px;margin-top:14px}
        </style></head><body><div class="card">
        <h1>连接网盘到 Apple TV</h1>
        <div class="sub">全程在 Apple TV 本机完成，不经过 NAS 或任何自建服务器</div>
        <ol>
          <li>手机打开 <a href="https://api.oplist.org/" target="_blank">OpenList 令牌获取工具</a></li>
          <li>选择「百度网盘 验证登录 / OOB 验证」或「阿里云盘 应用登录」，勾选「使用 OpenList 提供的参数」</li>
          <li>用网盘 App 扫码授权，复制页面给出的 <b>Refresh Token（刷新令牌）</b></li>
          <li>在下方选择网盘、粘贴令牌并提交，然后回到 Apple TV</li>
        </ol>
        <select id="provider"><option value="baidu">百度网盘</option><option value="aliyun">阿里云盘</option></select>
        <input id="token" placeholder="粘贴 Refresh Token" autocomplete="off">
        <button onclick="submit()">发送到 Apple TV</button>
        <div id="msg" class="msg"></div>
        <div class="hint">Refresh Token 只保存在 Apple TV 的 Keychain 中，仅用于局域网内提交。</div>
        </div><script>
        function show(t,ok){var m=document.getElementById('msg');m.className='msg '+(ok?'ok':'bad');m.textContent=t;m.style.display='block'}
        function submit(){
          var token=document.getElementById('token').value.trim();
          if(!token){show('请先粘贴 Refresh Token',false);return}
          fetch('/submit',{method:'POST',headers:{'Content-Type':'application/json'},
            body:JSON.stringify({provider:document.getElementById('provider').value,refresh_token:token})})
          .then(function(r){return r.json()}).then(function(d){
            if(d.error){show(d.error,false)}else{show('授权成功！现在回到 Apple TV 即可浏览和播放歌曲。',true)}
          }).catch(function(e){show('提交失败：'+e,false)});
        }
        </script></body></html>
        """
    }

    // MARK: - 工具

    static func qrImage(from text: String) -> UIImage? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        return UIImage(ciImage: scaled)
    }

    static func localIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            if (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0,
               let addr = current.pointee.ifa_addr, addr.pointee.sa_family == AF_INET {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let len = socklen_t(MemoryLayout<sockaddr_in>.size)
                if getnameinfo(addr, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if ip.hasPrefix("192.168.") || ip.hasPrefix("10.") || ip.hasPrefix("172.") {
                        return ip
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return nil
    }
}
