import Foundation
import AVFoundation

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

/// AVPlayer 无法直接给请求加 User-Agent，而百度网盘 dlink 要求 pan.baidu.com UA。
/// 通过自定义 scheme + AVAssetResourceLoaderDelegate 转发真实请求并注入请求头。
final class StreamingResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    private let realURL: URL
    private let headers: [String: String]
    private let session = URLSession(configuration: .default)
    private var tasks: [AVAssetResourceLoadingRequest: URLSessionDataTask] = [:]

    init(realURL: URL, headers: [String: String]) {
        self.realURL = realURL
        self.headers = headers
        super.init()
    }

    static func makeAsset(realURL: URL, headers: [String: String]) -> (AVURLAsset, StreamingResourceLoader) {
        let loader = StreamingResourceLoader(realURL: realURL, headers: headers)
        var comps = URLComponents(string: "cloudmusictv://stream")!
        comps.queryItems = [URLQueryItem(name: "u", value: realURL.absoluteString)]
        let asset = AVURLAsset(url: comps.url!)
        asset.resourceLoader.setDelegate(loader, queue: DispatchQueue.main)
        return (asset, loader)
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        var req = URLRequest(url: realURL)
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

        let dr = loadingRequest.dataRequest
        let start = dr?.requestedOffset ?? 0
        let requested = dr?.requestedLength ?? 0
        // 限制单次 Range 长度，避免 requestedLength == Int64.max 时溢出或被百度拒绝
        let chunk: Int64 = (requested > 0 && requested != Int64.max)
            ? min(requested, Int64(8 * 1024 * 1024))
            : Int64(2 * 1024 * 1024)
        if let dr = dr, (dr.requestsAllDataToEndOfResource || requested > 0) {
            req.setValue("bytes=\(start)-\(start + chunk - 1)", forHTTPHeaderField: "Range")
        }

        let task = session.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            defer { self.tasks.removeValue(forKey: loadingRequest) }
            if let error = error {
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let http = response as? HTTPURLResponse else {
                loadingRequest.finishLoading(with: LibraryError.badResponse("无有效响应"))
                return
            }
            if http.statusCode >= 400 {
                loadingRequest.finishLoading(with: LibraryError.badResponse("百度直链 HTTP \(http.statusCode)（请检查网络或重新扫码授权）"))
                return
            }
            let body = data ?? Data()
            if let info = loadingRequest.contentInformationRequest {
                let total = Self.parseContentRangeTotal(http.value(forHTTPHeaderField: "Content-Range"))
                    ?? (http.statusCode == 206 ? http.expectedContentLength + start : http.expectedContentLength)
                info.contentType = http.mimeType ?? "audio/mpeg"
                info.contentLength = total > 0 ? total : Int64(body.count)
                info.isByteRangeAccessSupported = (http.statusCode == 206 || http.value(forHTTPHeaderField: "Accept-Ranges") != nil)
            }
            loadingRequest.response = http
            if let dr = loadingRequest.dataRequest {
                if http.statusCode == 206 {
                    // 206：服务器已按 Range 返回，全部交给本次请求
                    if !body.isEmpty { dr.respond(with: body) }
                } else {
                    // 200：服务器忽略 Range 返回全量，按请求的 offset 与 length 精确切片
                    let offset = Int(clamping: max(Int64(0), dr.requestedOffset))
                    if offset < body.count {
                        let remain = body.count - offset
                        let want = dr.requestsAllDataToEndOfResource ? remain : min(remain, Int(clamping: max(Int64(0), dr.requestedLength)))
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

    /// 从 "bytes 0-2097151/12345678" 解析文件总长度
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
    @Published var isLoading = false
    @Published var lyrics: [LyricLine] = []
    @Published var currentLyricIndex: Int = -1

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

    func play(_ track: Track, queue: [Track]? = nil) {
        if let q = queue { self.queue = q }
        playGeneration += 1
        let gen = playGeneration
        errorMessage = nil
        isLoading = true
        isPlaying = false
        current = track
        currentTime = 0
        duration = 0
        lyrics = []
        currentLyricIndex = -1
        Task { @MainActor in
            do {
                let (url, headers) = try await CloudDriveAPI.shared.downloadURL(for: track.item)
                guard gen == self.playGeneration else { return }
                self.startPlayback(realURL: url, headers: headers)
                let text = await self.loadLyricText(for: track)
                if let text = text, gen == self.playGeneration {
                    self.lyrics = LyricParser.parse(text)
                    self.updateLyricIndex()
                }
            } catch {
                guard gen == self.playGeneration else { return }
                self.isLoading = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func loadLyricText(for track: Track) async -> String? {
        guard let fsid = track.lyricFSID, !fsid.isEmpty else { return nil }
        return try? await CloudDriveAPI.shared.downloadLyric(fsID: fsid)
    }

    private func startPlayback(realURL: URL, headers: [String: String]) {
        if let timeObserver = timeObserver { player?.removeTimeObserver(timeObserver) }
        statusObservation?.invalidate()
        player?.pause()
        let (asset, loader) = StreamingResourceLoader.makeAsset(realURL: realURL, headers: headers)
        self.loader = loader
        let item = AVPlayerItem(asset: asset)
        let p = AVPlayer(playerItem: item)
        player = p
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                if item.status == .failed {
                    self.isLoading = false
                    self.isPlaying = false
                    self.errorMessage = "播放失败：\(item.error?.localizedDescription ?? "无法加载音频")"
                } else if item.status == .readyToPlay {
                    self.isLoading = false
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
