import SwiftUI

/// 封面 / 歌词 API 配置面板：可在 App 内直接填入自定义接口地址，
/// 支持「内置网易云 / 自定义 API / 关闭」三种来源，且歌词与封面各自独立。
struct MetadataSettingsView: View {
    @State private var config: MetadataConfig = TokenStore.shared.metadataConfig
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.50)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("封面与歌词 API")
                        .font(.title2.weight(.bold))
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: onClose) {
                        Label("返回", systemImage: "chevron.left")
                            .foregroundColor(.white)
                    }
                    .buttonStyle(TVPillButtonStyle(compact: true))
                }

                Text("支持占位符：{title}、{artist}、{album}、{name}、{query}。歌词接口返回 LRC 文本或 JSON 中 lyric/lrc 字段；封面接口返回图片或图片 URL。")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.60))
                    .fixedSize(horizontal: false, vertical: true)

                sourcePicker(title: "歌词来源", selection: Binding(
                    get: { config.effectiveLyricSource },
                    set: { config.lyricSource = $0; config.enabled = true; save() }
                ))

                if config.effectiveLyricSource == "custom" {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("歌词 API 地址")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white.opacity(0.85))
                        TextField("https://example.com/lrc?title={title}&artist={artist}", text: $config.lyricAPI)
                            .textFieldStyle(.plain)
                            .font(.footnote)
                            .foregroundColor(.white)
                            .padding(12)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.16), lineWidth: 1))
                            .onChange(of: config.lyricAPI) { _, _ in save() }
                    }
                }

                sourcePicker(title: "封面来源", selection: Binding(
                    get: { config.effectiveCoverSource },
                    set: { config.coverSource = $0; config.enabled = true; save() }
                ))

                if config.effectiveCoverSource == "custom" {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("封面 API 地址")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white.opacity(0.85))
                        TextField("https://example.com/cover?title={title}&artist={artist}", text: $config.coverAPI)
                            .textFieldStyle(.plain)
                            .font(.footnote)
                            .foregroundColor(.white)
                            .padding(12)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.16), lineWidth: 1))
                            .onChange(of: config.coverAPI) { _, _ in save() }
                    }
                }

                HStack(spacing: 16) {
                    Button("恢复内置网易云") {
                        config.preset = "netease"
                        config.lyricSource = "netease"
                        config.coverSource = "netease"
                        config.enabled = true
                        save()
                    }
                    .buttonStyle(TVPillButtonStyle(compact: true))

                    Spacer()
                    Button("保存并返回") { onClose() }
                        .buttonStyle(TVPillButtonStyle(primary: true, compact: true))
                }
                .padding(.top, 6)
            }
            .padding(30)
            .frame(width: 900)
            .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.16), lineWidth: 1))
        }
    }

    private func sourcePicker(title: String, selection: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white.opacity(0.85))
            HStack(spacing: 12) {
                sourceButton("内置网易云", value: "netease", selection: selection)
                sourceButton("自定义 API", value: "custom", selection: selection)
                sourceButton("关闭", value: "off", selection: selection)
            }
        }
    }

    private func sourceButton(_ title: String, value: String, selection: Binding<String>) -> some View {
        let selected = selection.wrappedValue == value
        return Button {
            selection.wrappedValue = value
        } label: {
            Label(title, systemImage: selected ? "checkmark.circle.fill" : "circle")
        }
        .buttonStyle(TVPillButtonStyle(primary: selected, compact: true))
    }

    private func save() {
        TokenStore.shared.metadataConfig = config
        MetadataService.shared.clearCache()
    }
}
