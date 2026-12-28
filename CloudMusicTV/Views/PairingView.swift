import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: LibraryStore
    /// 全屏目录页关闭后，tvOS 焦点常停留在已消失的 cover 上；用显式焦点把焦点拉回设置页
    @FocusState private var rescanFocused: Bool

    private var account: Account? {
        store.accounts.first { $0.provider == .baidu }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("网盘账号")
                        .font(.largeTitle.bold())

                    Text("使用百度网盘开放平台官方设备码授权，凭据只保存在 Apple TV 本机 Keychain，不经过 OpenList 或任何自建服务器。")
                        .foregroundColor(.secondary)

                    HStack(spacing: 24) {
                        Image(systemName: "cloud")
                            .font(.title)
                            .foregroundColor(account == nil ? .secondary : .accentColor)
                            .frame(width: 48)

                        VStack(alignment: .leading, spacing: 6) {
                            Text(Provider.baidu.title).font(.headline)
                            if let acc = account {
                                Text("已登录 · 更新于 \(acc.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundColor(.secondary)
                            } else {
                                Text("未登录").font(.caption).foregroundColor(.secondary)
                            }
                            let folders = store.musicFolders(for: .baidu)
                            if !folders.isEmpty {
                                Text("音乐目录：\(folders.map { $0.name }.joined(separator: "、"))")
                                    .font(.caption).foregroundColor(.accentColor).lineLimit(1)
                            }
                        }
                        Spacer()
                        if account != nil {
                            Button("音乐目录") { store.openFlow(.folders(.baidu)) }
                                .buttonStyle(TVPillButtonStyle())
                        }
                        if let acc = account {
                            Button("断开") { store.disconnect(acc.provider) }
                                .buttonStyle(TVPillButtonStyle())
                        }
                        Button(account == nil ? "扫码登录" : "重新扫码") {
                            store.openFlow(.login(.baidu))
                        }
                        .buttonStyle(TVPillButtonStyle())
                    }
                    .padding(20)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))

                    Text("提示：选择音乐目录后点「完成并开始扫描」；百度网盘授权有效期约 30 天，失效后重新扫码即可。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 60)
                .padding(.top, 40)
                .padding(.bottom, 20)
            }

            Divider().padding(.horizontal, 60)

            // 固定底部扫描区：放在 ScrollView 外，保证 tvOS 焦点引擎始终可到达
            HStack(spacing: 20) {
                Button("重新扫描曲库") { store.scan() }
                    .buttonStyle(TVPillButtonStyle())
                    .focused($rescanFocused)

                if store.isScanning {
                    ProgressView()
                }
                if !store.status.isEmpty {
                    Text(store.status).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 60)
            .padding(.bottom, 20)

            if let err = store.errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(.horizontal, 60)
            }
        }
        .onAppear {
            restoreFocus()
        }
        .onChange(of: store.showFlow) { _, isShowing in
            if !isShowing { restoreFocus() }
        }
    }

    private func restoreFocus() {
        // 等全屏 cover 完全退场后再抢占焦点，避免被覆盖层吞掉
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            rescanFocused = true
        }
    }
}

/// tvOS 胶囊按钮：聚焦时高亮描边并轻微放大，便于确认焦点位置
struct TVPillButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 26)
            .padding(.vertical, 12)
            .background(
                isFocused ? Color.accentColor.opacity(0.55) : Color.white.opacity(0.10),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(isFocused ? Color.white : Color.clear, lineWidth: 2)
            )
            .scaleEffect(isFocused ? 1.04 : 1.0)
    }
}
