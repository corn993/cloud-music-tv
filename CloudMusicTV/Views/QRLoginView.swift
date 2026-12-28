import SwiftUI

struct QRLoginView: View {
    let provider: Provider
    @EnvironmentObject var store: LibraryStore
    @StateObject private var login = QRLoginService()

    var body: some View {
        ZStack {
            Theme.backgroundGradient.ignoresSafeArea()
            RadialGradient(colors: [Theme.accentDeep.opacity(0.25), .clear],
                           center: .topLeading, startRadius: 20, endRadius: 700)
                .ignoresSafeArea()

            VStack(spacing: 32) {
                Text("百度网盘官方扫码授权")
                    .font(.largeTitle.bold())
                    .foregroundColor(Theme.text)

                HStack(alignment: .center, spacing: 48) {
                    Group {
                        if let img = login.qrImage {
                            Image(uiImage: img)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 300, height: 300)
                                .background(Color.white)
                                .cornerRadius(18)
                        } else {
                            RoundedRectangle(cornerRadius: 18)
                                .fill(Color.white.opacity(0.08))
                                .frame(width: 300, height: 300)
                                .overlay(ProgressView())
                        }
                    }

                    VStack(alignment: .leading, spacing: 16) {
                        Text("1. 用手机「百度网盘 App」或「百度 App」扫描左侧二维码")
                        Text("2. 或打开 openapi.baidu.com/device，输入下方授权码")
                        if let code = login.userCode {
                            Text(code)
                                .font(.system(size: 38, weight: .bold, design: .monospaced))
                                .foregroundColor(Theme.gold)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 8)
                                .background(Theme.surface.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.gold.opacity(0.5), lineWidth: 1))
                        }
                        Text("3. 在手机上点「允许授权」，电视自动进入音乐目录选择")
                            .foregroundColor(Theme.text)

                        Divider().frame(width: 420).background(Theme.border)

                        HStack(spacing: 8) {
                            Image(systemName: statusSymbol)
                            Text(login.detail)
                        }
                        .foregroundColor(statusColor)
                        .font(.headline)
                        .frame(maxWidth: 460, alignment: .leading)

                        HStack(spacing: 20) {
                            Button("重新生成二维码") {
                                login.start(provider: provider)
                            }
                            .buttonStyle(TVPillButtonStyle())
                            Button("返回") {
                                store.closeFlow()
                            }
                            .buttonStyle(TVPillButtonStyle())
                        }
                        .padding(.top, 8)
                    }
                }
                Spacer(minLength: 20)
            }
            .padding(60)
            .foregroundColor(Theme.textSecondary)
        }
        .onAppear {
            login.onSuccess = { account in
                store.onLoggedIn(account)
            }
            login.onConfirmedWithoutCredentials = { provider, message in
                store.onConfirmedWithoutCredentials(provider, message: message)
            }
            login.start(provider: provider)
        }
        .onDisappear { login.cancel() }
    }

    private var statusSymbol: String {
        switch login.status {
        case .idle, .requesting: return "clock"
        case .waiting: return "qrcode"
        case .scanned: return "hand.raised"
        case .confirmed: return "checkmark.circle.fill"
        case .expired: return "exclamationmark.triangle"
        case .failed: return "xmark.octagon"
        }
    }

    private var statusColor: Color {
        switch login.status {
        case .confirmed: return .green
        case .expired, .failed: return .red
        case .scanned: return .orange
        default: return .gray
        }
    }
}
