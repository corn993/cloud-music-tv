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

    var favoriteTracks: [Track] {
        TokenStore.shared.favoriteTracks
    }

    func refreshAccounts() {
        accounts = TokenStore.shared.accounts
    }

    func onLoggedIn(_ account: Account) {
        TokenStore.shared.save(account)
        refreshAccounts()
        status = "\(account.provider.title) 登录成功，正在扫描歌曲…"
        errorMessage = nil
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
            self.status = found.isEmpty ? "未找到音频文件（支持 mp3 / m4a / flac / wav 等）" : "共 \(found.count) 首歌曲"
        }
    }
}
