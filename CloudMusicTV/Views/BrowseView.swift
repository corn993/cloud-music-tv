import SwiftUI

struct BrowseView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var router: NavRouter
    @State private var items: [CloudItem] = []
    @State private var current: CloudItem?
    @State private var path: [CloudItem] = []
    @State private var loading = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            Theme.backgroundGradient.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("目录", systemImage: "folder.fill")
                        .font(.largeTitle.bold())
                        .foregroundColor(Theme.text)
                    Spacer()
                    if !path.isEmpty {
                        Button("返回上一级") { back() }
                            .buttonStyle(TVPillButtonStyle())
                    }
                    Button("刷新") { load(current) }
                        .buttonStyle(TVPillButtonStyle())
                }
                Text(path.map { $0.name }.joined(separator: " / "))
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)

                if let err = errorMessage {
                    Text(err).foregroundColor(Theme.danger).font(.caption)
                }
                if loading { ProgressView() }

                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(items) { item in
                            if item.isDir {
                                Button {
                                    path.append(item)
                                    load(item)
                                } label: {
                                    HStack(spacing: 18) {
                                        Image(systemName: "folder.fill")
                                            .font(.title)
                                            .foregroundColor(Theme.accent)
                                        Text(item.name)
                                            .font(.headline)
                                            .foregroundColor(Theme.text)
                                        Spacer()
                                        Image(systemName: "chevron.right").foregroundColor(Theme.textSecondary)
                                    }
                                    .padding(16)
                                    .background(Theme.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            } else if item.isAudio {
                                let track = Track.from(item, album: current?.name ?? "")
                                TrackRow(
                                    track: track,
                                    isCurrent: audio.current?.id == track.id,
                                    onPlay: {
                                        if audio.current?.id != track.id {
                                            let songs = items.filter { !$0.isDir && $0.isAudio }
                                                .map { Track.from($0, album: current?.name ?? "") }
                                            audio.play(track, queue: songs)
                                        }
                                        router.showNowPlaying()
                                    },
                                    onFavorite: { _ = TokenStore.shared.toggleFavorite(track) }
                                )
                            }
                        }
                    }
                    .padding(.bottom, 120)
                }
            }
            .padding(60)
        }
        .onAppear { if items.isEmpty { load(nil) } }
    }

    private func back() {
        path.removeLast()
        load(path.last)
    }

    private func load(_ parent: CloudItem?) {
        current = parent
        loading = true
        errorMessage = nil
        guard let account = store.accounts.first else {
            loading = false
            errorMessage = "尚未连接网盘，请先在「设置」中扫码授权"
            return
        }
        Task { @MainActor in
            do {
                let valid = try await CloudDriveAPI.shared.validAccount(for: account.provider)
                let root = CloudItem(
                    id: "root", name: valid.provider.title, isDir: true, size: 0,
                    provider: valid.provider, parentID: "", path: "/", thumbnail: nil
                )
                let list = try await CloudDriveAPI.shared.listDirectory(
                    provider: valid.provider,
                    account: valid,
                    parent: parent ?? root
                )
                items = list.sorted { a, b in
                    if a.isDir != b.isDir { return a.isDir }
                    return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            loading = false
        }
    }
}
