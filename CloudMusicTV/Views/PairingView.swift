import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: LibraryStore
    /// 全屏目录页关闭后，tvOS 焦点常停留在已消失的 cover 上；用显式焦点把焦点拉回设置页
    @FocusState private var rescanFocused: Bool
    @State private var config: MetadataConfig = TokenStore.shared.metadataConfig
    @State private var showMetadataDetail = false

    private var account: Account? {
        store.accounts.first { $0.provider == .baidu }
    }

    var body: some View {
        ZStack {
            Theme.backgroundGradient.ignoresSafeArea()
            RadialGradient(colors: [Theme.accent.opacity(0.08), .clear],
                           center: .topLeading, startRadius: 20, endRadius: 700)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        HStack(spacing: 14) {
                            Image(systemName: "gearshape.2.fill")
                                .font(.largeTitle)
                                .foregroundColor(Theme.accent)
                            Text("设置")
                                .font(.largeTitle.bold())
                                .foregroundColor(Theme.text)
                        }

                        // 网盘账号
                        VStack(alignment: .leading, spacing: 16) {
                            Label("网盘账号与音乐目录", systemImage: "cloud.fill")
                                .font(.headline)
                                .foregroundColor(Theme.accent)

                            Text("百度网盘开放平台官方设备码授权，凭据仅保存在 Apple TV 本机 Keychain。")
                                .font(.caption)
                                .foregroundColor(Theme.textSecondary)

                            HStack(spacing: 20) {
                                Image(systemName: "cloud.circle.fill")
                                    .font(.system(size: 42))
                                    .foregroundColor(account == nil ? Theme.textSecondary : Theme.accent)

                                VStack(alignment: .leading, spacing: 6) {
                                    Text(Provider.baidu.title)
                                        .font(.headline)
                                        .foregroundColor(Theme.text)
                                    if let acc = account {
                                        Text("已登录 · 更新于 \(acc.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption).foregroundColor(Theme.textSecondary)
                                    } else {
                                        Text("未登录").font(.caption).foregroundColor(Theme.textSecondary)
                                    }
                                    let folders = store.musicFolders(for: .baidu)
                                    Text(folders.isEmpty ? "未添加音乐目录（不会扫描全盘）"
                                         : "音乐目录：\(folders.map { $0.name }.joined(separator: "、"))")
                                        .font(.caption)
                                        .foregroundColor(folders.isEmpty ? Theme.gold : Theme.accent)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("网盘目录") { store.openFlow(.folders(.baidu)) }
                                    .buttonStyle(TVPillButtonStyle(primary: account != nil))
                                Button(account == nil ? "扫码登录" : "重新扫码") {
                                    store.openFlow(.login(.baidu))
                                }
                                .buttonStyle(TVPillButtonStyle(primary: account == nil))
                                if account != nil {
                                    Button("断开") { store.disconnect(.baidu) }
                                        .buttonStyle(TVPillButtonStyle(destructive: true))
                                }
                            }
                        }
                        .padding(22)
                        .tvGlass(cornerRadius: 18)
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.border, lineWidth: 1))

                        // 封面与歌词 API
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Label("封面与歌词 API", systemImage: "music.mic")
                                    .font(.headline)
                                    .foregroundColor(Theme.accent)
                                Spacer()
                                Text("本地 .lrc / 封面优先，缺失时自动调用")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                            }

                            Text("选择接口来源：内置网易云公开接口，或填写自己的 URL 模板（支持 {title}、{artist}、{album}、{name}、{query} 占位符）。")
                                .font(.caption)
                                .foregroundColor(Theme.textSecondary)

                            HStack(spacing: 14) {
                                Button { showMetadataDetail = true } label: {
                                    Label("分别设置来源", systemImage: "slider.horizontal.3")
                                }
                                .buttonStyle(TVPillButtonStyle(compact: true))

                                Button { setPreset("netease") } label: {
                                    Label("内置网易云", systemImage: config.preset == "netease" ? "checkmark.circle.fill" : "circle")
                                }
                                .buttonStyle(TVPillButtonStyle(primary: config.preset == "netease"))

                                Button { setPreset("custom") } label: {
                                    Label("自定义 API", systemImage: config.preset == "custom" ? "checkmark.circle.fill" : "circle")
                                }
                                .buttonStyle(TVPillButtonStyle(primary: config.preset == "custom"))

                                Button { setPreset("off") } label: {
                                    Label("关闭", systemImage: config.preset == "off" ? "checkmark.circle.fill" : "circle")
                                }
                                .buttonStyle(TVPillButtonStyle())
                            }

                            if config.preset == "custom" {
                                VStack(alignment: .leading, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("歌词 API（返回 LRC 文本，或 JSON 中 lyric/lrc 字段）")
                                            .font(.caption)
                                            .foregroundColor(Theme.textSecondary)
                                        TextField("https://example.com/lrc?title={title}&artist={artist}", text: $config.lyricAPI)
                                            .textFieldStyle(.plain)
                                            .font(.footnote)
                                            .foregroundColor(Theme.text)
                                            .padding(12)
                                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.16), lineWidth: 1))
                                            .onChange(of: config.lyricAPI) { _, _ in saveConfig() }
                                    }
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("封面 API（返回图片、图片 URL，或 JSON 中 cover/picUrl/url 字段）")
                                            .font(.caption)
                                            .foregroundColor(Theme.textSecondary)
                                        TextField("https://example.com/cover?title={title}&artist={artist}", text: $config.coverAPI)
                                            .textFieldStyle(.plain)
                                            .font(.footnote)
                                            .foregroundColor(Theme.text)
                                            .padding(12)
                                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.16), lineWidth: 1))
                                            .onChange(of: config.coverAPI) { _, _ in saveConfig() }
                                    }
                                }
                            } else if config.preset == "netease" {
                                Text("已启用：按「歌名 + 歌手」搜索网易云歌曲 ID，自动获取 LRC 歌词与专辑封面。")
                                    .font(.caption)
                                    .foregroundColor(Theme.accent)
                            } else {
                                Text("已关闭：仅使用网盘内的同名 .lrc 与封面图片。")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                            }
                        }
                        .padding(22)
                        .tvGlass(cornerRadius: 18)
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.border, lineWidth: 1))
                    }
                    .padding(.horizontal, 60)
                    .padding(.top, 40)
                    .padding(.bottom, 20)
                }

                Divider().background(Theme.border).padding(.horizontal, 60)

                // 固定底部扫描区：放在 ScrollView 外，保证 tvOS 焦点引擎始终可到达
                HStack(spacing: 20) {
                    Button { store.scan() } label: {
                        Label("重新扫描曲库", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(TVPillButtonStyle(primary: true))
                    .focused($rescanFocused)

                    if store.isScanning { ProgressView() }
                    if !store.status.isEmpty {
                        Text(store.status).font(.caption).foregroundColor(Theme.textSecondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 60)
                .padding(.bottom, 20)

                if let err = store.errorMessage {
                    Text(err).font(.caption).foregroundColor(Theme.danger).padding(.horizontal, 60)
                }
            }
        }
        .fullScreenCover(isPresented: $showMetadataDetail) {
            MetadataSettingsView { showMetadataDetail = false }
        }
        .onAppear { restoreFocus() }
        .onChange(of: store.showFlow) { _, isShowing in
            if !isShowing { restoreFocus() }
        }
    }

    private func setPreset(_ preset: String) {
        config.preset = preset
        config.lyricSource = preset
        config.coverSource = preset
        config.enabled = preset != "off"
        saveConfig()
        MetadataService.shared.clearCache()
    }

    private func saveConfig() {
        TokenStore.shared.metadataConfig = config
        MetadataService.shared.clearCache()
    }

    private func restoreFocus() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            rescanFocused = true
        }
    }
}
