import SwiftUI

/// 按专辑分组的曲目集合，供封面流与专辑详情使用
struct AlbumGroup: Identifiable {
    let id: String
    let title: String
    let artist: String
    let tracks: [Track]
    var coverURL: String? { tracks.first?.artworkURL }

    static func group(_ tracks: [Track]) -> [AlbumGroup] {
        var map: [String: [Track]] = [:]
        for track in tracks {
            let key = "\(track.album)|\(track.artist)"
            map[key, default: []].append(track)
        }
        return map.keys.sorted().compactMap { key in
            guard let items = map[key], let first = items.first else { return nil }
            return AlbumGroup(
                id: key,
                title: first.album.isEmpty ? "未归类专辑" : first.album,
                artist: first.artist.isEmpty ? "未知歌手" : first.artist,
                tracks: items
            )
        }
    }
}

/// Coda 标志性「横过来，翻一翻封面」：3D 翻转封面流 + 倒影 + 聚焦放大
/// 遥控器左右键切换专辑，点按播放整张专辑
struct CoverFlowView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var router: NavRouter
    @FocusState private var focusedID: String?

    private var albums: [AlbumGroup] { AlbumGroup.group(store.tracks) }
    private var selectedIndex: Int {
        guard let id = focusedID else { return 0 }
        return albums.firstIndex { $0.id == id } ?? 0
    }
    private var selectedAlbum: AlbumGroup? {
        albums.indices.contains(selectedIndex) ? albums[selectedIndex] : nil
    }

    var body: some View {
        ZStack {
            FluidArtworkBackground(
                artwork: nil,
                artworkURL: selectedAlbum?.coverURL,
                colors: .fallback,
                playing: audio.isPlaying
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                header
                Spacer(minLength: 0)
                if albums.isEmpty {
                    emptyState
                } else {
                    coverStage
                    albumFooter
                }
            }
        }
        .onAppear {
            if focusedID == nil { focusedID = albums.first?.id }
        }
        .onChange(of: store.tracks.count) { _, _ in
            if focusedID == nil || !albums.contains(where: { $0.id == focusedID }) {
                focusedID = albums.first?.id
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("封面流")
                    .font(.largeTitle.bold())
                    .foregroundColor(.white)
                Text("横过来，翻一翻封面 · 共 \(albums.count) 张专辑")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.6))
            }
            Spacer()
            Button { router.tab = .library } label: {
                Label("曲库", systemImage: "music.note.list")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(TVGlassButtonStyle())
        }
        .padding(.horizontal, 64)
        .padding(.top, 20)
    }

    private var coverStage: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 56) {
                    ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                        let distance = Double(index - selectedIndex)
                        let isCentered = distance == 0
                        Button {
                            audio.play(album.tracks[0], queue: album.tracks)
                            router.showNowPlaying()
                        } label: {
                            VStack(spacing: 0) {
                                coverArt(album)
                                    .frame(width: 340, height: 340)
                                    .rotation3DEffect(
                                        .degrees(-distance * 58),
                                        axis: (x: 0, y: 1, z: 0),
                                        anchor: .center
                                    )
                                    .scaleEffect(isCentered ? 1.0 : 0.84)
                                    .opacity(isCentered ? 1.0 : max(0.32, 1.0 - abs(distance) * 0.2))
                                    .zIndex(isCentered ? 2 : 1)

                                // Coda 风格倒影
                                coverArt(album)
                                    .frame(width: 340, height: 340)
                                    .scaleEffect(x: 1, y: -1)
                                    .opacity(isCentered ? 0.22 : 0.08)
                                    .mask(
                                        LinearGradient(
                                            colors: [.black.opacity(0.7), .clear],
                                            startPoint: .top, endPoint: .bottom
                                        )
                                    )
                                    .frame(height: 110)
                                    .clipped()
                                    .allowsHitTesting(false)
                            }
                        }
                        .buttonStyle(.plain)
                        .focused($focusedID, equals: album.id)
                        .id(album.id)
                        .onChange(of: focusedID) { _, newID in
                            if newID == album.id {
                                withAnimation(.easeOut(duration: 0.3)) {
                                    proxy.scrollTo(album.id, anchor: .center)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 420)
                .padding(.vertical, 20)
            }
            .frame(height: 470)
        }
    }

    private func coverArt(_ album: AlbumGroup) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18)
                .fill(LinearGradient(
                    colors: [Color.white.opacity(0.10), Color.black.opacity(0.12)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
            if let urlString = album.coverURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                    } else {
                        placeholder(album)
                    }
                }
            } else {
                placeholder(album)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.30), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 22, y: 12)
    }

    private func placeholder(_ album: AlbumGroup) -> some View {
        ZStack {
            LinearGradient(colors: [Theme.accent.opacity(0.35), Theme.surface],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 72))
                .foregroundColor(.white.opacity(0.65))
            Text(album.title)
                .font(.caption.bold())
                .foregroundColor(.white)
                .lineLimit(2)
                .padding(.horizontal, 24)
                .offset(y: 110)
        }
    }

    private var albumFooter: some View {
        HStack(alignment: .center, spacing: 28) {
            VStack(alignment: .leading, spacing: 8) {
                Text(selectedAlbum?.title ?? "")
                    .font(.title.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)
                HStack(spacing: 12) {
                    Text(selectedAlbum?.artist ?? "")
                        .font(.subheadline)
                        .foregroundColor(Theme.accent)
                    if let album = selectedAlbum {
                        Text("\(album.tracks.count) 首歌曲")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.6))
                    }
                }
            }
            Spacer()
            if let album = selectedAlbum {
                Button {
                    audio.play(album.tracks[0], queue: album.tracks)
                    router.showNowPlaying()
                } label: {
                    Label("播放专辑", systemImage: "play.fill")
                }
                .buttonStyle(TVPillButtonStyle(primary: true))
            }
        }
        .padding(.horizontal, 64)
        .padding(.bottom, 40)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 64))
                .foregroundColor(.white.opacity(0.3))
            Text("还没有专辑封面")
                .font(.title2.bold())
                .foregroundColor(.white)
            Text("添加百度网盘音乐目录并扫描曲库后，这里会展示封面流")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
