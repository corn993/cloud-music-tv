import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @State private var query = ""

    private var filtered: [Track] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.tracks }
        return store.tracks.filter {
            $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q) || $0.album.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("曲库").font(.largeTitle.bold())
                Spacer()
                if !store.tracks.isEmpty {
                    Button("刷新") { store.scan() }
                }
            }
            HStack {
                TextField("搜索歌曲 / 歌手 / 专辑", text: $query)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(20)
                    .frame(maxWidth: 560)
                Spacer()
                Text(store.status).foregroundColor(.secondary).font(.caption)
            }
            if store.isScanning {
                HStack {
                    ProgressView()
                    Text(store.status).foregroundColor(.secondary)
                }
            }
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(filtered) { track in
                        TrackRow(
                            track: track,
                            isCurrent: audio.current?.id == track.id,
                            onPlay: { audio.play(track, queue: filtered) },
                            onFavorite: { _ = TokenStore.shared.toggleFavorite(track) }
                        )
                    }
                }
                .padding(.bottom, 120)
            }
            if filtered.isEmpty && !store.isScanning {
                VStack(spacing: 16) {
                    Text("还没有歌曲").font(.title2)
                    Text("请先到「设置」扫码授权百度网盘或阿里云盘").foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(60)
    }
}

struct FavoritesView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var store: LibraryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("收藏").font(.largeTitle.bold())
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(store.favoriteTracks) { track in
                        TrackRow(
                            track: track,
                            isCurrent: audio.current?.id == track.id,
                            onPlay: { audio.play(track, queue: store.favoriteTracks) },
                            onFavorite: { _ = TokenStore.shared.toggleFavorite(track) }
                        )
                    }
                }
                .padding(.bottom, 120)
            }
            if store.favoriteTracks.isEmpty {
                Text("在曲库或目录里点爱心即可收藏歌曲")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(60)
    }
}
