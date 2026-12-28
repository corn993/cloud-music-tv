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

/// AVPlayer 无法直接给请求加 User-Agent，而百度网盘 >20MB 的文件要求 pan.baidu.com UA。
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
        if let dr = loadingRequest.dataRequest, dr.requestsData {
            let start = dr.requestedOffset
            let length = Int64(dr.requestedLength)
            if length > 0 {
                req.setValue("bytes=\(start)-\(start + length - 1)", forHTTPHeaderField: "Range")
            }
        }
        let task = session.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            defer {
                self.tasks.removeValue(forKey: loadingRequest)
            }
            if let error = error {
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let http = response as? HTTPURLResponse else {
                loadingRequest.finishLoading(with: LibraryError.badResponse("无有效响应"))
                return
            }
            if http.statusCode >= 400 {
                loadingRequest.finishLoading(with: LibraryError.badResponse("HTTP \(http.statusCode)"))
                return
            }
            if let info = loadingRequest.contentInformationRequest {
                info.contentType = http.mimeType ?? "audio/mpeg"
                info.contentLength = http.expectedContentLength
                info.isByteRangeAccessSupported = (http.statusCode == 206 || http.value(forHTTPHeaderField: "Accept-Ranges") != nil)
            }
            loadingRequest.response = http
            if let data = data, let dr = loadingRequest.dataRequest {
                dr.respond(with: data)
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

    private var player: AVPlayer?
    private var loader: StreamingResourceLoader?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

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
        player?.pause()
    }

    func play(_ track: Track, queue: [Track]? = nil) {
        if let q = queue { self.queue = q }
        errorMessage = nil
        isLoading = true
        current = track
        Task { @MainActor in
            do {
                let (url, headers) = try await CloudDriveAPI.shared.downloadURL(for: track.item)
                self.startPlayback(realURL: url, headers: headers)
            } catch {
                self.isLoading = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func startPlayback(realURL: URL, headers: [String: String]) {
        if let timeObserver = timeObserver { player?.removeTimeObserver(timeObserver) }
        player?.pause()
        let (asset, loader) = StreamingResourceLoader.makeAsset(realURL: realURL, headers: headers)
        self.loader = loader
        let item = AVPlayerItem(asset: asset)
        let p = AVPlayer(playerItem: item)
        player = p
        currentTime = 0
        duration = 0
        p.play()
        isPlaying = true
        isLoading = false
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            self?.currentTime = time.seconds
            if let d = p.currentItem?.duration.seconds, d.isFinite && d > 0 {
                self?.duration = d
            }
        }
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
