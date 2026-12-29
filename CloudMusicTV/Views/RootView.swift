import SwiftUI

/// 顶部导航：正在播放 → 封面流 → 曲库 → 网盘 → 收藏 → 设置
enum MainTab: Int, CaseIterable, Identifiable {
    case nowPlaying = 0
    case coverFlow = 1
    case library = 2
    case browse = 3
    case favorites = 4
    case settings = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .nowPlaying: return "正在播放"
        case .coverFlow: return "封面流"
        case .library: return "曲库"
        case .browse: return "网盘"
        case .favorites: return "收藏"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .nowPlaying: return "waveform"
        case .coverFlow: return "square.stack.3d.up.fill"
        case .library: return "music.note.list"
        case .browse: return "folder.fill"
        case .favorites: return "heart.fill"
        case .settings: return "gearshape"
        }
    }
}

/// 共享路由：任意页面点按「当前正在播放的歌曲」都能跳回正在播放页，而不重新播放
final class NavRouter: ObservableObject {
    @Published var tab: MainTab = .nowPlaying

    func showNowPlaying() { tab = .nowPlaying }
    func showSettings() { tab = .settings }
}

struct RootView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @StateObject private var router = NavRouter()

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $router.tab) {
                NowPlayingView()
                    .tabItem { Label(MainTab.nowPlaying.title, systemImage: MainTab.nowPlaying.icon) }
                    .tag(MainTab.nowPlaying)

                CoverFlowView()
                    .tabItem { Label(MainTab.coverFlow.title, systemImage: MainTab.coverFlow.icon) }
                    .tag(MainTab.coverFlow)

                LibraryView()
                    .tabItem { Label(MainTab.library.title, systemImage: MainTab.library.icon) }
                    .tag(MainTab.library)

                BrowseView()
                    .tabItem { Label(MainTab.browse.title, systemImage: MainTab.browse.icon) }
                    .tag(MainTab.browse)

                FavoritesView()
                    .tabItem { Label(MainTab.favorites.title, systemImage: MainTab.favorites.icon) }
                    .tag(MainTab.favorites)

                SettingsView()
                    .tabItem { Label(MainTab.settings.title, systemImage: MainTab.settings.icon) }
                    .tag(MainTab.settings)
            }

            // 迷你播放条：其他页面随时可一键回到「正在播放」，也可直接遥控暂停/切歌
            if audio.current != nil && router.tab != .nowPlaying {
                miniPlayer
                    .padding(.horizontal, 60)
                    .padding(.bottom, 24)
            }
        }
        .background(Theme.backgroundGradient.ignoresSafeArea())
        .accentColor(Theme.accent)
        .environmentObject(router)
        .fullScreenCover(isPresented: $store.showFlow) {
            // 稳定容器：扫码页 ↔ 音乐目录选择页在同一 cover 内切换
            FlowHostView().environmentObject(store)
        }
    }

    private var miniPlayer: some View {
        HStack(spacing: 18) {
            Button { audio.toggle() } label: {
                Image(systemName: audio.isLoading ? "ellipsis.circle.fill"
                      : (audio.isPlaying ? "pause.circle.fill" : "play.circle.fill"))
                    .font(.title2)
                    .foregroundColor(Theme.accent)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(TVCircleButtonStyle(compact: true))

            Button { router.showNowPlaying() } label: {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(audio.current?.title ?? "")
                            .font(.headline)
                            .foregroundColor(Theme.text)
                            .lineLimit(1)
                        Text(audio.current?.artist.isEmpty == false ? (audio.current?.artist ?? "")
                             : (audio.current?.provider.title ?? ""))
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(audio.isLoading ? "加载中…" : timeString(audio.currentTime))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(Theme.textSecondary)
                    Image(systemName: "chevron.up")
                        .font(.caption)
                        .foregroundColor(Theme.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button { audio.next() } label: {
                Image(systemName: "forward.fill").font(.headline)
            }
            .buttonStyle(TVCircleButtonStyle(compact: true))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Theme.surface.opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
    }

    func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 统一的歌曲行：整行可聚焦点按；点当前歌曲只跳转「正在播放」，不重新播放
struct TrackRow: View {
    let track: Track
    let isCurrent: Bool
    let onPlay: () -> Void
    let onFavorite: (() -> Void)?

    var body: some View {
        HStack(spacing: 16) {
            Button(action: onPlay) {
                HStack(spacing: 20) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(isCurrent ? Theme.accent.opacity(0.22) : Theme.surfaceLight)
                            .frame(width: 92, height: 92)
                        if let urlString = track.artworkURL, let url = URL(string: urlString) {
                            AsyncImage(url: url) { phase in
                                if case .success(let image) = phase {
                                    image.resizable().scaledToFill()
                                        .frame(width: 92, height: 92)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                } else {
                                    artPlaceholder
                                }
                            }
                        } else {
                            artPlaceholder
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(isCurrent ? Theme.accent.opacity(0.75) : Theme.border, lineWidth: isCurrent ? 2 : 1)
                    )

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 10) {
                            Text(track.title)
                                .font(.headline)
                                .foregroundColor(isCurrent ? Theme.accent : Theme.text)
                                .lineLimit(1)
                            if isCurrent {
                                Text("正在播放")
                                    .font(.caption2.bold())
                                    .foregroundColor(Theme.bgTop)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Theme.accent, in: Capsule())
                            }
                        }
                        HStack(spacing: 12) {
                            if !track.artist.isEmpty { Text(track.artist) }
                            Text(track.album)
                            Text(track.provider.title)
                        }
                        .font(.subheadline)
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: isCurrent ? "waveform" : "play.circle")
                        .font(.title3)
                        .foregroundColor(isCurrent ? Theme.accent : Theme.textSecondary.opacity(0.55))
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(TVTrackRowButtonStyle(highlighted: isCurrent))

            if let onFavorite = onFavorite {
                Button(action: onFavorite) {
                    Image(systemName: TokenStore.shared.isFavorite(track.id) ? "heart.fill" : "heart")
                        .font(.title3)
                        .foregroundColor(TokenStore.shared.isFavorite(track.id) ? Theme.gold : Theme.textSecondary)
                        .frame(width: 52, height: 52)
                        .background(Theme.surface.opacity(0.7), in: Circle())
                }
                .buttonStyle(TVCircleButtonStyle(compact: true))
            }
        }
    }

    private var artPlaceholder: some View {
        ZStack {
            LinearGradient(colors: [Theme.accentDeep.opacity(0.45), Theme.surface],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: isCurrent ? "speaker.wave.2.fill" : "music.note")
                .font(.title)
                .foregroundColor(isCurrent ? Theme.accent : Theme.textSecondary)
        }
        .frame(width: 92, height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// 整行歌曲按钮样式：Apple Music 风格深灰卡片，聚焦时浅灰提亮
struct TVTrackRowButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var highlighted = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isFocused ? Color.white.opacity(0.16)
                          : (highlighted ? Theme.accent.opacity(0.12) : Theme.surface.opacity(0.65)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isFocused ? Color.white.opacity(0.28) : Color.clear,
                            lineWidth: isFocused ? 1 : 0)
            )
            .scaleEffect(isFocused ? 1.008 : 1.0)
    }
}

/// 全屏流程容器：二维码登录 ↔ 音乐目录选择，在同一呈现内动态切换
struct FlowHostView: View {
    @EnvironmentObject var store: LibraryStore

    var body: some View {
        Group {
            switch store.activeFlow {
            case .login(let provider):
                QRLoginView(provider: provider)
            case .folders(let provider):
                FolderPickerView(provider: provider)
            case .none:
                Theme.bgTop.ignoresSafeArea()
            }
        }
    }
}
