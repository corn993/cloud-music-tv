import SwiftUI

/// 顶部导航「正在播放」页：专辑封面、滚动歌词、可遥控拖动的进度条与全部媒体控制
struct NowPlayingView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var router: NavRouter
    @State private var showDiagnostics = false

    private var track: Track? { audio.current }
    private var hasError: Bool { audio.errorMessage != nil }

    var body: some View {
        ZStack {
            Theme.backgroundGradient.ignoresSafeArea()

            // 低亮度氛围封面：保留层次但不影响文字对比度
            if let image = audio.artworkImage {
                Image(uiImage: image).resizable().scaledToFill()
                    .ignoresSafeArea()
                    .blur(radius: 70)
                    .opacity(0.16)
            } else if let s = track?.artworkURL, let url = URL(string: s) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                            .ignoresSafeArea()
                            .blur(radius: 70)
                            .opacity(0.16)
                    }
                }
            }
            Color.black.opacity(0.40).ignoresSafeArea()

            VStack(spacing: 18) {
                // 顶部状态条
                HStack {
                    HStack(spacing: 10) {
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
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(Theme.surface.opacity(0.8), in: Capsule())
                    .overlay(Capsule().stroke(Theme.border, lineWidth: 1))

                    Spacer()

                    Button {
                        withAnimation { showDiagnostics.toggle() }
                    } label: {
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

                // 主体：左封面与曲目信息，右歌词/诊断
                HStack(alignment: .top, spacing: 44) {
                    VStack(alignment: .leading, spacing: 18) {
                        ZStack {
                            Theme.card()
                            if let image = audio.artworkImage {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: 360, height: 360)
                                    .clipShape(RoundedRectangle(cornerRadius: 18))
                            } else if let s = track?.artworkURL, let url = URL(string: s) {
                                AsyncImage(url: url) { phase in
                                    if case .success(let image) = phase {
                                        image.resizable().scaledToFill()
                                            .frame(width: 360, height: 360)
                                            .clipShape(RoundedRectangle(cornerRadius: 18))
                                    } else {
                                        placeholderArt
                                    }
                                }
                            } else {
                                placeholderArt
                            }
                        }
                        .frame(width: 360, height: 360)
                        .shadow(color: .black.opacity(0.55), radius: 28, y: 16)

                        VStack(alignment: .leading, spacing: 6) {
                            Text(track?.title ?? "尚未选择歌曲")
                                .font(.system(size: 34, weight: .bold))
                                .foregroundColor(Theme.text)
                                .lineLimit(1)
                            Text(track?.artist.isEmpty == false ? (track?.artist ?? "") : "未知歌手")
                                .font(.title3.weight(.medium))
                                .foregroundColor(Theme.accent)
                                .lineLimit(1)
                            Text(track?.album ?? "")
                                .font(.subheadline)
                                .foregroundColor(Theme.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(width: 360, alignment: .leading)

                        HStack(spacing: 10) {
                            modeBadge(text: audio.shuffle ? "随机播放" : "顺序播放",
                                      active: audio.shuffle, icon: "shuffle")
                            modeBadge(text: audio.repeatMode.title,
                                      active: audio.repeatMode != .off,
                                      icon: audio.repeatMode == .one ? "repeat.1" : "repeat")
                        }

                        if audio.isLoading {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("正在获取直链并加载音频…")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                            }
                        }
                    }

                    Group {
                        if showDiagnostics || hasError {
                            diagnosticPanel
                        } else {
                            lyricPanel
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // 底部：tvOS 可聚焦进度条 + 遥控器可聚焦的全部控制按钮
                VStack(spacing: 10) {
                    VStack(spacing: 2) {
                        TVSeekBar(step: 15)
                            .padding(.horizontal, 12)

                        HStack {
                            Text(format(audio.currentTime))
                                .font(.caption.monospacedDigit())
                                .foregroundColor(Theme.text)
                            Spacer()
                            Text(format(audio.duration))
                                .font(.caption.monospacedDigit())
                                .foregroundColor(Theme.textSecondary)
                        }
                        .padding(.horizontal, 20)
                    }

                    HStack(spacing: 24) {
                        Button { audio.setShuffle(!audio.shuffle) } label: {
                            Image(systemName: "shuffle").font(.title2)
                        }
                        .buttonStyle(TVCircleButtonStyle(active: audio.shuffle))

                        Button { audio.previous() } label: {
                            Image(systemName: "backward.fill").font(.title2)
                        }
                        .buttonStyle(TVCircleButtonStyle())

                        Button { audio.seek(to: audio.currentTime - 15) } label: {
                            Image(systemName: "gobackward.15").font(.title2)
                        }
                        .buttonStyle(TVCircleButtonStyle())

                        Button { audio.toggle() } label: {
                            Image(systemName: audio.isLoading ? "ellipsis.circle.fill"
                                  : (audio.isPlaying ? "pause.circle.fill" : "play.circle.fill"))
                                .font(.system(size: 54))
                        }
                        .buttonStyle(TVCircleButtonStyle(primary: true))

                        Button { audio.seek(to: audio.currentTime + 15) } label: {
                            Image(systemName: "goforward.15").font(.title2)
                        }
                        .buttonStyle(TVCircleButtonStyle())

                        Button { audio.next() } label: {
                            Image(systemName: "forward.fill").font(.title2)
                        }
                        .buttonStyle(TVCircleButtonStyle())

                        Button { audio.cycleRepeatMode() } label: {
                            Image(systemName: audio.repeatMode == .one ? "repeat.1" : "repeat")
                                .font(.title2)
                        }
                        .buttonStyle(TVCircleButtonStyle(active: audio.repeatMode != .off))
                    }

                    Text("遥控器：聚焦进度条后轻点左右边缘调整进度 · 长按播放键可用系统面板拖动 · 播放/暂停键控制播放")
                        .font(.caption2)
                        .foregroundColor(Theme.textSecondary.opacity(0.85))
                }
                .padding(.horizontal, 32)
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 28)
        }
    }

    private func modeBadge(text: String, active: Bool, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.caption)
            Text(text).font(.caption.bold())
        }
        .foregroundColor(active ? Theme.accent : Theme.textSecondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Theme.surface.opacity(0.75), in: Capsule())
        .overlay(Capsule().stroke(active ? Theme.accent.opacity(0.55) : Theme.border, lineWidth: 1))
    }

    // MARK: - 滚动歌词

    private var lyricPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("同步歌词", systemImage: "quote.bubble.fill")
                    .font(.headline)
                    .foregroundColor(Theme.accent)
                Spacer()
                if !audio.lyrics.isEmpty {
                    Text("点按歌词可跳转")
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                }
            }
            .padding(.horizontal, 28)

            ZStack {
                Theme.card()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if audio.lyrics.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "music.quarternote.3")
                            .font(.system(size: 54))
                            .foregroundColor(Theme.accent.opacity(0.45))
                        Text("暂无同步歌词")
                            .font(.title2.bold())
                            .foregroundColor(Theme.text)
                        Text("可在「设置 → 封面与歌词 API」启用内置歌词接口或自定义 API，也可在歌曲同目录放同名 .lrc 文件")
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 48)
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 18) {
                                ForEach(Array(audio.lyrics.enumerated()), id: \.offset) { index, line in
                                    Button {
                                        audio.seek(to: line.time)
                                    } label: {
                                        Text(line.text.isEmpty ? "♪" : line.text)
                                            .font(.system(size: index == audio.currentLyricIndex ? 34 : 26,
                                                          weight: index == audio.currentLyricIndex ? .bold : .regular))
                                            .foregroundColor(lyricColor(index))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .id(index)
                                    .padding(.vertical, 2)
                                }
                            }
                            .padding(.horizontal, 32)
                            .padding(.vertical, 160)
                        }
                        .mask(
                            LinearGradient(
                                colors: [.clear, .white.opacity(0.3), .white, .white, .white.opacity(0.3), .clear],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                        .onChange(of: audio.currentLyricIndex) { _, idx in
                            if idx >= 0 {
                                withAnimation(.easeInOut(duration: 0.35)) {
                                    proxy.scrollTo(idx, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
            .frame(height: 430)
        }
    }

    // MARK: - 红字诊断面板

    private var diagnosticPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("播放诊断", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundColor(Theme.danger)
                Spacer()
                Button { audio.retry() } label: {
                    Label("重试播放", systemImage: "arrow.clockwise")
                        .font(.caption.bold())
                }
                .buttonStyle(TVPillButtonStyle())
                if hasError {
                    Button { showDiagnostics = false } label: { Text("看歌词") }
                        .buttonStyle(TVPillButtonStyle())
                }
            }
            .padding(.horizontal, 28)

            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(Theme.danger.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(Theme.danger.opacity(0.45), lineWidth: 1.5)
                    )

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
            .frame(height: 430)
        }
    }

    private var placeholderArt: some View {
        ZStack {
            LinearGradient(colors: [Theme.accentDeep.opacity(0.45), Theme.surface],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.quarternote.3")
                .font(.system(size: 88))
                .foregroundColor(Theme.accent.opacity(0.7))
        }
        .frame(width: 360, height: 360)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func lyricColor(_ index: Int) -> Color {
        if index == audio.currentLyricIndex { return Theme.accent }
        if index < audio.currentLyricIndex { return Theme.textSecondary.opacity(0.42) }
        return Theme.text.opacity(0.72)
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 圆形媒体控制按钮：聚焦时青蓝发光放大；active 用于随机/循环状态的常亮提示
struct TVCircleButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var compact = false
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        let size: CGFloat = primary ? 92 : (compact ? 52 : 62)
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

/// tvOS 可聚焦进度条：Slider 在 tvOS 不受支持，使用 focusable + onMoveCommand 响应遥控器边缘轻点
struct TVSeekBar: View {
    @EnvironmentObject var audio: AudioEngine
    @Environment(\.isFocused) private var isFocused
    var step: Double = 15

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
