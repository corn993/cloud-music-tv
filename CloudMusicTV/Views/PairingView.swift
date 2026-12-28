import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: LibraryStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("网盘账号")
                    .font(.largeTitle.bold())

                Text("分别使用百度网盘 / 阿里云盘官方扫码登录，凭据只保存在 Apple TV 本机 Keychain，不经过 OpenList 或任何自建服务器。")
                    .foregroundColor(.secondary)

                VStack(spacing: 16) {
                    ForEach(Provider.allCases) { provider in
                        let account = store.accounts.first { $0.provider == provider }
                        HStack(spacing: 24) {
                            Image(systemName: provider == .baidu ? "cloud" : "cloud.fill")
                                .font(.title)
                                .foregroundColor(account == nil ? .secondary : .accentColor)
                                .frame(width: 48)

                            VStack(alignment: .leading, spacing: 6) {
                                Text(provider.title).font(.headline)
                                if let acc = account {
                                    Text("已登录 · 更新于 \(acc.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundColor(.secondary)
                                } else {
                                    Text("未登录").font(.caption).foregroundColor(.secondary)
                                }
                                let folders = store.musicFolders(for: provider)
                                if !folders.isEmpty {
                                    Text("音乐目录：\(folders.map { $0.name }.joined(separator: "、"))")
                                        .font(.caption).foregroundColor(.accentColor).lineLimit(1)
                                }
                            }
                            Spacer()
                            if account != nil {
                                Button("音乐目录") { store.openFlow(.folders(provider)) }
                            }
                            if let acc = account {
                                Button("断开") { store.disconnect(acc.provider) }
                            }
                            Button(account == nil ? "扫码登录" : "重新扫码") {
                                store.openFlow(.login(provider))
                            }
                        }
                        .padding(20)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                    }
                }

                Divider()

                HStack(spacing: 20) {
                    Button("重新扫描曲库") { store.scan() }
                    if store.isScanning {
                        ProgressView()
                    }
                    if !store.status.isEmpty {
                        Text(store.status).font(.caption).foregroundColor(.secondary)
                    }
                }
                if let err = store.errorMessage {
                    Text(err).font(.caption).foregroundColor(.red)
                }

                Text("提示：百度网盘 Cookie 有效期约 30 天，失效后重新扫码即可；阿里云盘会自动续期。")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Spacer(minLength: 20)
            }
            .padding(60)
        }
    }
}
