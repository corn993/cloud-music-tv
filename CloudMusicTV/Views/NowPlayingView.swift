import SwiftUI

/// Apple Music / Coda 风格歌词沉浸页：
/// - 全屏专辑图模糊 + 封面取色流光背景
/// - 左侧实体专辑封面、歌名、歌手、收藏星标与更多按钮（均可聚焦）
/// - 右侧大歌词：仅清晰显示「当前句 + 下一句」，已播与未播行用阴影遮罩，整体右移并放大，垂直居中不溢出
/// - 底部完整控制 UI：进度条 + 当前/总时间 + 随机/上下曲/播放暂停/循环，全部在安全区内可聚焦可按下
/// - 5 秒无操作自动隐藏；隐藏时遥控器方向键可唤醒；歌词加载完成自动唤醒
struct NowPlayingView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var router: NavRouter
    @FocusState private var focus: FocusArea?
    @FocusState private var menuFocus: MenuFocus?
    @State private var controlsVisible = true
    @State private var idleTask: Task<Void, Never>?
    @State private var isFavorite = false
    @State private var showMore = false

    enum FocusArea: Hashable {
        case favorite, more, shuffle, previous, playPause, next, repeatMode, seek, wake
    }

    enum MenuFocus: Hashable {
        case close, favorite, library
    }

    private static let idleSeconds: UInt64 = 5
    private var track: Track? { audio.current }
    private var palette: ArtworkColors {
        if let image = audio.artworkImage {
            return ArtworkPalette.extract(from: image, cacheKey: track?.id ?? "current")
        }
        return .fallback
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            backdrop
            wakeAnchor
            mainStage
                .ignoresSafeArea()
            overlayUI
                .frame(maxWidth: .infinity, alignment: .bottom)
            if showMore {
                moreMenu
            }
        }
        .onAppear {
            audio.onRemoteInteraction = { self.wakeUI() }
            syncFavorite()
            wakeUI()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                if self.focus == nil { self.focus = .playPause }
            }
        }
        .onDisappear {
            idleTask?.cancel()
            idleTask = nil
            audio.onRemoteInteraction = nil
        }
        .onChange(of: audio.isPlaying) { _, _ in wakeUI() }
        .onChange(of: audio.current?.id) { _, _ in
            syncFavorite()
            wakeUI()
        }
        .onChange(of: audio.shuffle) { _, _ in wakeUI() }
        .onChange(of: audio.repeatMode) { _, _ in wakeUI() }
        // 歌词加载完成时唤醒 UI，避免加载耗时超过 5 秒后进度条与控制按钮不可见
        .onChange(of: audio.lyrics.isEmpty) { _, _ in wakeUI() }
        .onChange(of: showMore) { _, showing in
            if showing {
                idleTask?.cancel()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    self.menuFocus = .close
                }
            } else {
                wakeUI(restoreFocus: true)
            }
        }
        // 遥控器移动焦点时保持 UI 常亮
        .onChange(of: focus) { _, newValue in
            if newValue != nil { wakeUI() }
        }
    }

    // MARK: - 自动隐藏

    private var backdrop: some View {
        ZStack {
            FluidArtworkBackground(
                artwork: audio.artworkImage,
                artworkURL: track?.artworkURL,
                colors: palette,
                playing: audio.isPlaying
            )
            .ignoresSafeArea()

            Color.black.opacity(0.30)
                .ignoresSafeArea()
                .onTapGesture { wakeUI() }
        }
    }

    /// UI 隐藏时的焦点锚点：遥控器按任意方向键即可聚焦它，body 的 onChange(of: focus) 随即唤醒控制条
    @ViewBuilder
    private var wakeAnchor: some View {
        if !controlsVisible && !showMore {
            Button {
                wakeUI(restoreFocus: true)
            } label: {
                Color.clear.frame(width: 4, height: 4)
            }
            .buttonStyle(.plain)
            .focused($focus, equals: .wake)
        }
    }

    private func wakeUI(restoreFocus: Bool = true) {
        idleTask?.cancel()
        withAnimation(.easeOut(duration: 0.22)) {
            controlsVisible = true
        }
        if restoreFocus && focus == nil && !showMore {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                if self.focus == nil && !self.showMore { self.focus = .playPause }
            }
        }
        idleTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.idleSeconds * 1_000_000_000)
            guard !Task.isCancelled, !self.showMore else { return }
            withAnimation(.easeInOut(duration: 0.4)) {
                controlsVisible = false
                focus = nil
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

            HStack(alignment: .center, spacing: 36) {
                trackColumn
                    .frame(width: 540, alignment: .leading)

                LyricsStage()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // 歌词整体往右一点
                    .padding(.leading, 44)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 80)
            // 给底部进度条/时间/控制按钮留足空间，避免被电视边缘裁掉
            .padding(.bottom, 215)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 左侧：实体大封面 + 歌名/歌手 + 收藏/更多
    private var trackColumn: some View {
        VStack(alignment: .leading, spacing: 20) {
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
                }
                .buttonStyle(TVStageIconButtonStyle(focused: focus == .favorite))
                .focused($focus, equals: .favorite)

                Button {
                    showMore.toggle()
                    wakeUI()
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 26, weight: .bold))
                }
                .buttonStyle(TVStageIconButtonStyle(focused: focus == .more))
                .focused($focus, equals: .more)
            }
        }
    }

    /// Apple Music 实体封面卡片：优先显示高清专辑图（album.picUrl），不透明深色底 + 高光描边投影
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

    /// 更多操作面板：带明确「返回」按钮并自动聚焦，确保遥控器可以退出
    private var moreMenu: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    showMore = false
                }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(track?.title ?? "未播放")
                        .font(.headline)
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        showMore = false
                    } label: {
                        Label("返回", systemImage: "chevron.left")
                            .foregroundColor(.white)
                    }
                    .buttonStyle(TVPillButtonStyle())
                    .focused($menuFocus, equals: .close)
                }
                .padding(.bottom, 12)

                Button {
                    if let current = track {
                        isFavorite = TokenStore.shared.toggleFavorite(current)
                    }
                    showMore = false
                } label: {
                    Label(isFavorite ? "取消收藏" : "收藏这首歌",
                          systemImage: isFavorite ? "star.slash" : "star")
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(TVPillButtonStyle())
                .focused($menuFocus, equals: .favorite)

                Button {
                    showMore = false
                    router.tab = .library
                } label: {
                    Label("前往曲库", systemImage: "music.note.list")
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(TVPillButtonStyle())
                .focused($menuFocus, equals: .library)

                if let album = track?.album, !album.isEmpty {
                    Text("专辑：\(album)")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.55))
                        .padding(.top, 8)
                }
            }
            .padding(28)
            .frame(width: 480)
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
        bottomControls
            .opacity(controlsVisible ? 1 : 0)
            .disabled(!controlsVisible)
            .allowsHitTesting(controlsVisible)
            .animation(.easeInOut(duration: 0.35), value: controlsVisible)
    }

    private var bottomControls: some View {
        VStack(spacing: 16) {
            // 控制按钮行（Apple Music 标准顺序：随机 / 上一曲 / 播放暂停 / 下一曲 / 循环）
            HStack(spacing: 48) {
                Button { audio.setShuffle(!audio.shuffle) } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(focus == .shuffle ? .black
                                         : (audio.shuffle ? Theme.accent : .white.opacity(0.9)))
                }
                .buttonStyle(TVMediaButtonStyle(focused: focus == .shuffle, active: audio.shuffle))
                .focused($focus, equals: .shuffle)

                Button { audio.previous() } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 30))
                        .foregroundColor(focus == .previous ? .black : .white)
                }
                .buttonStyle(TVMediaButtonStyle(focused: focus == .previous))
                .focused($focus, equals: .previous)

                Button { audio.toggle() } label: {
                    Image(systemName: audio.isLoading ? "ellipsis" : (audio.isPlaying ? "pause.fill" : "play.fill"))
                        .font(.system(size: 40))
                        .foregroundColor(focus == .playPause ? .black : .white)
                }
                .buttonStyle(TVMediaButtonStyle(focused: focus == .playPause, primary: true))
                .focused($focus, equals: .playPause)

                Button { audio.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 30))
                        .foregroundColor(focus == .next ? .black : .white)
                }
                .buttonStyle(TVMediaButtonStyle(focused: focus == .next))
                .focused($focus, equals: .next)

                Button { audio.cycleRepeatMode() } label: {
                    Image(systemName: audio.repeatMode == .one ? "repeat.1" : "repeat")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(focus == .repeatMode ? .black
                                         : (audio.repeatMode != .off ? Theme.accent : .white.opacity(0.9)))
                }
                .buttonStyle(TVMediaButtonStyle(focused: focus == .repeatMode, active: audio.repeatMode != .off))
                .focused($focus, equals: .repeatMode)
            }
            .frame(maxWidth: .infinity)
            .layoutPriority(1)

            // 进度条 + 当前时间 / 总时间（固定在最下方安全区内，确保完整可见）
            HStack(spacing: 18) {
                Text(format(audio.currentTime))
                    .font(.system(size: 20, weight: .medium).monospacedDigit())
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 82, alignment: .trailing)
                TVSeekBar(step: 5, onInteract: { self.wakeUI() })
                    .frame(maxWidth: 1240)
                    .focused($focus, equals: .seek)
                Text(format(audio.duration))
                    .font(.system(size: 20, weight: .medium).monospacedDigit())
                    .foregroundColor(.white.opacity(0.70))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 82, alignment: .leading)
            }
            .padding(.horizontal, 12)
        }
        .padding(.horizontal, 96)
        .padding(.top, 22)
        // 加大底部留白，避开电视 overscan 裁切
        .padding(.bottom, 58)
        .background(
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.25), Color.black.opacity(0.72)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 右侧大歌词：只清晰显示「当前句 + 下一句」，已播 / 未播行用柔和阴影遮罩；垂直居中，不溢出屏幕
private struct LyricsStage: View {
    @EnvironmentObject var audio: AudioEngine

    private var idx: Int { audio.currentLyricIndex }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            ZStack(alignment: .center) {
                if audio.lyrics.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "music.quarternote.3")
                            .font(.system(size: 64))
                            .foregroundColor(.white.opacity(0.28))
                        Text(audio.current?.title ?? "准备播放")
                            .font(.system(size: 42, weight: .semibold))
                            .foregroundColor(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 20) {
                        slot(-1)
                        slot(0)
                        slot(1)
                        slot(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(.easeInOut(duration: 0.3), value: audio.currentLyricIndex)

                    // 已播歌词顶部柔和阴影遮罩（只压暗已播行，不遮当前句）
                    LinearGradient(
                        colors: [Color.black.opacity(0.65), Color.clear],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: 68)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)

                    // 未播歌词底部柔和阴影遮罩（只压暗未播行，不遮下一句）
                    LinearGradient(
                        colors: [Color.clear, Color.black.opacity(0.68)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: 80)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func slot(_ offset: Int) -> some View {
        let i = idx + offset
        if audio.lyrics.indices.contains(i) {
            let content = audio.lyrics[i].text.isEmpty ? "♪" : audio.lyrics[i].text
            switch offset {
            case 0:
                // 当前句：88pt 粗白 + 逐字渐亮
                ZStack(alignment: .leading) {
                    Text(content)
                        .font(.system(size: 88, weight: .bold))
                        .foregroundColor(.white.opacity(0.42))
                    Text(content)
                        .font(.system(size: 88, weight: .bold))
                        .foregroundColor(.white)
                        .mask(
                            GeometryReader { g in
                                Rectangle()
                                    .frame(width: g.size.width * revealProgress(i), alignment: .leading)
                            }
                        )
                }
                .lineLimit(2)
                .shadow(color: .black.opacity(0.55), radius: 12, y: 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id("current")
            case 1:
                // 下一句：62pt 半亮
                Text(content)
                    .font(.system(size: 62, weight: .semibold))
                    .foregroundColor(.white.opacity(0.72))
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id("next")
            default:
                // 已播 / 未播：压暗 + 虚化，被上下阴影遮罩覆盖
                Text(content)
                    .font(.system(size: 40, weight: .regular))
                    .foregroundColor(.white.opacity(0.16))
                    .blur(radius: 2)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id("far-\(offset)")
            }
        } else {
            Text(" ")
                .font(.system(size: offset == 0 ? 88 : (offset == 1 ? 62 : 40)))
                .frame(maxWidth: .infinity, alignment: .leading)
                .id("empty-\(offset)")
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
                Capsule().fill(Color.white.opacity(0.28))
                    .frame(height: isFocused ? 10 : 7)
                Capsule().fill(isFocused ? Theme.accent : Color.white)
                    .frame(width: max(7, geo.size.width * progress), height: isFocused ? 10 : 7)
                Circle().fill(Color.white)
                    .frame(width: isFocused ? 22 : 0, height: isFocused ? 22 : 0)
                    .offset(x: max(0, geo.size.width * progress - (isFocused ? 11 : 0)))
                    .shadow(color: .black.opacity(0.45), radius: 5)
            }
            .frame(height: 40, alignment: .center)
            .contentShape(Rectangle())
        }
        .frame(height: 40)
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
    @Environment(\.isFocused) private var envFocused
    var focused: Bool = false

    private var isFocused: Bool { envFocused || focused }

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

/// Apple Music 风格媒体控制按钮：聚焦时白色高亮 + 黑色图标，无圆圈描边
private struct TVMediaButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var envFocused
    var focused: Bool = false
    var primary = false
    var active = false

    private var isFocused: Bool { envFocused || focused }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, primary ? 28 : 20)
            .padding(.vertical, primary ? 14 : 12)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(isFocused ? Color.white
                          : (active ? Theme.accent.opacity(0.20) : Color.white.opacity(0.08)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isFocused ? Color.white : (active ? Theme.accent.opacity(0.45) : Color.clear),
                            lineWidth: isFocused ? 2 : 1)
            )
            .scaleEffect(isFocused ? 1.12 : 1.0)
            .shadow(color: isFocused ? Color.black.opacity(0.4) : .clear, radius: 12)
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
