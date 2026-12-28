import SwiftUI

struct RootView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @State private var showPlayer = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView {
                LibraryView()
                    .tabItem { Label("曲库", systemImage: "music.note.list") }
                BrowseView()
                    .tabItem { Label("目录", systemImage: "folder") }
                FavoritesView()
                    .tabItem { Label("收藏", systemImage: "heart") }
                SettingsView()
                    .tabItem { Label("设置", systemImage: "gearshape") }
            }

            if audio.current != nil {
                Button {
                    showPlayer = true
                } label: {
                    HStack(spacing: 24) {
                        Image(systemName: audio.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.title)
                            .foregroundColor(Theme.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(audio.current?.title ?? "")
                                .font(.headline)
                                .foregroundColor(Theme.text)
                                .lineLimit(1)
                            Text(audio.current?.artist.isEmpty == false ? audio.current!.artist : (audio.current?.provider.title ?? ""))
                                .font(.caption)
                                .foregroundColor(Theme.textSecondary)
                        }
                        Spacer()
                        Text(audio.isLoading ? "加载中…" : timeString(audio.currentTime))
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 16)
                    .background(Theme.surface.opacity(0.88), in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.accent.opacity(0.35), lineWidth: 1))
                    .padding(.horizontal, 60)
                    .padding(.bottom, 28)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Theme.bgTop)
        .accentColor(Theme.accent)
        .onChange(of: audio.current?.id) { _, newID in
            if newID != nil { showPlayer = true }
        }
        .fullScreenCover(isPresented: $showPlayer) {
            NowPlayingView().environmentObject(audio)
        }
        .fullScreenCover(isPresented: $store.showFlow) {
            // 用稳定的容器视图承载流程：SwiftUI 不会在 cover 已呈现时替换根视图类型，
            // 因此必须由容器内部订阅 store.activeFlow 才能从扫码页切换到目录选择页。
            FlowHostView().environmentObject(store)
        }
    }

    func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct TrackRow: View {
    let track: Track
    let isCurrent: Bool
    let onPlay: () -> Void
    let onFavorite: (() -> Void)?

    var body: some View {
        HStack(spacing: 20) {
            Button(action: onPlay) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(isCurrent ? Color.accentColor.opacity(0.25) : Color.white.opacity(0.08))
                        .frame(width: 96, height: 96)
                    if let urlString = track.artworkURL, let url = URL(string: urlString) {
                        AsyncImage(url: url) { phase in
                            if case .success(let image) = phase {
                                image.resizable().scaledToFill().frame(width: 96, height: 96).clipped()
                            } else {
                                Image(systemName: "music.note").font(.title)
                            }
                        }
                    } else {
                        Image(systemName: isCurrent ? "speaker.wave.2.fill" : "music.note")
                            .font(.title)
                            .foregroundColor(isCurrent ? .accentColor : .secondary)
                    }
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                Text(track.title).font(.headline).lineLimit(1)
                HStack(spacing: 12) {
                    if !track.artist.isEmpty { Text(track.artist) }
                    Text(track.album)
                    Text(track.provider.title)
                }
                .font(.subheadline)
                .foregroundColor(.secondary)
                .lineLimit(1)
            }
            Spacer()
            if let onFavorite = onFavorite {
                Button(action: onFavorite) {
                    Image(systemName: TokenStore.shared.isFavorite(track.id) ? "heart.fill" : "heart")
                        .foregroundColor(TokenStore.shared.isFavorite(track.id) ? .red : .secondary)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 12)
            }
        }
        .padding(14)
        .background(isCurrent ? Theme.accent.opacity(0.14) : Theme.surface.opacity(0.55),
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isCurrent ? Theme.accent.opacity(0.5) : Theme.border, lineWidth: 1)
        )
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
