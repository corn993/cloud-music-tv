import Foundation
import UIKit
import CoreImage

/// 百度网盘开放平台官方设备码授权引擎（专为 TV 等弱输入设备设计）。
/// 全程直连百度官方 openapi / xpan 接口，不经过 OpenList 或任何自建服务器。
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

    private var pollTask: Task<Void, Never>?
    private var baiduDeviceCode: String?
    private var baiduInterval: TimeInterval = 5
    private var generation = 0
    private var pollCount = 0
    private var lastPollNote: String = ""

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
                try await startBaidu(gen: gen)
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
                let interval: TimeInterval = self.baiduInterval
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
        lastPollNote = ""
        detail = "等待手机授权…授权码：\(device.userCode)（正在轮询授权状态）"
        schedulePoll(gen: gen)
    }

    // MARK: - 轮询扫码状态（网络异常不中断，持续检查直到确认）

    private func pollOnce(gen: Int) async {
        guard gen == generation else { return }
        pollCount += 1
        do {
            try await pollBaidu(gen: gen)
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
                updateWaitingDetail(count: pollCount)
            }
        }
    }

    private func updateWaitingDetail(count: Int) {
        let note = lastPollNote.isEmpty ? "正在轮询授权状态" : lastPollNote
        if let uc = userCode {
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
}
