import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var qrImage: UIImage?
    @State private var pairURL: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("网盘授权")
                    .font(.largeTitle.bold())

                if store.accounts.isEmpty {
                    Text("尚未连接任何网盘。用手机扫描下方二维码，按网页提示获取 Refresh Token 提交即可，全程不经过 NAS 或自建服务器。")
                        .foregroundColor(.secondary)
                } else {
                    Text("已连接账号")
                        .font(.headline)
                    ForEach(store.accounts) { account in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(account.provider.title).font(.headline)
                                Text("更新于 \(account.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("断开") { store.disconnect(account.provider) }
                        }
                        .padding()
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
                    }
                }

                Divider()

                Text("扫码添加网盘")
                    .font(.title2.bold())
                HStack(alignment: .top, spacing: 40) {
                    Group {
                        if let img = qrImage {
                            Image(uiImage: img)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 260, height: 260)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
                        } else {
                            RoundedRectangle(cornerRadius: 16)
                                .fill(Color.white.opacity(0.08))
                                .frame(width: 260, height: 260)
                                .overlay(Text("等待局域网地址…").foregroundColor(.secondary))
                        }
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        Text("1. 手机与 Apple TV 连同一个 Wi-Fi")
                        Text("2. 手机扫描左侧二维码打开授权页")
                        Text("3. 在页面内打开 OpenList 令牌工具，扫码授权百度网盘或阿里云盘并复制 Refresh Token")
                        Text("4. 粘贴提交后回到 Apple TV，歌曲会自动开始扫描")
                        if !pairURL.isEmpty {
                            Text("配对地址：\(pairURL)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        HStack(spacing: 16) {
                            Button("重新生成二维码") { loadQR() }
                            Button("重新扫描曲库") { store.scan() }
                        }
                        if store.isScanning {
                            ProgressView().padding(.top, 8)
                        }
                        if !store.status.isEmpty {
                            Text(store.status).font(.caption).foregroundColor(.secondary)
                        }
                        if let err = store.errorMessage {
                            Text(err).font(.caption).foregroundColor(.red)
                        }
                    }
                }
                Spacer(minLength: 20)
            }
            .padding(60)
        }
        .onAppear { loadQR() }
    }

    private func loadQR() {
        let url = PairingServer.shared.pairURL ?? ""
        pairURL = url
        qrImage = url.isEmpty ? nil : PairingServer.qrImage(from: url)
    }
}
