import SwiftUI

/// Apple Music 风格全屏播放页：
/// - 专辑图模糊铺满全屏作背景
/// - 全屏同步歌词，当前行高亮，歌词不响应点击跳转
/// - 顶部曲目信息 + 底部完整控制 UI（进度条、播放/暂停、上下曲、随机、循环），无圆圈描边
/// - 任意遥控器操作 / 点击后 5 秒无操作，全部控制 UI 自动淡出，只留歌词与背景
struct NowPlayingView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var router: NavRouter
    @State private var controlsVisible = true
    @State private var idleTask: Task<Void, Never>?

    private static let idleSeconds: UInt64 = 5
    private var track: Track? { audio.current }
    private var palette: ArtworkColors {
        if let image = audio.artworkImage {
            return ArtworkPalette.extract(from: image, cacheKey: track?.id ?? "current")
        }
        return .fallback
    }

    var body: some View {
        ZStack {
            FluidArtworkBackground(
                artwork: audio.artworkImage,
                artworkURL: track?.artworkURL,
                colors: palette,
                playing: audio.isPlaying
            )
            .ignoresSafeArea()

            LyricsStage()
                .ignoresSafeArea()

            overlayUI
        }
        .focusable()
        .onMoveCommand { _ in wakeUI() }
        .onTapGesture { wakeUI() }
        .onAppear {
            audio.onRemoteInteraction = { self.wakeUI() }
            wakeUI()
        }
        .onDisappear {
            idleTask?.cancel()
            idleTask = nil
            audio.onRemoteInteraction = nil
        }
        // 播放状态变化（含遥控器控制）唤醒控制 UI，歌词滚动等自动变化不唤醒
        .onChange(of: audio.isPlaying) { _, _ in wakeUI() }
        .onChange(of: audio.current?.id) { _, _ in wakeUI() }
        .onChange(of: audio.shuffle) { _, _ in wakeUI() }
        .onChange(of: audio.repeatMode) { _, _ in wakeUI() }
    }

    // MARK: - 自动隐藏

    private func wakeUI() {
        idleTask?.cancel()
        withAnimation(.easeOut(duration: 0.22)) {
            controlsVisible = true
        }
        idleTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.idleSeconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.4)) {
                controlsVisible = false
            }
        }
    }

    // MARK: - 控制层（5 秒无操作自动淡出）

    private var overlayUI: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 0)
            bottomControls
        }
        .opacity(controlsVisible ? 1 : 0)
        .disabled(!controlsVisible)
        .allowsHitTesting(controlsVisible)
        .animation(.easeInOut(duration: 0.35), value: controlsVisible)
    }

    private var topBar: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("正在播放")
                    .font(.caption.bold())
                    .foregroundColor(Theme.accent)
                if let track = track {
                    Text(track.title)
                        .font(.title3.bold())
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(track.artist.isEmpty ? "未知歌手" : track.artist)
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.68))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 20)
            if let track = track, audio.queue.count > 1,
               let idx = audio.queue.firstIndex(where: { $0.id == track.id }) {
                Text("\(idx + 1) / \(audio.queue.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.7))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.12), in: Capsule())
            }
            Button { router.tab = .library } label: {
                Label("曲库", systemImage: "music.note.list")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(TVGlassButtonStyle())
        }
        .padding(.horizontal, 64)
        .padding(.top, 20)
    }

    private var bottomControls: some View {
        VStack(spacing: 20) {
            // 进度条
            HStack(spacing: 16) {
                Text(format(audio.currentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 52, alignment: .trailing)
                TVSeekBar(step: 5, onInteract: { self.wakeUI() })
                    .frame(maxWidth: 900)
                Text(format(audio.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.55))
                    .frame(width: 52, alignment: .leading)
            }

            // 主控制行：左 专辑小图+歌名 / 中 播放控制 / 右 模式状态
            HStack(spacing: 16) {
                HStack(spacing: 16) {
                    miniArtwork
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track?.title ?? "未播放")
                            .font(.headline)
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text(track?.artist.isEmpty == false ? (track?.artist ?? "") : "")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: 420, alignment: .leading)

                Spacer(minLength: 24)

                HStack(spacing: 26) {
                    Button { audio.setShuffle(!audio.shuffle) } label: {
                        Image(systemName: "shuffle")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(audio.shuffle ? Theme.accent : .white.opacity(0.85))
                    }
                    .buttonStyle(TVMediaButtonStyle(active: audio.shuffle))

                    Button { audio.previous() } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 26))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(TVMediaButtonStyle())

                    Button { audio.toggle() } label: {
                        Image(systemName: audio.isLoading ? "ellipsis" : (audio.isPlaying ? "pause.fill" : "play.fill"))
                            .font(.system(size: 34))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(TVMediaButtonStyle(primary: true))

                    Button { audio.next() } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 26))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(TVMediaButtonStyle())

                    Button { audio.cycleRepeatMode() } label: {
                        Image(systemName: audio.repeatMode == .one ? "repeat.1" : "repeat")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(audio.repeatMode != .off ? Theme.accent : .white.opacity(0.85))
                    }
                    .buttonStyle(TVMediaButtonStyle(active: audio.repeatMode != .off))
                }

                Spacer(minLength: 24)

                HStack(spacing: 8) {
                    if audio.shuffle {
                        Image(systemName: "shuffle").font(.caption).foregroundColor(Theme.accent)
                    }
                    Text(audio.repeatMode.title)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
                .frame(maxWidth: 420, alignment: .trailing)
            }
        }
        .padding(.horizontal, 64)
        .padding(.bottom, 44)
    }

    private var miniArtwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.1))
            if let image = audio.artworkImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else if let urlString = track?.artworkURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        Image(systemName: "music.note")
                            .font(.title2)
                            .foregroundColor(.white.opacity(0.5))
                    }
                }
            } else {
                Image(systemName: "music.note")
                    .font(.title2)
                    .foregroundColor(.white.opacity(0.5))
            }
        }
        .frame(width: 76, height: 76)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.18), lineWidth: 1))
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 全屏歌词：Apple Music 风格居中栏、当前行高亮、上下淡出，点击歌词不跳转
private struct LyricsStage: View {
    @EnvironmentObject var audio: AudioEngine

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                if audio.lyrics.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "music.quarternote.3")
                            .font(.system(size: 70))
                            .foregroundColor(.white.opacity(0.28))
                        Text(audio.current?.title ?? "准备播放")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundColor(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 600)
                } else {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(Array(audio.lyrics.enumerated()), id: \.offset) { index, line in
                            let content = line.text.isEmpty ? "♪" : line.text
                            if index == audio.currentLyricIndex {
                                // Coda 风格逐字渐亮：按当前行内的时间进度从左向右点亮
                                ZStack(alignment: .leading) {
                                    Text(content)
                                        .font(lineFont(index))
                                        .foregroundColor(.white.opacity(0.42))
                                    Text(content)
                                        .font(lineFont(index))
                                        .foregroundColor(.white)
                                        .mask(
                                            GeometryReader { g in
                                                Rectangle()
                                                    .frame(width: g.size.width * revealProgress(index),
                                                           alignment: .leading)
                                            }
                                        )
                                }
                                .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                            } else {
                                Text(content)
                                    .font(lineFont(index))
                                    .foregroundColor(lineColor(index))
                                    .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(index)
                            }
                        }
                    }
                    .frame(maxWidth: 960, alignment: .leading)
                    .padding(.horizontal, 80)
                    .padding(.vertical, 260)
                }
            }
            .mask(
                LinearGradient(
                    colors: [.clear, .black.opacity(0.45), .black.opacity(0.45), .clear],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .onChange(of: audio.currentLyricIndex) { _, idx in
                guard idx >= 0 else { return }
                withAnimation(.easeInOut(duration: 0.4)) {
                    proxy.scrollTo(idx, anchor: .center)
                }
            }
        }
    }

    private func lineFont(_ index: Int) -> Font {
        let distance = abs(index - audio.currentLyricIndex)
        switch distance {
        case 0: return .system(size: 46, weight: .bold)
        case 1: return .system(size: 34, weight: .semibold)
        case 2: return .system(size: 28, weight: .medium)
        default: return .system(size: 26, weight: .regular)
        }
    }

    private func lineColor(_ index: Int) -> Color {
        if index == audio.currentLyricIndex { return .white }
        if index < audio.currentLyricIndex { return .white.opacity(0.34) }
        return .white.opacity(0.55)
    }

    /// 当前行内的逐字渐亮进度（0...1）
    private func revealProgress(_ index: Int) -> CGFloat {
        guard audio.lyrics.indices.contains(index) else { return 1 }
        let start = audio.lyrics[index].time
        let end = index + 1 < audio.lyrics.count ? audio.lyrics[index + 1].time : start + 4
        let span = max(0.6, min(end - start, 8))
        return CGFloat(min(1, max(0, (audio.currentTime - start) / span)))
    }
}

/// tvOS 可聚焦进度条：Slider 在 tvOS 不受支持，使用 focusable + onMoveCommand
struct TVSeekBar: View {
    @EnvironmentObject var audio: AudioEngine
    @Environment(\.isFocused) private var isFocused
    var step: Double = 5
    var onInteract: (() -> Void)?

    private var progress: Double {
        guard audio.duration.isFinite && audio.duration > 0 else { return 0 }
        return min(1, max(0, audio.currentTime / audio.duration))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.22))
                    .frame(height: isFocused ? 8 : 6)
                Capsule().fill(Color.white)
                    .frame(width: max(6, geo.size.width * progress), height: isFocused ? 8 : 6)
                Circle().fill(Color.white)
                    .frame(width: isFocused ? 20 : 0, height: isFocused ? 20 : 0)
                    .offset(x: max(0, geo.size.width * progress - (isFocused ? 10 : 0)))
                    .shadow(color: .black.opacity(0.45), radius: 5)
            }
            .frame(height: 36, alignment: .center)
            .contentShape(Rectangle())
        }
        .frame(height: 36)
        .focusable()
        .onMoveCommand { dir in
            switch dir {
            case .left: audio.seek(to: audio.currentTime - step)
            case .right: audio.seek(to: audio.currentTime + step)
            default: break
            }
            onInteract?()
        }
    }
}

/// Apple Music 风格媒体控制按钮：聚焦时柔和玻璃高亮，无圆圈描边
private struct TVMediaButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, primary ? 26 : 16)
            .padding(.vertical, primary ? 14 : 12)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(isFocused ? Color.white.opacity(0.22)
                          : (active ? Theme.accent.opacity(0.12) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isFocused ? Color.white.opacity(0.6) : Color.clear,
                            lineWidth: isFocused ? 1.5 : 0)
            )
            .scaleEffect(isFocused ? 1.1 : 1.0)
            .shadow(color: isFocused ? Color.black.opacity(0.35) : .clear, radius: 10)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// 半透明玻璃小按钮（顶部「曲库」入口，供其他视图复用）
struct TVGlassButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(
                Capsule().fill(isFocused ? Color.white.opacity(0.28) : Color.white.opacity(0.12))
            )
            .overlay(
                Capsule().stroke(isFocused ? Color.white.opacity(0.7) : Color.white.opacity(0.18),
                                 lineWidth: isFocused ? 1.5 : 1)
            )
            .scaleEffect(isFocused ? 1.05 : 1.0)
    }
}

/// Apple Music 风格圆形媒体按钮：聚焦时白底黑图标，主按钮常态 Music 红
struct TVCircleButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var compact = false
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        let size: CGFloat = compact ? 52 : 62
        return configuration.label
            .foregroundColor(isFocused ? Color.black
                             : (active ? Theme.accent : (primary ? Color.white : Theme.text)))
            .frame(width: size, height: size)
            .background(
                isFocused ? Color.white
                    : (primary ? Theme.accent
                       : (active ? Theme.accent.opacity(0.18) : Theme.surfaceElevated)),
                in: Circle()
            )
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .shadow(color: isFocused ? Color.black.opacity(0.3) : .clear, radius: 8)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}
