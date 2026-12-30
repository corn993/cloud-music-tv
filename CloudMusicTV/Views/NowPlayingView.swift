import SwiftUI

/// tvOS 27 液态玻璃风格沉浸播放页：
/// - 专辑图模糊 + 封面取色流光背景，无黑色压暗层
/// - 右侧歌词纯文字悬浮，去掉黑色遮罩与黑色光晕
/// - 底部「液态玻璃」控制坞常驻可见：进度条 + 时间 + 随机/上下曲/播放暂停/循环
struct NowPlayingView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var router: NavRouter
    @FocusState private var focus: FocusArea?
    @FocusState private var menuFocus: MenuFocus?
    @State private var isFavorite = false
    @State private var showMore = false

    enum FocusArea: Hashable {
        case favorite, more, shuffle, previous, playPause, next, repeatMode, seek
    }

    enum MenuFocus: Hashable {
        case close, favorite, library
    }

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
            mainStage
            glassDock
            if showMore {
                moreMenu
            }
        }
        .onAppear {
            syncFavorite()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                if self.focus == nil { self.focus = .playPause }
            }
        }
        .onDisappear {
            audio.onRemoteInteraction = nil
        }
        .onChange(of: audio.current?.id) { _, _ in syncFavorite() }
        .onChange(of: showMore) { _, showing in
            if showing {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    self.menuFocus = .close
                }
            }
        }
    }

    private var backdrop: some View {
        FluidArtworkBackground(
            artwork: audio.artworkImage,
            artworkURL: track?.artworkURL,
            colors: palette,
            playing: audio.isPlaying
        )
        .ignoresSafeArea()
    }

    private func syncFavorite() {
        isFavorite = track.map { TokenStore.shared.isFavorite($0.id) } ?? false
    }

    // MARK: - 主舞台：左封面 / 右歌词

    private var mainStage: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            HStack(alignment: .center, spacing: 44) {
                trackColumn
                    .frame(width: 480, alignment: .leading)

                LyricsStage()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.leading, 36)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 80)
            // 给底部玻璃控制坞留出空间，互不遮挡
            .padding(.top, 90)
            .padding(.bottom, 245)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var trackColumn: some View {
        VStack(alignment: .leading, spacing: 22) {
            bigArtwork

            VStack(alignment: .leading, spacing: 6) {
                Text(track?.title ?? "未播放")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text(track?.artist.isEmpty == false ? (track?.artist ?? "") : "未知歌手")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundColor(.white.opacity(0.80))
                    .lineLimit(1)
            }

            HStack(spacing: 18) {
                Button {
                    if let current = track {
                        isFavorite = TokenStore.shared.toggleFavorite(current)
                    }
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .font(.system(size: 24, weight: .semibold))
                }
                .buttonStyle(TVGlassIconButtonStyle(tint: palette.primary))
                .focused($focus, equals: .favorite)

                Button { showMore.toggle() } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 24, weight: .bold))
                }
                .buttonStyle(TVGlassIconButtonStyle(tint: palette.primary))
                .focused($focus, equals: .more)
            }
        }
    }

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
        .frame(width: 460, height: 460)
        .overlay(
            RoundedRectangle(cornerRadius: 26)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.62), Color.white.opacity(0.08), Color.white.opacity(0.30)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )
        )
        .shadow(color: .black.opacity(0.28), radius: 28, y: 14)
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

    // MARK: - 常驻液态玻璃控制坞

    private var glassDock: some View {
        VStack(spacing: 14) {
            HStack(spacing: 44) {
                dockButton("shuffle", size: 24, active: audio.shuffle,
                           focused: focus == .shuffle) { audio.setShuffle(!audio.shuffle) }
                    .focused($focus, equals: .shuffle)

                dockButton("backward.fill", size: 30, focused: focus == .previous) {
                    audio.previous()
                }
                .focused($focus, equals: .previous)

                dockButton(audio.isLoading ? "ellipsis"
                           : (audio.isPlaying ? "pause.fill" : "play.fill"),
                           size: 40, primary: true, focused: focus == .playPause) {
                    audio.toggle()
                }
                .focused($focus, equals: .playPause)

                dockButton("forward.fill", size: 30, focused: focus == .next) {
                    audio.next()
                }
                .focused($focus, equals: .next)

                dockButton(audio.repeatMode == .one ? "repeat.1" : "repeat",
                           size: 24, active: audio.repeatMode != .off,
                           focused: focus == .repeatMode) {
                    audio.cycleRepeatMode()
                }
                .focused($focus, equals: .repeatMode)
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 18) {
                Text(format(audio.currentTime))
                    .font(.system(size: 20, weight: .medium).monospacedDigit())
                    .foregroundColor(.white.opacity(0.94))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 84, alignment: .trailing)

                TVSeekBar(step: 5)
                    .frame(maxWidth: 1180)
                    .focused($focus, equals: .seek)

                Text(format(audio.duration))
                    .font(.system(size: 20, weight: .medium).monospacedDigit())
                    .foregroundColor(.white.opacity(0.76))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 84, alignment: .leading)
            }
            .padding(.horizontal, 10)
        }
        .padding(.horizontal, 44)
        .padding(.vertical, 20)
        .frame(maxWidth: 1420)
        .tvGlass(cornerRadius: 36, tint: palette.primary, focused: focus != nil, strong: true)
        .padding(.horizontal, 80)
        .padding(.bottom, 48)
    }

    private func dockButton(_ icon: String, size: CGFloat,
                            primary: Bool = false, active: Bool = false,
                            focused: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundColor(focused ? .black
                                 : (active ? Theme.accent : .white))
                .frame(width: primary ? 86 : 68, height: primary ? 62 : 54)
                .tvGlass(cornerRadius: 20, tint: primary ? Theme.accent : .white,
                         focused: focused, strong: primary)
        }
        .buttonStyle(.plain)
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - 更多操作面板

    private var moreMenu: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture { showMore = false }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(track?.title ?? "未播放")
                        .font(.headline)
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                    Button { showMore = false } label: {
                        Label("返回", systemImage: "chevron.left")
                            .foregroundColor(.white)
                    }
                    .buttonStyle(TVPillButtonStyle(compact: true))
                    .focused($menuFocus, equals: .close)
                }
                .padding(.bottom, 10)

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
                        .foregroundColor(.white.opacity(0.72))
                        .padding(.top, 8)
                }
            }
            .padding(28)
            .frame(width: 480)
            .tvGlass(cornerRadius: 28, tint: palette.primary, strong: true)
        }
    }
}

/// 右侧大歌词：纯文字悬浮在专辑流光背景上，不使用黑色遮罩或黑色光晕
private struct LyricsStage: View {
    @EnvironmentObject var audio: AudioEngine

    private var idx: Int { audio.currentLyricIndex }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if audio.lyrics.isEmpty {
                VStack(spacing: 18) {
                    Image(systemName: "music.quarternote.3")
                        .font(.system(size: 64))
                        .foregroundColor(.white.opacity(0.36))
                    Text(audio.current?.title ?? "准备播放")
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundColor(.white.opacity(0.82))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    slot(-1)
                    slot(0)
                    slot(1)
                    slot(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(.easeInOut(duration: 0.3), value: audio.currentLyricIndex)
            }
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
                ZStack(alignment: .leading) {
                    Text(content)
                        .font(.system(size: 88, weight: .bold))
                        .foregroundColor(.white.opacity(0.48))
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
                .frame(maxWidth: .infinity, alignment: .leading)
                .id("current")
            case 1:
                Text(content)
                    .font(.system(size: 62, weight: .semibold))
                    .foregroundColor(.white.opacity(0.76))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id("next")
            default:
                Text(content)
                    .font(.system(size: 40, weight: .regular))
                    .foregroundColor(.white.opacity(0.30))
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

    private var progress: Double {
        guard audio.duration.isFinite && audio.duration > 0 else { return 0 }
        return min(1, max(0, audio.currentTime / audio.duration))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.32))
                    .frame(height: isFocused ? 10 : 7)
                Capsule().fill(Theme.accent)
                    .frame(width: max(7, geo.size.width * progress), height: isFocused ? 10 : 7)
                Circle().fill(Color.white)
                    .frame(width: isFocused ? 22 : 12, height: isFocused ? 22 : 12)
                    .offset(x: max(0, geo.size.width * progress - (isFocused ? 11 : 6)))
                    .shadow(color: .black.opacity(0.25), radius: 4)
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
        }
    }
}

/// 封面下方星标 / 更多小按钮：液态玻璃圆片，聚焦白底黑图标
private struct TVGlassIconButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var envFocused
    var tint: Color = .white
    private var isFocused: Bool { envFocused }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 56, height: 56)
            .tvGlass(cornerRadius: 28, tint: tint, focused: isFocused)
            .foregroundColor(isFocused ? Color.black : Color.white)
            .scaleEffect(isFocused ? 1.08 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// 半透明玻璃小按钮（顶部「曲库」入口，供其他视图复用）
struct TVGlassButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(isFocused ? .black : .white)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .tvGlass(cornerRadius: 22, focused: isFocused)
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
            .tvGlass(cornerRadius: size / 2, tint: primary ? Theme.accent : .white,
                     focused: isFocused, strong: primary)
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}
