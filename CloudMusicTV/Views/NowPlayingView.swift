import SwiftUI

/// 独立全屏播放页：专辑图作全屏背景 + 全屏同步歌词 + 精简控制条
/// 参考 Apple Music / Spotify TV 的现代设计
struct NowPlayingView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var router: NavRouter
    @State private var showDiagnostics = false
    @State private var headerExpanded = true

    private var track: Track? { audio.current }
    private var hasError: Bool { audio.errorMessage != nil }
    private var hasLyrics: Bool { !audio.lyrics.isEmpty }

    var body: some View {
        ZStack {
            // 背景层：专辑图模糊 + 极淡渐变，保证文字可读
            albumArtBackground
                .overlay(
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.18), .clear],
                        startPoint: .top, endPoint: .bottom
                    )
                )

            VStack(alignment: .leading, spacing: 0) {
                headerBar
                middleArea
                bottomBar
            }
            .ignoresSafeArea()
        }
        // 点击头部区域折叠/展开
        .gesture(TapGesture().onEnded { headerExpanded.toggle() })
    }

    // MARK: - 背景层

    private var albumArtBackground: some View {
        Group {
            if let image = audio.artworkImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 120)
                    .opacity(0.5)
            } else if let urlString = track?.artworkURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .blur(radius: 120)
                            .opacity(0.5)
                    }
                }
            }
        }
    }

    // MARK: - 顶部头信息（可折叠）

    private var headerBar: some View {
        Group {
            if headerExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    // 状态徽章
                    HStack(spacing: 8) {
                        Circle().fill(Theme.accent).frame(width: 8, height: 8)
                        Text("正在播放")
                            .font(.headline)
                            .foregroundColor(Theme.text)
                        if let track = track {
                            Text("· \(track.provider.title)")
                                .font(.subheadline)
                                .foregroundColor(Theme.textSecondary)
                        }
                        if audio.queue.count > 1, let t = track,
                           let idx = audio.queue.firstIndex(where: { $0.id == t.id }) {
                            Text("· 第 \(idx + 1) / \(audio.queue.count) 首")
                                .font(.caption)
                                .foregroundColor(Theme.textSecondary)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
                    .background(Theme.surface.opacity(0.8), in: Capsule())
                    .overlay(Capsule().stroke(Theme.border, lineWidth: 1))

                    Spacer(minLength: 50)

                    // 曲目信息
                    if let track = track {
                        HStack(spacing: 16) {
                            Text(track.title)
                                .font(.system(size: 36, weight: .bold))
                                .foregroundColor(Theme.text)
                                .lineLimit(1)
                            Spacer()
                            Text(track.artist.isEmpty ? "未知歌手" : track.artist)
                                .font(.title3.weight(.medium))
                                .foregroundColor(Theme.accent)
                                .lineLimit(1)
                            Text(track.album)
                                .font(.subheadline)
                                .foregroundColor(Theme.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: 700, alignment: .leading)
                    }

                    Spacer(minLength: 60)

                    // 右侧操作按钮（胶囊按钮，非圆圈）
                    HStack(spacing: 16) {
                        Button { showDiagnostics.toggle() } label: {
                            Label(showDiagnostics ? "看歌词" : "播放诊断",
                                  systemImage: hasError ? "exclamationmark.triangle.fill" : "waveform.path.ecg")
                        }
                        .buttonStyle(TVPillButtonStyle())
                        .foregroundColor(hasError ? Theme.danger : Theme.text)

                        Button { router.tab = .library } label: {
                            Label("找歌曲", systemImage: "music.note.list")
                        }
                        .buttonStyle(TVPillButtonStyle())
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                }
            } else {
                // 折叠态：只保留最小信息
                HStack(spacing: 8) {
                    Circle().fill(Theme.accent).frame(width: 8, height: 8)
                    Text("正在播放")
                        .font(.headline)
                        .foregroundColor(Theme.text)
                    if let track = track {
                        Text("· \(track.title)")
                            .font(.subheadline)
                            .foregroundColor(Theme.textSecondary)
                    }
                }
                .padding(.top, 20)
                .padding(.horizontal, 24)

                Button { showDiagnostics.toggle() } label: {
                    Label(showDiagnostics ? "看歌词" : "播放诊断",
                          systemImage: hasError ? "exclamationmark.triangle.fill" : "waveform.path.ecg")
                }
                .buttonStyle(TVPillButtonStyle())
                .foregroundColor(hasError ? Theme.danger : Theme.text)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
        }
    }

    // MARK: - 中部：歌词 / 诊断 / 空占位

    private var middleArea: some View {
        Group {
            if hasError {
                diagnosticPanel
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if hasLyrics {
                LyricsCard(audio: audio)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "music.quarternote.3")
                        .font(.system(size: 64))
                        .foregroundColor(Theme.accent.opacity(0.4))
                    Text("暂无同步歌词")
                        .font(.title2.bold())
                        .foregroundColor(Theme.text)
                    Text("可在「设置 → 封面与歌词 API」启用内置歌词接口或自定义 API，也可在同目录放同名 .lrc 文件")
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(60)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - 底部精简控制条

    private var bottomBar: some View {
        VStack(spacing: 10) {
            // 模式徽标
            HStack(spacing: 12) {
                modeBadge(text: audio.shuffle ? "随机播放" : "顺序播放",
                          active: audio.shuffle, icon: "shuffle")
                modeBadge(text: audio.repeatMode.title,
                          active: audio.repeatMode != .off,
                          icon: audio.repeatMode == .one ? "repeat.1" : "repeat")
            }
            .padding(.horizontal, 48)

            // 进度条 + 时间 + 播放状态（无圆圈按钮）
            HStack(spacing: 16) {
                TVSeekBar(step: 5)
                    .frame(width: 560, height: 44)

                VStack(spacing: 2) {
                    Text(format(audio.currentTime))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(Theme.text)
                    Text(format(audio.duration))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(Theme.textSecondary)
                }

                Spacer()

                Text(audio.isPlaying ? "正在播放" : "已暂停")
                    .font(.caption2.bold())
                    .foregroundColor(audio.isPlaying ? Theme.accent : Theme.textSecondary)
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 12)

            // 诊断按钮
            Button { showDiagnostics.toggle() } label: {
                Label(showDiagnostics ? "看歌词" : "播放诊断",
                      systemImage: hasError ? "exclamationmark.triangle.fill" : "waveform.path.ecg")
            }
            .buttonStyle(TVPillButtonStyle())
            .foregroundColor(hasError ? Theme.danger : Theme.text)
            .padding(.horizontal, 48)
            .padding(.bottom, 20)
        }
        .padding(.bottom, 40)
    }

    // MARK: - 辅助

    private func modeBadge(text: String, active: Bool, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption)
            Text(text).font(.caption.bold())
        }
        .foregroundColor(active ? Theme.accent : Theme.textSecondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Theme.surface.opacity(0.75), in: Capsule())
        .overlay(Capsule().stroke(active ? Theme.accent.opacity(0.55) : Theme.border, lineWidth: 1))
    }

    private func diagnosticPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("播放诊断", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundColor(Theme.danger)
                Spacer()
                Button { showDiagnostics = false } label: { Text("看歌词") }
                    .buttonStyle(TVPillButtonStyle())
            }
            .padding(.horizontal, 28)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let err = audio.errorMessage {
                        Text("播放失败：\(err)")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(Theme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("当前无错误，以下为播放链路日志")
                            .font(.headline)
                            .foregroundColor(Theme.textSecondary)
                    }
                    Divider().background(Theme.border)
                    ForEach(Array(audio.diagnosticLog.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 17, design: .monospaced))
                            .foregroundColor(Theme.danger.opacity(0.92))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if hasError {
                        Text("请截图本页红字诊断发给我，便于定位具体原因")
                            .font(.caption)
                            .foregroundColor(Theme.danger.opacity(0.75))
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 全屏歌词卡片：居中高亮当前行，暗角渐变保证可读性
/// 点击歌词不再跳转播放（用户明确要求），仅展示
private struct LyricsCard: View {
    @EnvironmentObject var audio: AudioEngine

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 14, crossAxisAlignment: .center) {
                    ForEach(Array(audio.lyrics.enumerated()), id: \.offset) { index, line in
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(currentSize(index))
                            .foregroundColor(currentColor(index))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(index)
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 180)
            }
            .mask(
                LinearGradient(
                    colors: [.clear, .black.opacity(0.35), .black.opacity(0.35), .clear],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .onChange(of: audio.currentLyricIndex) { _, idx in
                guard idx >= 0 else { return }
                withAnimation(.easeInOut(duration: 0.35).spring(response: 0.35)) {
                    proxy.scrollTo(idx, anchor: .center)
                }
            }
        }
    }

    private func currentSize(_ index: Int) -> Font {
        if index == audio.currentLyricIndex {
            return .system(size: 38, weight: .bold)
        } else if index == audio.currentLyricIndex + 1 {
            return .system(size: 30, weight: .medium)
        } else {
            return .system(size: 24, weight: .regular)
        }
    }

    private func currentColor(_ index: Int) -> Color {
        if index == audio.currentLyricIndex { return Theme.accent }
        if index < audio.currentLyricIndex { return Theme.textSecondary.opacity(0.42) }
        return Theme.text.opacity(0.68)
    }
}

/// tvOS 胶囊按钮：聚焦时青蓝发光描边并轻微放大（供其他视图复用）
struct TVPillButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        let tint = destructive ? Theme.danger : (primary ? Theme.accent : Theme.text)
        return configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundColor(isFocused ? .white : tint)
            .padding(.horizontal, 26)
            .padding(.vertical, 12)
            .background(
                isFocused
                    ? (destructive ? Theme.danger.opacity(0.75) : Theme.accent.opacity(0.55))
                    : (primary ? Theme.accent.opacity(0.18) : Theme.surfaceLight),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(isFocused ? Theme.accent : (primary ? Theme.accent.opacity(0.45) : Theme.border),
                            lineWidth: isFocused ? 2.5 : 1)
            )
            .scaleEffect(isFocused ? 1.05 : 1.0)
            .shadow(color: isFocused ? Theme.accent.opacity(0.45) : .clear, radius: 12)
    }
}

/// tvOS 可聚焦进度条：Slider 在 tvOS 不受支持，使用 focusable + onMoveCommand
struct TVSeekBar: View {
    @EnvironmentObject var audio: AudioEngine
    @Environment(\.isFocused) private var isFocused
    var step: Double = 5

    private var progress: Double {
        guard audio.duration.isFinite && audio.duration > 0 else { return 0 }
        return min(1, max(0, audio.currentTime / audio.duration))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.textSecondary.opacity(0.22))
                    .frame(height: isFocused ? 12 : 8)
                Capsule()
                    .fill(LinearGradient(colors: [Theme.accentDeep, Theme.accent],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(8, geo.size.width * progress), height: isFocused ? 12 : 8)
                Circle().fill(Theme.text)
                    .frame(width: isFocused ? 26 : 18, height: isFocused ? 26 : 18)
                    .offset(x: max(0, geo.size.width * progress - (isFocused ? 13 : 9)))
                    .shadow(color: Theme.accent.opacity(isFocused ? 0.85 : 0.5), radius: isFocused ? 10 : 5)
                if isFocused {
                    HStack {
                        Image(systemName: "chevron.left").foregroundColor(Theme.accent)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundColor(Theme.accent)
                    }
                    .font(.caption.bold())
                    .padding(.horizontal, 6)
                }
            }
            .frame(height: 44, alignment: .center)
            .contentShape(Rectangle())
        }
        .frame(height: 44)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isFocused ? Theme.accent : Color.clear, lineWidth: isFocused ? 2 : 0)
        )
        .focusable()
        .onMoveCommand { dir in
            switch dir {
            case .left: audio.seek(to: audio.currentTime - step)
            case .right: audio.seek(to: audio.currentTime + step)
            default: break
            }
        }
    }
}

/// tvOS 圆形媒体控制按钮：聚焦时青蓝发光放大；active 用于随机/循环状态的常亮提示
/// 供 RootView 迷你播放器、TrackRow 等复用
struct TVCircleButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var compact = false
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        let size: CGFloat = compact ? 52 : 62
        return configuration.label
            .foregroundColor(primary ? Color.white : (active ? Theme.accent : Theme.text))
            .frame(width: size, height: size)
            .background(
                primary
                    ? (isFocused ? Theme.accent : Theme.accentDeep.opacity(0.8))
                    : (isFocused ? Theme.accent.opacity(0.35)
                       : (active ? Theme.accent.opacity(0.16) : Theme.surface.opacity(0.7))),
                in: Circle()
            )
            .overlay(
                Circle()
                    .stroke(isFocused ? Theme.accent
                            : (active ? Theme.accent.opacity(0.65) : Theme.border),
                            lineWidth: isFocused ? 2.5 : 1)
            )
            .scaleEffect(isFocused ? 1.08 : 1.0)
            .shadow(color: isFocused ? Theme.accent.opacity(0.55) : .clear, radius: 14)
    }
}