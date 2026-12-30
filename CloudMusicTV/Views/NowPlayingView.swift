import SwiftUI

/// Apple Music 风格歌词沉浸页：
/// - 全屏专辑图模糊 + 封面取色流光背景
/// - 顶部居中短横条
/// - 左侧大圆角实体专辑封面，下方歌名、歌手、收藏星标与更多按钮
/// - 右侧全屏同步大歌词，当前行高亮并逐字渐亮，上下行渐隐，歌词不响应点击跳转
/// - 底部完整控制 UI（进度条、随机、上下曲、播放/暂停、循环），5 秒无操作自动隐藏，无诊断信息
struct NowPlayingView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var router: NavRouter
    @State private var controlsVisible = true
    @State private var idleTask: Task<Void, Never>?
    @State private var isFavorite = false
    @State private var showMore = false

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

            // Apple Music 式柔和压暗，保证任意封面色彩下歌词与曲目信息清晰
            Color.black.opacity(0.30)
                .ignoresSafeArea()

            mainStage
                .ignoresSafeArea()

            // 底部控制浮层（5 秒自动淡出）
            overlayUI

            if showMore {
                moreMenu
            }
        }
        .focusable()
        .onMoveCommand { _ in wakeUI() }
        .onTapGesture { wakeUI() }
        .onAppear {
            audio.onRemoteInteraction = { self.wakeUI() }
            syncFavorite()
            wakeUI()
        }
        .onDisappear {
            idleTask?.cancel()
            idleTask = nil
            audio.onRemoteInteraction = nil
        }
        // 播放状态变化（含遥控器控制）唤醒控制 UI，歌词滚动等自动变化不唤醒
        .onChange(of: audio.isPlaying) { _, _ in wakeUI() }
        .onChange(of: audio.current?.id) { _, _ in
            syncFavorite()
            wakeUI()
        }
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
                showMore = false
            }
        }
    }

    private func syncFavorite() {
        if let current = track {
            isFavorite = TokenStore.shared.isFavorite(current.id)
        } else {
            isFavorite = false
        }
    }

    // MARK: - 主舞台：顶部指示条 + 左封面 / 右歌词

    private var mainStage: some View {
        VStack(spacing: 0) {
            // 参考图顶部的短白横条
            Capsule()
                .fill(Color.white.opacity(0.62))
                .frame(width: 88, height: 5)
                .padding(.top, 20)

            Spacer(minLength: 0)

            HStack(alignment: .center, spacing: 72) {
                trackColumn
                    .frame(width: 560, alignment: .leading)

                LyricsStage()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 96)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 左侧：实体大封面 + 歌名/歌手 + 收藏/更多
    private var trackColumn: some View {
        VStack(alignment: .leading, spacing: 24) {
            bigArtwork

            VStack(alignment: .leading, spacing: 6) {
                Text(track?.title ?? "未播放")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 2)

                Text(track?.artist.isEmpty == false ? (track?.artist ?? "") : "未知歌手")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundColor(.white.opacity(0.74))
                    .lineLimit(1)
            }

            HStack(spacing: 20) {
                Button {
                    if let current = track {
                        isFavorite = TokenStore.shared.toggleFavorite(current)
                    }
                    wakeUI()
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundColor(isFavorite ? Theme.accent : .white)
                }
                .buttonStyle(TVStageIconButtonStyle())

                Button {
                    showMore.toggle()
                    wakeUI()
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(.white)
                }
                .buttonStyle(TVStageIconButtonStyle())
            }
        }
    }

    /// Apple Music 实体封面卡片：不透明深色底 + 圆角封面 + 高光描边与投影，不会透出背景
    private var bigArtwork: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.20), Color(white: 0.08)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .clipShape(RoundedRectangle(cornerRadius: 26))

            if let image = audio.artworkImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .clipShape(RoundedRectangle(cornerRadius: 26))
            } else if let urlString = track?.artworkURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 26))
                    } else {
                        artPlaceholder
                    }
                }
            } else {
                artPlaceholder
            }
        }
        .frame(width: 520, height: 520)
        .overlay(
            RoundedRectangle(cornerRadius: 26)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 34, y: 16)
    }

    private var artPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.accent.opacity(0.32), Color(white: 0.10)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
                .font(.system(size: 84, weight: .light))
                .foregroundColor(.white.opacity(0.62))
        }
        .clipShape(RoundedRectangle(cornerRadius: 26))
    }

    /// 更多操作面板
    private var moreMenu: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    showMore = false
                    wakeUI()
                }
            VStack(alignment: .leading, spacing: 6) {
                Text(track?.title ?? "未播放")
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.bottom, 10)

                Button {
                    if let current = track {
                        isFavorite = TokenStore.shared.toggleFavorite(current)
                    }
                    showMore = false
                    wakeUI()
                } label: {
                    Label(isFavorite ? "取消收藏" : "收藏这首歌",
                          systemImage: isFavorite ? "star.slash" : "star")
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(TVPillButtonStyle())

                Button {
                    showMore = false
                    router.tab = .library
                } label: {
                    Label("前往曲库", systemImage: "music.note.list")
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(TVPillButtonStyle())

                if let album = track?.album, !album.isEmpty {
                    Text("专辑：\(album)")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.55))
                        .padding(.top, 8)
                }
            }
            .padding(28)
            .frame(width: 420)
            .background(Theme.surfaceElevated.opacity(0.96), in: RoundedRectangle(cornerRadius: 24))
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.6), radius: 32)
        }
    }

    // MARK: - 控制层（5 秒无操作自动淡出）

    private var overlayUI: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            bottomControls
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea()
        .opacity(controlsVisible ? 1 : 0)
        .disabled(!controlsVisible)
        .allowsHitTesting(controlsVisible)
        .animation(.easeInOut(duration: 0.35), value: controlsVisible)
    }

    private var bottomControls: some View {
        VStack(spacing: 14) {
            // 控制按钮行（Apple Music 标准顺序：随机 / 上一曲 / 播放暂停 / 下一曲 / 循环）
            HStack(spacing: 44) {
                Button { audio.setShuffle(!audio.shuffle) } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(audio.shuffle ? Theme.accent : .white.opacity(0.9))
                }
                .buttonStyle(TVMediaButtonStyle(active: audio.shuffle))

                Button { audio.previous() } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.white)
                }
                .buttonStyle(TVMediaButtonStyle())

                Button { audio.toggle() } label: {
                    Image(systemName: audio.isLoading ? "ellipsis" : (audio.isPlaying ? "pause.fill" : "play.fill"))
                        .font(.system(size: 40))
                        .foregroundColor(.white)
                }
                .buttonStyle(TVMediaButtonStyle(primary: true))

                Button { audio.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.white)
                }
                .buttonStyle(TVMediaButtonStyle())

                Button { audio.cycleRepeatMode() } label: {
                    Image(systemName: audio.repeatMode == .one ? "repeat.1" : "repeat")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(audio.repeatMode != .off ? Theme.accent : .white.opacity(0.9))
                }
                .buttonStyle(TVMediaButtonStyle(active: audio.repeatMode != .off))
            }
            .frame(maxWidth: .infinity)
            .layoutPriority(1)

            // 进度条（时间标签固定不换行）
            HStack(spacing: 18) {
                Text(format(audio.currentTime))
                    .font(.system(size: 20, weight: .medium).monospacedDigit())
                    .foregroundColor(.white.opacity(0.82))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 82, alignment: .trailing)
                TVSeekBar(step: 5, onInteract: { self.wakeUI() })
                    .frame(maxWidth: 1240)
                Text(format(audio.duration))
                    .font(.system(size: 20, weight: .medium).monospacedDigit())
                    .foregroundColor(.white.opacity(0.62))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 82, alignment: .leading)
            }
        }
        .padding(.horizontal, 96)
        .padding(.top, 24)
        .padding(.bottom, 26)
        .background(
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.22), Color.black.opacity(0.68)],
                startPoint: .top, endPoint: .bottom
            )
        )
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 全屏大歌词：Apple Music 式大字高亮 + 逐字渐亮，上下渐隐，点击歌词不跳转
private struct LyricsStage: View {
    @EnvironmentObject var audio: AudioEngine

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                if audio.lyrics.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "music.quarternote.3")
                            .font(.system(size: 64))
                            .foregroundColor(.white.opacity(0.28))
                        Text(audio.current?.title ?? "准备播放")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundColor(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 600)
                } else {
                    LazyVStack(alignment: .leading, spacing: 34) {
                        ForEach(Array(audio.lyrics.enumerated()), id: \.offset) { index, line in
                            let content = line.text.isEmpty ? "♪" : line.text
                            if index == audio.currentLyricIndex {
                                // Coda 风格逐字渐亮：按当前行内的时间进度从左向右点亮
                                ZStack(alignment: .leading) {
                                    Text(content)
                                        .font(lineFont(index))
                                        .foregroundColor(.white.opacity(0.48))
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
                                .shadow(color: .black.opacity(0.45), radius: 10, y: 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                            } else {
                                Text(content)
                                    .font(lineFont(index))
                                    .foregroundColor(lineColor(index))
                                    .shadow(color: .black.opacity(0.45), radius: 10, y: 2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(index)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 320)
                }
            }
            // 中心段完全不透明，仅上下边缘渐隐，避免整体被压暗
            .mask(
                LinearGradient(
                    colors: [.clear, .black, .black, .clear],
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
        case 0: return .system(size: 78, weight: .bold)
        case 1: return .system(size: 54, weight: .semibold)
        case 2: return .system(size: 42, weight: .medium)
        default: return .system(size: 36, weight: .regular)
        }
    }

    private func lineColor(_ index: Int) -> Color {
        let distance = abs(index - audio.currentLyricIndex)
        switch distance {
        case 1: return .white.opacity(0.42)
        case 2: return .white.opacity(0.28)
        default: return .white.opacity(0.18)
        }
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
                Capsule().fill(Color.white.opacity(0.24))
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

/// 封面下方星标 / 更多小按钮：聚焦白底黑图标
private struct TVStageIconButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 58, height: 58)
            .background(
                Circle().fill(isFocused ? Color.white : Color.white.opacity(0.16))
            )
            .overlay(
                Circle().stroke(Color.white.opacity(isFocused ? 0.9 : 0.22), lineWidth: 1)
            )
            .foregroundColor(isFocused ? Color.black : Color.white)
            .scaleEffect(isFocused ? 1.08 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// Apple Music 风格媒体控制按钮：聚焦时柔和玻璃高亮，无圆圈描边
private struct TVMediaButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, primary ? 28 : 18)
            .padding(.vertical, primary ? 14 : 12)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(isFocused ? Color.white.opacity(0.24)
                          : (active ? Theme.accent.opacity(0.14) : Color.white.opacity(0.06)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isFocused ? Color.white.opacity(0.65) : Color.clear,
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
