import SwiftUI

/// 扫码登录成功后（或设置中）选择并添加百度网盘音乐目录
struct FolderPickerView: View {
    let provider: Provider
    @EnvironmentObject var store: LibraryStore

    @State private var items: [CloudItem] = []
    @State private var path: [CloudItem] = []
    @State private var folders: [MusicFolder] = []
    @State private var loading = false
    @State private var errorMessage: String?

    private var current: CloudItem? { path.last }
    private var currentPath: String { current?.path ?? "/" }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.07), Color(white: 0.15)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("选择 \(provider.title) 音乐目录")
                            .font(.title.bold())
                        Text("进入存放歌曲的文件夹，点「添加此目录」加入曲库；之后只扫描已添加的目录。")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("重新扫码") {
                        store.openFlow(.login(provider))
                    }
                    .buttonStyle(TVPillButtonStyle())
                    Button("完成并开始扫描") {
                        store.finishFolderSelection()
                    }
                    .buttonStyle(TVPillButtonStyle())
                }

                HStack(spacing: 16) {
                    Text("已添加目录（\(folders.count)）").font(.headline)
                    if !path.isEmpty {
                        Button("返回上一级") { back() }
                            .buttonStyle(TVPillButtonStyle())
                    }
                    Button("刷新") { load() }
                        .buttonStyle(TVPillButtonStyle())
                    Spacer()
                    if loading { ProgressView() }
                }

                if !folders.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(folders) { folder in
                                HStack(spacing: 10) {
                                    Image(systemName: "folder.fill").foregroundColor(.accentColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(folder.name).font(.subheadline.bold())
                                        Text(folder.path).font(.caption).foregroundColor(.secondary).lineLimit(1)
                                    }
                                    Button {
                                        remove(folder)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.white.opacity(0.08), in: Capsule())
                            }
                        }
                    }
                    .frame(height: 64)
                }

                HStack(spacing: 16) {
                    Text("当前：\(currentPath)")
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Button("添加此目录") { addFolder(current) }
                        .buttonStyle(TVPillButtonStyle())
                    Button("扫描整个网盘") { scanAll() }
                        .buttonStyle(TVPillButtonStyle())
                }
                .padding(14)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))

                if let credErr = store.folderPickerError {
                    HStack(spacing: 16) {
                        Text("登录凭据提示：\(credErr)").foregroundColor(.orange).font(.caption)
                        Spacer()
                        Button("重新扫码") { store.openFlow(.login(provider)) }
                            .buttonStyle(TVPillButtonStyle())
                    }
                }

                if let err = errorMessage {
                    HStack(spacing: 16) {
                        Text("读取目录失败：\(err)").foregroundColor(.red).font(.caption)
                        Button("重试") { load() }
                            .buttonStyle(TVPillButtonStyle())
                    }
                }

                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(items) { item in
                            HStack(spacing: 18) {
                                Button {
                                    path.append(item)
                                    load()
                                } label: {
                                    HStack(spacing: 16) {
                                        Image(systemName: "folder.fill")
                                            .font(.title)
                                            .foregroundColor(.accentColor)
                                        Text(item.name).font(.headline).lineLimit(1)
                                        Image(systemName: "chevron.right")
                                            .foregroundColor(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)

                                Spacer()

                                Button("添加") { addFolder(item) }
                                    .buttonStyle(TVPillButtonStyle())
                            }
                            .padding(14)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
                        }
                        if items.isEmpty && !loading && errorMessage == nil {
                            Text("此目录下没有子文件夹，可直接点上方「添加此目录」")
                                .foregroundColor(.secondary)
                                .padding(.vertical, 30)
                        }
                    }
                    .padding(.bottom, 40)
                }
            }
            .padding(50)
        }
        .onAppear {
            folders = TokenStore.shared.musicFolders(for: provider)
            load()
        }
        .onDisappear { store.objectWillChange.send() }
    }

    private func back() {
        guard !path.isEmpty else { return }
        path.removeLast()
        load()
    }

    private func addFolder(_ item: CloudItem?) {
        let name = item?.name ?? provider.title
        let folderPath = item?.path ?? "/"
        let folder = MusicFolder(provider: provider, name: name, path: folderPath, itemID: folderPath)
        if TokenStore.shared.addMusicFolder(folder) {
            folders = TokenStore.shared.musicFolders(for: provider)
            store.objectWillChange.send()
        }
    }

    private func remove(_ folder: MusicFolder) {
        TokenStore.shared.removeMusicFolder(folder)
        folders = TokenStore.shared.musicFolders(for: provider)
        store.objectWillChange.send()
    }

    private func scanAll() {
        TokenStore.shared.musicFolders = []
        folders = []
        store.finishFolderSelection()
    }

    private func load() {
        loading = true
        errorMessage = nil
        Task { @MainActor in
            do {
                let valid = try await CloudDriveAPI.shared.validAccount(for: provider)
                let root = CloudItem(
                    id: "root", name: provider.title, isDir: true, size: 0,
                    provider: provider, parentID: "", path: "/", thumbnail: nil
                )
                let list = try await CloudDriveAPI.shared.listDirectory(
                    provider: provider, account: valid, parent: current ?? root
                )
                items = list.filter { $0.isDir }.sorted {
                    $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                if store.folderPickerError != nil { store.folderPickerError = nil }
            } catch {
                errorMessage = error.localizedDescription
            }
            loading = false
        }
    }
}
