import SwiftUI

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
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("曲库", systemImage: "music.note.list")
                        .font(.largeTitle.bold())
                        .foregroundColor(Theme.text)
                    Spacer()
                    if !filtered.isEmpty {
                        Button("播放全部") {
                            if let first = filtered.first {
                                audio.play(first, queue: filtered)
                                router.showNowPlaying()
                            }
                        }
                        .buttonStyle(TVPillButtonStyle())
                    }
                    if !store.tracks.isEmpty {
                        Button("刷新") { store.scan() }
                            .buttonStyle(TVPillButtonStyle())
                    }
                }
                HStack {
                    TextField("搜索歌曲 / 歌手 / 专辑", text: $query)
                        .textFieldStyle(.plain)
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Theme.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 20))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border, lineWidth: 1))
                        .frame(maxWidth: 560)
                    Spacer()
                    Text(store.status).foregroundColor(Theme.textSecondary).font(.caption)
                }
                if store.isScanning {
                    HStack {
                        ProgressView()
                        Text(store.status).foregroundColor(Theme.textSecondary)
                    }
                }
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(filtered) { track in
                            TrackRow(
                                track: track,
                                isCurrent: audio.current?.id == track.id,
                                onPlay: {
                                    // 再次点选当前歌曲：只跳到「正在播放」，不重新加载播放
                                    if audio.current?.id != track.id {
                                        audio.play(track, queue: filtered)
                                    }
                                    router.showNowPlaying()
                                },
                                onFavorite: { _ = TokenStore.shared.toggleFavorite(track) }
                            )
                        }
                    }
                    .padding(.bottom, 120)
                }
                if filtered.isEmpty && !store.isScanning {
                    VStack(spacing: 16) {
                        Image(systemName: "music.note.list").font(.system(size: 52))
                            .foregroundColor(Theme.accent.opacity(0.5))
                        Text("还没有歌曲").font(.title2).foregroundColor(Theme.text)
                        Text("请先到「设置 → 音乐目录」添加歌曲所在目录；未添加目录时不扫描全盘")
                            .foregroundColor(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(60)
        }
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
