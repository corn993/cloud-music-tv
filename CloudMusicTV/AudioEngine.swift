import Foundation
import AVFoundation
import UniformTypeIdentifiers
import UIKit

enum RepeatMode: String, CaseIterable {
    case off, all, one

    var title: String {
        switch self {
        case .off: return "不循环"
        case .all: return "列表循环"
        case .one: return "单曲循环"
        }
    }
}

/// 把扩展名映射为 AVFoundation 要求的 UTI（不是 MIME）
enum AudioUTI {
    static func forExtension(_ ext: String) -> String {
        switch ext.lowercased() {
        case "mp3": return "public.mp3"
        case "m4a", "m4b", "aac": return "com.apple.mpeg4.audio.mp4a"
        case "flac": return "org.xiph.flac"
        case "wav": return "com.microsoft.waveform-audio"
        case "aiff", "aif": return "public.aiff-audio"
        case "ogg": return "org.xiph.ogg-audio"
        case "opus": return "org.xiph.opus"
        case "mp2": return "public.mpeg-2-audio"
        default: return "public.audio"
        }
    }
}

/// AVPlayer 无法直接给请求加 User-Agent，而百度网盘 dlink 要求 pan.baidu.com UA。
/// 通过自定义 scheme + AVAssetResourceLoaderDelegate 转发真实请求并注入请求头。
final class StreamingResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    private let realURL: URL
    private let headers: [String: String]
    private let uti: String
    private let expectedLength: Int64
    private let onDiagnostic: (String) -> Void
    private let session = URLSession(configuration: .default)
    private var tasks: [AVAssetResourceLoadingRequest: URLSessionDataTask] = [:]
    private var reportedInfo = false

    init(realURL: URL, headers: [String: String], uti: String, expectedLength: Int64,
         onDiagnostic: @escaping (String) -> Void) {
        self.realURL = realURL
        self.headers = headers
        self.uti = uti
        self.expectedLength = expectedLength
        self.onDiagnostic = onDiagnostic
        super.init()
    }

    static func makeAsset(realURL: URL, headers: [String: String], uti: String,
                          expectedLength: Int64,
                          onDiagnostic: @escaping (String) -> Void) -> (AVURLAsset, StreamingResourceLoader) {
        let loader = StreamingResourceLoader(
            realURL: realURL, headers: headers, uti: uti,
            expectedLength: expectedLength, onDiagnostic: onDiagnostic
        )
        var comps = URLComponents(string: "cloudmusictv://stream")!
        comps.queryItems = [URLQueryItem(name: "u", value: realURL.absoluteString)]
        let asset = AVURLAsset(url: comps.url!)
        asset.resourceLoader.setDelegate(loader, queue: DispatchQueue.main)
        return (asset, loader)
    }

    private func diag(_ text: String) {
        DispatchQueue.main.async { self.onDiagnostic(text) }
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        var req = URLRequest(url: realURL)
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

        let dr = loadingRequest.dataRequest
        let start: Int64 = dr?.requestedOffset ?? 0
        let requested: Int = dr?.requestedLength ?? 0
        // 限制单次 Range 长度，避免超长 Range 被百度拒绝
        let chunk: Int64 = (requested > 0)
            ? min(Int64(requested), Int64(4 * 1024 * 1024))
            : Int64(2 * 1024 * 1024)
        if let dr = dr, (dr.requestsAllDataToEndOfResource || requested > 0) {
            req.setValue("bytes=\(start)-\(start + chunk - 1)", forHTTPHeaderField: "Range")
        }
        diag("流请求 offset=\(start) length=\(requested) chunk=\(chunk)")

        let task = session.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            defer { self.tasks.removeValue(forKey: loadingRequest) }
            if let error = error {
                let ns = error as NSError
                self.diag("流请求网络失败：\(ns.domain) code=\(ns.code) \(ns.localizedDescription)")
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let http = response as? HTTPURLResponse else {
                self.diag("流请求无 HTTP 响应")
                loadingRequest.finishLoading(with: LibraryError.badResponse("无有效响应"))
                return
            }
            let body = data ?? Data()
            let snippet = String(data: body.prefix(220), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            diag("流响应 HTTP \(http.statusCode) type=\(http.mimeType ?? "-") len=\(body.count) "
                 + "range=\(http.value(forHTTPHeaderField: "Content-Range") ?? "-")")
            if http.statusCode >= 400 {
                let msg = "下载直链 HTTP \(http.statusCode)\(snippet.isEmpty ? "" : "：\(snippet)")"
                self.diag("流错误：\(msg)")
                loadingRequest.finishLoading(with: LibraryError.badResponse(msg))
                return
            }
            if body.isEmpty {
                self.diag("流错误：服务器返回空数据")
                loadingRequest.finishLoading(with: LibraryError.badResponse("下载直链返回空数据"))
                return
            }

            if let info = loadingRequest.contentInformationRequest {
                let total = Self.parseContentRangeTotal(http.value(forHTTPHeaderField: "Content-Range"))
                    ?? (self.expectedLength > 0 ? self.expectedLength : http.expectedContentLength)
                // 关键：contentType 必须是 UTI，不能是 MIME；且媒体资源必须允许字节范围访问
                let allowed = info.allowedContentTypes
                if let allowed = allowed, !allowed.isEmpty {
                    info.contentType = allowed.contains(self.uti) ? self.uti : nil
                } else {
                    info.contentType = self.uti
                }
                info.contentLength = total > 0 ? total : Int64(body.count)
                info.isByteRangeAccessSupported = true
                info.isEntireLengthAvailableOnDemand = false
                if !self.reportedInfo {
                    self.reportedInfo = true
                    self.diag("媒体信息 UTI=\(info.contentType ?? "nil(自动识别)") total=\(info.contentLength) "
                              + "byteRange=\(info.isByteRangeAccessSupported) "
                              + "allowed=\(allowed?.joined(separator: ",") ?? "nil")")
                }
            }
            // 用与 loadingRequest.url 匹配的响应对象，避免 AVFoundation 拒绝跨域 URL 的响应
            let fields: [String: String] = [
                "Content-Type": http.mimeType ?? "application/octet-stream",
                "Accept-Ranges": "bytes"
            ]
            loadingRequest.response = HTTPURLResponse(
                url: loadingRequest.request.url ?? URL(string: "cloudmusictv://stream")!,
                statusCode: http.statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: fields
            )
            if let dr = loadingRequest.dataRequest {
                if http.statusCode == 206 {
                    if !body.isEmpty { dr.respond(with: body) }
                } else {
                    // 服务器忽略 Range 返回 200：按请求 offset/length 精确切片
                    let offset = Int(clamping: max(Int64(0), dr.requestedOffset))
                    if offset < body.count {
                        let remain = body.count - offset
                        let want = dr.requestsAllDataToEndOfResource ? remain : min(remain, max(0, dr.requestedLength))
                        if want > 0 {
                            dr.respond(with: body.subdata(in: offset..<(offset + want)))
                        }
                    }
                }
            }
            loadingRequest.finishLoading()
        }
        tasks[loadingRequest] = task
        task.resume()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        tasks.removeValue(forKey: loadingRequest)?.cancel()
    }

    private static func parseContentRangeTotal(_ header: String?) -> Int64? {
        guard let header = header, let slash = header.lastIndex(of: "/") else { return nil }
        let tail = header[header.index(after: slash)...].trimmingCharacters(in: .whitespaces)
        return tail == "*" ? nil : Int64(tail)
    }
}

/// LRC 歌词解析：支持一行多个时间戳、毫米/百分秒、[offset:] 时间偏移
enum LyricParser {
    static func parse(_ text: String) -> [LyricLine] {
        var offsetMs = 0
        var lines: [LyricLine] = []
        let tagPattern = try? NSRegularExpression(pattern: "\\[(\\d{1,2}):(\\d{2})(?:[.,](\\d{1,3}))?\\]", options: [])
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("[offset:]" ) {
                let val = line.replacingOccurrences(of: "[offset:]", with: "").trimmingCharacters(in: .whitespaces)
                offsetMs = Int(val) ?? 0
                continue
            }
            guard let regex = tagPattern else { continue }
            let ns = line as NSString
            let matches = regex.matches(in: line, options: [], range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }
            let contentStart = matches.last!.range.location + matches.last!.range.length
            let content = contentStart <= ns.length ? ns.substring(from: contentStart).trimmingCharacters(in: .whitespaces) : ""
            for m in matches {
                let min = Int(ns.substring(with: m.range(at: 1))) ?? 0
                let sec = Int(ns.substring(with: m.range(at: 2))) ?? 0
                var frac = 0
                if m.numberOfRanges > 3 && m.range(at: 3).location != NSNotFound {
                    let s = ns.substring(with: m.range(at: 3))
                    frac = Int(s.padding(toLength: 3, withPad: "0", startingAt: 0)) ?? 0
                }
                let time = Double(min * 60 + sec) + Double(frac) / 1000.0 - Double(offsetMs) / 1000.0
                if time >= 0 {
                    lines.append(LyricLine(time: time, text: content))
                }
            }
        }
        lines.sort { $0.time < $1.time }
        return lines
    }
}

final class AudioEngine: ObservableObject {
    static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "aac", "flac", "wav", "alac", "ogg", "opus", "aiff", "mp2", "m4b"
    ]

    @Published var current: Track?
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var queue: [Track] = []
    @Published var shuffle = false
    @Published var repeatMode: RepeatMode = .all
    @Published var errorMessage: String?
    /// 播放诊断日志，红字区直接展示，便于定位具体失败原因
    @Published var diagnosticLog: [String] = []
    @Published var isLoading = false
    @Published var lyrics: [LyricLine] = []
    @Published var currentLyricIndex: Int = -1
    @Published var artworkImage: UIImage?

    private var player: AVPlayer?
    private var loader: StreamingResourceLoader?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var playGeneration = 0

    init() {
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] _ in
            self?.handleEnded()
        }
    }

    deinit {
        if let timeObserver = timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver = endObserver { NotificationCenter.default.removeObserver(endObserver) }
        statusObservation?.invalidate()
        player?.pause()
    }

    private func log(_ text: String) {
        diagnosticLog.append(text)
        if diagnosticLog.count > 30 { diagnosticLog.removeFirst(diagnosticLog.count - 30) }
    }

    func play(_ track: Track, queue: [Track]? = nil) {
        if let q = queue { self.queue = q }
        playGeneration += 1
        let gen = playGeneration
        errorMessage = nil
        diagnosticLog = []
        isLoading = true
        isPlaying = false
        current = track
        currentTime = 0
        duration = 0
        lyrics = []
        currentLyricIndex = -1
        artworkImage = nil
        log("曲目：\(track.name)｜\(track.item.lowercaseExtension.uppercased())｜\(track.size) 字节｜fs_id=\(track.item.id)")
        Task { @MainActor in
            do {
                let (url, headers) = try await CloudDriveAPI.shared.downloadURL(for: track.item) { [weak self] msg in
                    Task { @MainActor in self?.log(msg) }
                }
                guard gen == self.playGeneration else { return }
                self.startPlayback(realURL: url, headers: headers, track: track)
                // 本地同名 .lrc 优先；没有时按设置里的歌词 API 获取
                let local = await self.loadLyricText(for: track)
                if let local = local, !local.isEmpty {
                    if gen == self.playGeneration {
                        self.lyrics = LyricParser.parse(local)
                        self.updateLyricIndex()
                    }
                } else if let remote = await MetadataService.shared.lyrics(for: track),
                          gen == self.playGeneration {
                    self.lyrics = LyricParser.parse(remote)
                    self.updateLyricIndex()
                }
                // 本地封面优先；缺失时用封面 API 补齐
                if track.artworkURL == nil, let img = await MetadataService.shared.artwork(for: track),
                   gen == self.playGeneration {
                    self.artworkImage = img
                }
            } catch {
                guard gen == self.playGeneration else { return }
                self.isLoading = false
                self.log("获取直链失败：\(error.localizedDescription)")
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func retry() {
        guard let track = current else { return }
        play(track)
    }

    private func loadLyricText(for track: Track) async -> String? {
        guard let fsid = track.lyricFSID, !fsid.isEmpty else { return nil }
        return try? await CloudDriveAPI.shared.downloadLyric(fsID: fsid)
    }

    private func startPlayback(realURL: URL, headers: [String: String], track: Track) {
        let gen = playGeneration
        if let timeObserver = timeObserver { player?.removeTimeObserver(timeObserver) }
        statusObservation?.invalidate()
        player?.pause()
        let uti = AudioUTI.forExtension(track.item.lowercaseExtension)
        let (asset, loader) = StreamingResourceLoader.makeAsset(
            realURL: realURL,
            headers: headers,
            uti: uti,
            expectedLength: track.size,
            onDiagnostic: { [weak self] text in
                guard let self = self, self.playGeneration == gen else { return }
                self.log(text)
            }
        )
        self.loader = loader
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 5
        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = false
        player = p
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                guard self.playGeneration == gen else { return }
                if item.status == .failed {
                    self.isLoading = false
                    self.isPlaying = false
                    let err = self.describe(item.error)
                    self.log("AVPlayerItem.failed：\(err)")
                    self.errorMessage = err
                } else if item.status == .readyToPlay {
                    self.isLoading = false
                    self.log("AVPlayerItem.readyToPlay")
                }
            }
        }
        currentTime = 0
        duration = 0
        p.play()
        isPlaying = true
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.3, preferredTimescale: 600), queue: .main) { [weak self] time in
            guard let self = self else { return }
            self.currentTime = time.seconds
            if let d = p.currentItem?.duration.seconds, d.isFinite && d > 0 {
                self.duration = d
            }
            self.updateLyricIndex()
        }
    }

    /// 把 AVError 的 code、domain、原因全部转成可读文字，便于红字诊断
    private func describe(_ error: Error?) -> String {
        guard let error = error else { return "无法加载音频（未返回具体错误）" }
        let ns = error as NSError
        var parts: [String] = []
        if ns.domain == AVFoundationErrorDomain {
            switch ns.code {
            case -11800: parts.append("AVErrorUnknown：媒体数据无法解析")
            case -11820: parts.append("AVErrorFileTypeNotSupported：文件格式/类型不受支持")
            case -11828: parts.append("AVErrorContentIsNotPlayable：内容不可播放")
            case -11850: parts.append("AVErrorNetworkTimedOut：网络超时")
            case -11819: parts.append("AVErrorDecodeFailed：解码失败")
            default: parts.append("AVError \(ns.code)")
            }
        } else {
            parts.append("\(ns.domain) code=\(ns.code)")
        }
        if let reason = ns.localizedFailureReason, !reason.isEmpty { parts.append(reason) }
        parts.append(ns.localizedDescription)
        return parts.joined(separator: "｜")
    }

    private func updateLyricIndex() {
        guard !lyrics.isEmpty else { currentLyricIndex = -1; return }
        var idx = -1
        for (i, line) in lyrics.enumerated() {
            if line.time <= currentTime + 0.15 { idx = i } else { break }
        }
        if idx != currentLyricIndex { currentLyricIndex = idx }
    }

    func toggle() {
        guard let player = player else {
            if let t = current { play(t) }
            return
        }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    func seek(to seconds: Double) {
        guard let player = player else { return }
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: time)
        currentTime = max(0, seconds)
        updateLyricIndex()
    }

    func next(auto: Bool = false) {
        guard !queue.isEmpty else { return }
        if auto && repeatMode == .one, let t = current {
            play(t)
            return
        }
        var idx = 0
        if let c = current, let found = queue.firstIndex(where: { $0.id == c.id }) {
            idx = found + 1
        }
        if idx >= queue.count {
            if repeatMode == .off && auto {
                isPlaying = false
                player?.pause()
                return
            }
            idx = 0
        }
        if shuffle && queue.count > 1 {
            idx = Int.random(in: 0..<queue.count)
        }
        play(queue[idx])
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 { seek(to: 0); return }
        var idx = 0
        if let c = current, let found = queue.firstIndex(where: { $0.id == c.id }) {
            idx = max(0, found - 1)
        }
        play(queue[idx])
    }

    private func handleEnded() {
        DispatchQueue.main.async { [weak self] in
            self?.next(auto: true)
        }
    }
}
