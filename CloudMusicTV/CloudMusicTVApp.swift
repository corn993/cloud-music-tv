import SwiftUI

@main
struct CloudMusicTVApp: App {
    @StateObject private var audio = AudioEngine()
    @StateObject private var store = LibraryStore()

    var body: some Scene {
        WindowGroup {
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
