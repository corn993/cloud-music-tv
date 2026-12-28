import SwiftUI

/// 音乐目录选择页（v0.5 重做）：仅扫描已添加目录，不再提供全盘扫描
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
            Theme.backgroundGradient.ignoresSafeArea()
            RadialGradient(colors: [Theme.accent.opacity(0.10), .clear],
                           center: .topTrailing, startRadius: 20, endRadius: 700)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                // 顶部标题与动作
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            Image(systemName: "folder.badge.music")
                                .font(.title)
                                .foregroundColor(Theme.accent)
                            Text("选择音乐目录")
                                .font(.largeTitle.bold())
                                .foregroundColor(Theme.text)
                        }
                        Text("只扫描已添加的目录中的音频文件；未添加目录时不会扫描全盘。")
                            .font(.subheadline)
                            .foregroundColor(Theme.textSecondary)
                    }
                    Spacer()
                    Button("重新扫码") { store.openFlow(.login(provider)) }
                        .buttonStyle(TVPillButtonStyle())
                    Button { store.finishFolderSelection() } label: {
                        Label("完成并开始扫描", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(TVPillButtonStyle(primary: true))
                }

                if let credErr = store.folderPickerError {
                    HStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Theme.gold)
                        Text("登录凭据提示：\(credErr)")
                            .foregroundColor(Theme.gold)
                            .font(.caption)
                        Spacer()
                        Button("重新扫码") { store.openFlow(.login(provider)) }
                            .buttonStyle(TVPillButtonStyle())
                    }
                    .padding(14)
                    .background(Theme.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                }

                if let err = errorMessage {
                    HStack(spacing: 16) {
                        Image(systemName: "xmark.octagon.fill").foregroundColor(Theme.danger)
                        Text("读取目录失败：\(err)")
                            .foregroundColor(Theme.danger)
                            .font(.caption)
                        Spacer()
                        Button("重试") { load() }
                            .buttonStyle(TVPillButtonStyle())
                    }
                    .padding(14)
                    .background(Theme.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                }

                // 主体：左侧已添加目录，右侧文件夹浏览
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Label("已添加目录（\(folders.count)）", systemImage: "checkmark.rectangle.stack")
                                .font(.headline)
                                .foregroundColor(Theme.accent)
                            Spacer()
                        }
                        .padding(.horizontal, 18)

                        ScrollView {
                            if folders.isEmpty {
                                VStack(spacing: 12) {
                                    Image(systemName: "music.note.list")
                                        .font(.system(size: 42))
                                        .foregroundColor(Theme.accent.opacity(0.5))
                                    Text("尚未添加音乐目录")
                                        .font(.headline)
                                        .foregroundColor(Theme.text)
                                    Text("在右侧进入存放歌曲的文件夹，点「添加此目录」或每行的「添加」")
                                        .font(.caption)
                                        .foregroundColor(Theme.textSecondary)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 20)
                                }
                                .frame(maxWidth: .infinity, minHeight: 260)
                            } else {
                                LazyVStack(spacing: 10) {
                                    ForEach(folders) { folder in
                                        HStack(spacing: 12) {
                                            Image(systemName: "folder.fill")
                                                .foregroundColor(Theme.accent)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(folder.name)
                                                    .font(.subheadline.bold())
                                                    .foregroundColor(Theme.text)
                                                    .lineLimit(1)
                                                Text(folder.path)
                                                    .font(.caption)
                                                    .foregroundColor(Theme.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Button {
                                                remove(folder)
                                            } label: {
                                                Image(systemName: "trash")
                                                    .foregroundColor(Theme.danger)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(14)
                                        .background(Theme.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14)
                                                .stroke(Theme.border, lineWidth: 1)
                                        )
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: 420)
                    .padding(18)
                    .background(Theme.surface.opacity(0.35), in: RoundedRectangle(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border, lineWidth: 1))

                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            if !path.isEmpty {
                                Button { back() } label: {
                                    Label("上一级", systemImage: "chevron.left")
                                }
                                .buttonStyle(TVPillButtonStyle())
                            }
                            Button { load() } label: {
                                Label("刷新", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(TVPillButtonStyle())
                            Spacer()
                            if loading { ProgressView() }
                            Button { addFolder(current) } label: {
                                Label("添加此目录", systemImage: "plus.circle.fill")
                            }
                            .buttonStyle(TVPillButtonStyle(primary: true))
                        }

                        HStack(spacing: 10) {
                            Image(systemName: "folder")
                                .foregroundColor(Theme.gold)
                            Text(currentPath)
                                .font(.headline)
                                .foregroundColor(Theme.text)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))

                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(items) { item in
                                    HStack(spacing: 18) {
                                        Button {
                                            path.append(item)
                                            load()
                                        } label: {
                                            HStack(spacing: 16) {
                                                Image(systemName: "folder.fill")
                                                    .font(.title2)
                                                    .foregroundColor(Theme.accent)
                                                Text(item.name)
                                                    .font(.headline)
                                                    .foregroundColor(Theme.text)
                                                    .lineLimit(1)
                                                Image(systemName: "chevron.right")
                                                    .foregroundColor(Theme.textSecondary)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(AMListRowButtonStyle())

                                        Button("添加") { addFolder(item) }
                                            .buttonStyle(TVPillButtonStyle())
                                    }
                                    .padding(14)
                                    .background(Theme.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border, lineWidth: 1))
                                }
                                if items.isEmpty && !loading && errorMessage == nil {
                                    Text("此目录下没有子文件夹，可直接点「添加此目录」")
                                        .foregroundColor(Theme.textSecondary)
                                        .padding(.vertical, 30)
                                }
                            }
                            .padding(.bottom, 30)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(18)
                    .background(Theme.surface.opacity(0.35), in: RoundedRectangle(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border, lineWidth: 1))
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
