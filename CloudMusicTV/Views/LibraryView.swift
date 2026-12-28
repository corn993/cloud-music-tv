import SwiftUI

/// 紧凑曲库：整体上移，仅显示歌名，行高收紧，便于快速挑选歌曲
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
            Theme.backgroundGradient.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    Label("曲库", systemImage: "music.note.list")
                        .font(.title2.bold())
                        .foregroundColor(Theme.text)
                    TextField("搜索歌名", text: $query)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Theme.surface.opacity(0.65), in: Capsule())
                        .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
                        .frame(maxWidth: 320)
                    Spacer()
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

                if store.isScanning {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(store.status).font(.caption).foregroundColor(Theme.textSecondary)
                    }
                }

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filtered) { track in
                            Button {
                                // 再次点选当前歌曲：只跳到「正在播放」，不重新加载播放
                                if audio.current?.id != track.id {
                                    audio.play(track, queue: filtered)
                                }
                                router.showNowPlaying()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: audio.current?.id == track.id ? "waveform" : "music.note")
                                        .font(.caption)
                                        .foregroundColor(audio.current?.id == track.id
                                                         ? Theme.accent : Theme.textSecondary.opacity(0.35))
                                        .frame(width: 18)
                                    Text(track.title)
                                        .font(.system(size: 22, weight: audio.current?.id == track.id ? .semibold : .regular))
                                        .foregroundColor(audio.current?.id == track.id ? Theme.accent : Theme.text)
                                        .lineLimit(1)
                                    Spacer()
                                }
                            }
                            .buttonStyle(LibraryRowButtonStyle(isCurrent: audio.current?.id == track.id))
                        }
                    }
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.bottom, 40)
                }

                if filtered.isEmpty && !store.isScanning {
                    VStack(spacing: 10) {
                        Image(systemName: "music.note.list").font(.system(size: 40))
                            .foregroundColor(Theme.accent.opacity(0.5))
                        Text("还没有歌曲").font(.headline).foregroundColor(Theme.text)
                        Text("请先到「设置 → 音乐目录」添加歌曲所在目录；未添加目录时不扫描全盘")
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.top, 10)
            .padding(.horizontal, 40)
        }
    }
}

/// 紧凑单行歌名样式：Apple Music 风格浅灰聚焦，当前歌曲 Music 红标识
private struct LibraryRowButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var isCurrent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isFocused ? Color.white.opacity(0.16)
                          : (isCurrent ? Theme.accent.opacity(0.12) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isFocused ? Color.white.opacity(0.28) : Color.clear,
                            lineWidth: isFocused ? 1 : 0)
            )
            .scaleEffect(isFocused ? 1.008 : 1.0)
    }
}

struct FavoritesView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var router: NavRouter

    var body: some View {
        ZStack {
            Theme.backgroundGradient.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                Label("收藏", systemImage: "heart.fill")
                    .font(.largeTitle.bold())
                    .foregroundColor(Theme.text)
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
                    .padding(.bottom, 120)
                }
                if store.favoriteTracks.isEmpty {
                    Text("在曲库或目录里点爱心即可收藏歌曲")
                        .foregroundColor(Theme.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(60)
        }
    }
}
