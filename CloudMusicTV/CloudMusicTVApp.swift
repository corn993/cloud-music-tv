import SwiftUI

/// 真机崩溃捕获：把 NSException / 致命信号写入缓存，下次启动屏显堆栈便于定位
private let kTVAppCrashPath: String = {
    let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    return dir.appendingPathComponent("codatv_stable_last_crash.txt").path
}()

private func tvAppHandleException(_ exception: NSException) {
    let text = """
    NSException: \(exception.name.rawValue)
    Reason: \(exception.reason ?? "(none)")
    Stack:
    \(exception.callStackSymbols.joined(separator: "\n"))
    """
    try? text.write(toFile: kTVAppCrashPath, atomically: true, encoding: .utf8)
}

private enum TVAppCrashGuard {
    static let installed: Bool = {
        NSSetUncaughtExceptionHandler(tvAppHandleException)
        for sig in [SIGABRT, SIGSEGV, SIGILL, SIGBUS, SIGTRAP] {
            signal(sig, { s in
                let fd = open(kTVAppCrashPath, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
                if fd >= 0 {
                    let header = "Signal: \(s)\nBacktrace:\n"
                    _ = header.withCString { Darwin.write(fd, $0, strlen($0)) }
                    var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 48)
                    let count = backtrace(&frames, 48)
                    backtrace_symbols_fd(&frames, Int32(count), fd)
                    close(fd)
                }
                signal(s, SIG_DFL)
                raise(s)
            })
        }
        return true
    }()

    static func consume() -> String? {
        _ = installed
        guard let text = try? String(contentsOfFile: kTVAppCrashPath, encoding: .utf8),
              !text.isEmpty else { return nil }
        try? FileManager.default.removeItem(atPath: kTVAppCrashPath)
        return text
    }
}

@main
struct CloudMusicTVApp: App {
    @StateObject private var audio = AudioEngine()
    @StateObject private var store = LibraryStore()
    @State private var crashText: String? = TVAppCrashGuard.consume()

    var body: some Scene {
        WindowGroup {
            if let crashText {
                TVAppCrashReportView(text: crashText, onDismiss: { self.crashText = nil })
            } else {
                RootView()
                    .environmentObject(audio)
                    .environmentObject(store)
                    .onAppear {
                        if !store.accounts.isEmpty {
                            store.scan()
                        }
                    }
            }
        }
    }
}

private struct TVAppCrashReportView: View {
    let text: String
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Coda TV 上次启动异常信息").font(.title2.weight(.bold))
            Text("请把此页截图发给开发者，用于定位闪退原因：")
                .font(.footnote).foregroundStyle(.secondary)
            ScrollView {
                Text(text)
                    .font(.system(size: 14, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("继续进入应用", action: onDismiss)
                .buttonStyle(.plain)
                .padding(.horizontal, 24).padding(.vertical, 12)
                .background(Color.white, in: Capsule())
                .foregroundStyle(.black)
        }
        .padding(40)
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
    }
}

final class LibraryStore: ObservableObject {
    @Published var accounts: [Account] = TokenStore.shared.accounts
    @Published var tracks: [Track] = []
    @Published var status: String = ""
    @Published var isScanning = false
    @Published var errorMessage: String?
    /// 统一的登录 / 音乐目录选择流程，避免全屏覆盖互相冲突
    @Published var activeFlow: AppFlow?
    @Published var showFlow = false
    /// 进入目录页时携带的凭据诊断信息（手机已确认但换取凭据失败时显示）
    @Published var folderPickerError: String?

    var favoriteTracks: [Track] {
        TokenStore.shared.favoriteTracks
    }

    func musicFolders(for provider: Provider) -> [MusicFolder] {
        TokenStore.shared.musicFolders(for: provider)
    }

    func refreshAccounts() {
        accounts = TokenStore.shared.accounts
    }

    func openFlow(_ flow: AppFlow) {
        activeFlow = flow
        showFlow = true
    }

    func closeFlow() {
        showFlow = false
        activeFlow = nil
        folderPickerError = nil
    }

    func onLoggedIn(_ account: Account) {
        TokenStore.shared.save(account)
        refreshAccounts()
        status = "\(account.provider.title) 登录成功，请选择音乐目录"
        errorMessage = nil
        folderPickerError = nil
        // 在同一全屏覆盖内切换为目录选择，保证扫码成功后必定进入下一步
        activeFlow = .folders(account.provider)
        showFlow = true
    }

    /// 手机已确认登录但换取凭据失败：仍切换到目录页，把具体原因显示出来，方便重试
    func onConfirmedWithoutCredentials(_ provider: Provider, message: String) {
        refreshAccounts()
        status = "\(provider.title) 已确认登录，凭据待处理"
        folderPickerError = message
        activeFlow = .folders(provider)
        showFlow = true
    }

    func finishFolderSelection() {
        closeFlow()
        scan()
    }

    func disconnect(_ provider: Provider) {
        TokenStore.shared.remove(provider)
        refreshAccounts()
        tracks.removeAll { $0.provider == provider }
        status = "已断开 \(provider.title)"
    }

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        errorMessage = nil
        status = "正在扫描网盘歌曲…"
        Task { @MainActor in
            let found = await CloudDriveAPI.shared.scanLibrary { text in
                Task { @MainActor in self.status = text }
            }
            self.tracks = found
            self.isScanning = false
            if found.isEmpty {
                self.status = TokenStore.shared.musicFolders(for: .baidu).isEmpty
                    ? "尚未添加音乐目录，不扫描全盘；请到「设置 → 音乐目录」添加"
                    : "已添加目录内未找到音频文件（支持 mp3 / m4a / flac / wav 等）"
            } else {
                self.status = "共 \(found.count) 首歌曲"
            }
        }
    }
}

enum AppFlow: Identifiable {
    case login(Provider)
    case folders(Provider)

    var id: String {
        switch self {
        case .login(let p): return "login-\(p.rawValue)"
        case .folders(let p): return "folders-\(p.rawValue)"
        }
    }
}
