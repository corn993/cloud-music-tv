import SwiftUI
import UIKit

/// 与正在播放页统一的专辑虚化背景（列表页略暗以保证文字清晰）
private struct LibraryBlurredBackdrop: View {
    let artwork: UIImage?

    var body: some View {
        ZStack {
            Color(red: 0.055, green: 0.060, blue: 0.072)
            if let image = artwork {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 75)
                    .scaleEffect(1.25)
                    .opacity(0.38)
            }
            LinearGradient(
                colors: [Color.black.opacity(0.22), Color.black.opacity(0.34), Color.black.opacity(0.50)],
                startPoint: .top, endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

/// 全屏曲库：套用播放页的专辑虚化背景与 tvOS 27 通透玻璃风格
struct LibraryView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var router: NavRouter
    @State private var query = ""

    private var filtered: [Track] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.tracks }
        return store.tracks.filter {
            $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q) || $0.album.lowercased().contains(q)
        }
    }

    var body: some View {
        ZStack {
            LibraryBlurredBackdrop(artwork: audio.artworkImage)

            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 20) {
                    Label("曲库", systemImage: "music.note.list")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundColor(.white)
                    TextField("搜索歌名 / 歌手 / 专辑", text: $query)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .tvGlass(cornerRadius: 999)
                        .frame(maxWidth: 420)
                    Spacer(minLength: 0)
                    if !filtered.isEmpty {
                        Button("播放全部") {
                            if let first = filtered.first {
                                audio.play(first, queue: filtered)
                                router.showNowPlaying()
                            }
                        }
                        .buttonStyle(TVPillButtonStyle(compact: true))
                    }
                    if !store.tracks.isEmpty {
                        Button("刷新") { store.scan() }
                            .buttonStyle(TVPillButtonStyle(compact: true))
                    }
                }
                .padding(.horizontal, 60)
                .padding(.top, 24)

                if store.isScanning {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(store.status).font(.caption).foregroundColor(.white.opacity(0.7))
                    }
                    .padding(.horizontal, 60)
                }

                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filtered) { track in
                            Button {
                                // 再次点选当前歌曲：只跳到「正在播放」，不重新加载播放
                                if audio.current?.id != track.id {
                                    audio.play(track, queue: filtered)
                                }
                                router.showNowPlaying()
                            } label: {
                                HStack(spacing: 18) {
                                    Image(systemName: audio.current?.id == track.id ? "waveform" : "music.note")
                                        .font(.system(size: 18, weight: .semibold))
                                        .frame(width: 32)
                                    Text(track.title)
                                        .font(.system(size: 25, weight: audio.current?.id == track.id ? .bold : .regular))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    if audio.current?.id == track.id {
                                        Text("正在播放")
                                            .font(.caption.weight(.semibold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 5)
                                            .background(Theme.accent, in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(LibraryRowButtonStyle(isCurrent: audio.current?.id == track.id))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 60)
                    .padding(.bottom, 160)
                }
                .frame(maxWidth: .infinity)

                if filtered.isEmpty && !store.isScanning && store.tracks.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.list").font(.system(size: 54))
                            .foregroundColor(Theme.accent.opacity(0.6))
                        Text("还没有歌曲").font(.title3.weight(.semibold)).foregroundColor(.white)
                        Text("请先到「设置 → 网盘账号与音乐目录」添加歌曲所在目录；未添加目录时不扫描全盘")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.65))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}

/// 全宽曲库行：聚焦白底黑字（与播放页控制按钮一致），当前歌曲 Music 红标识
private struct LibraryRowButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var isCurrent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                isFocused ? Color.white
                    : (isCurrent ? Theme.accent.opacity(0.16) : Color.white.opacity(0.05)),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.white.opacity(isFocused ? 0.90 : (isCurrent ? 0.35 : 0.12)), lineWidth: 1)
            )
            .foregroundColor(isFocused ? Color.black : Color.white)
            .scaleEffect(isFocused ? 1.006 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

struct FavoritesView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var router: NavRouter

    var body: some View {
        ZStack {
            LibraryBlurredBackdrop(artwork: audio.artworkImage)
            VStack(alignment: .leading, spacing: 16) {
                Label("收藏", systemImage: "heart.fill")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 60)
                    .padding(.top, 24)
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.favoriteTracks) { track in
                            TrackRow(
                                track: track,
                                isCurrent: audio.current?.id == track.id,
                                onPlay: {
                                    if audio.current?.id != track.id {
                                        audio.play(track, queue: store.favoriteTracks)
                                    }
                                    router.showNowPlaying()
                                },
                                onFavorite: { _ = TokenStore.shared.toggleFavorite(track) }
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 60)
                    .padding(.bottom, 160)
                }
                if store.favoriteTracks.isEmpty {
                    Text("在曲库或目录里点爱心即可收藏歌曲")
                        .foregroundColor(.white.opacity(0.65))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}
