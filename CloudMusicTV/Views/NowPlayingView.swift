import SwiftUI

private enum MoreMenuFocus: Hashable {
    case close, favorite, library
}

/// tvOS 27 液态玻璃风格沉浸播放页：
/// - 高通透液态玻璃控制坞常驻显示（无自动隐藏代码）
/// - 歌词纯文字悬浮在专辑流光背景上，无黑色遮罩/光晕；当前行独立渲染保证流畅
/// - 封面歌名下方按码率显示歌曲音质
struct NowPlayingView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var router: NavRouter
    @FocusState private var menuFocus: MoreMenuFocus?
    @State private var isFavorite = false
    @State private var showMore = false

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
            GlassDock(palette: palette)
            if showMore {
                moreMenu
            }
        }
        .onAppear { syncFavorite() }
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
            .padding(.top, 90)
            .padding(.bottom, 245)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var trackColumn: some View {
        VStack(alignment: .leading, spacing: 20) {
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

            // 按歌曲码率显示音质
            QualityBadge()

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

                Button { showMore.toggle() } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 24, weight: .bold))
                }
                .buttonStyle(TVGlassIconButtonStyle(tint: palette.primary))
            }
            .padding(.top, 2)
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
        .frame(width: 440, height: 440)
        .overlay(
            RoundedRectangle(cornerRadius: 26)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.50), Color.white.opacity(0.06), Color.white.opacity(0.24)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )
        )
        .shadow(color: .black.opacity(0.22), radius: 24, y: 12)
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

    // MARK: - 更多操作面板

    private var moreMenu: some View {
        ZStack {
            Color.black.opacity(0.22)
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

/// 歌曲音质徽标：由文件大小 / 时长估算码率，按编码与码率分级显示
private struct QualityBadge: View {
    @EnvironmentObject var audio: AudioEngine

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 15, weight: .semibold))
            Text(audio.qualityBadge)
                .font(.system(size: 18, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundColor(.white.opacity(0.92))
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .tvGlass(cornerRadius: 999, tint: Theme.accent)
    }
}

/// 常驻液态玻璃控制坞：容器本身不订阅 AudioEngine，10Hz 时间刷新只影响 DockTimeline，
/// 绝不重建玻璃背景与 5 个控制按钮，避免 tvOS 上控制坞闪烁/消失与焦点丢失。
private struct GlassDock: View {
    let palette: ArtworkColors

    var body: some View {
        VStack(spacing: 14) {
            DockControls()
            DockTimeline()
        }
        .padding(.horizontal, 44)
        .padding(.vertical, 20)
        .frame(maxWidth: 1420)
        .tvGlass(cornerRadius: 36, tint: palette.primary, strong: true)
        .padding(.horizontal, 80)
        .padding(.bottom, 48)
    }
}

private struct DockControls: View {
    @EnvironmentObject var audio: AudioEngine

    var body: some View {
        HStack(spacing: 44) {
            DockButton(icon: "shuffle", size: 24, active: audio.shuffle) { audio.setShuffle(!audio.shuffle) }
            DockButton(icon: "backward.fill", size: 30) { audio.previous() }
            DockButton(icon: audio.isLoading ? "ellipsis"
                       : (audio.isPlaying ? "pause.fill" : "play.fill"),
                       size: 40, primary: true) { audio.toggle() }
            DockButton(icon: "forward.fill", size: 30) { audio.next() }
            DockButton(icon: audio.repeatMode == .one ? "repeat.1" : "repeat",
                       size: 24, active: audio.repeatMode != .off) { audio.cycleRepeatMode() }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct DockTimeline: View {
    @EnvironmentObject var audio: AudioEngine
    @ObservedObject private var clock = PlaybackClock.shared

    var body: some View {
        HStack(spacing: 18) {
            Text(format(clock.currentTime))
                .font(.system(size: 20, weight: .medium).monospacedDigit())
                .foregroundColor(.white.opacity(0.94))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 84, alignment: .trailing)

            TVSeekBar(step: 5)
                .frame(maxWidth: 1180)

            Text(format(audio.duration))
                .font(.system(size: 20, weight: .medium).monospacedDigit())
                .foregroundColor(.white.opacity(0.76))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 84, alignment: .leading)
        }
        .padding(.horizontal, 10)
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct DockButton: View {
    let icon: String
    let size: CGFloat
    var primary = false
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
        }
        .buttonStyle(DockButtonStyle(primary: primary, active: active))
    }
}

/// 控制坞按钮样式：焦点状态由 ButtonStyle 自身读取，避免父容器因焦点变化重建导致按钮选不中
private struct DockButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(isFocused ? Color.black
                             : (active ? Theme.accent : (primary ? Color.white : Color.white)))
            .frame(width: primary ? 92 : 74, height: primary ? 68 : 60)
            .tvGlass(cornerRadius: 22, tint: primary ? Theme.accent : .white,
                     focused: isFocused, strong: primary)
            .scaleEffect(isFocused ? 1.08 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// 右侧大歌词：纯文字悬浮在专辑流光背景上；当前句独立子视图，逐字渐亮不卡顿
private struct LyricsStage: View {
    @EnvironmentObject var audio: AudioEngine
    @ObservedObject private var clock = PlaybackClock.shared

    private var idx: Int { clock.lyricIndex }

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
                    lyricSlot(-1)
                    CurrentLyricLine(index: idx)
                    lyricSlot(1)
                    lyricSlot(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(.easeInOut(duration: 0.25), value: idx)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func lyricSlot(_ offset: Int) -> some View {
        let i = idx + offset
        if audio.lyrics.indices.contains(i) {
            let content = audio.lyrics[i].text.isEmpty ? "♪" : audio.lyrics[i].text
            if offset == 1 {
                Text(content)
                    .font(.system(size: 62, weight: .semibold))
                    .foregroundColor(.white.opacity(0.76))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id("next")
            } else {
                Text(content)
                    .font(.system(size: 40, weight: .regular))
                    .foregroundColor(.white.opacity(0.30))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id("far-\(offset)")
            }
        } else {
            Text(" ")
                .font(.system(size: offset == 1 ? 62 : 40))
                .frame(maxWidth: .infinity, alignment: .leading)
                .id("empty-\(offset)")
        }
    }
}

/// 当前歌词行：唯一订阅 currentTime 的歌词子视图，只重绘这一行
private struct CurrentLyricLine: View {
    @EnvironmentObject var audio: AudioEngine
    @ObservedObject private var clock = PlaybackClock.shared
    let index: Int

    private var content: String {
        guard audio.lyrics.indices.contains(index) else { return " " }
        let text = audio.lyrics[index].text
        return text.isEmpty ? "♪" : text
    }

    private var progress: CGFloat {
        guard audio.lyrics.indices.contains(index) else { return 1 }
        let start = audio.lyrics[index].time
        let end = index + 1 < audio.lyrics.count ? audio.lyrics[index + 1].time : start + 4
        let span = max(0.6, min(end - start, 8))
        return CGFloat(min(1, max(0, (clock.currentTime - start) / span)))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Text(content)
                    .font(.system(size: 88, weight: .bold))
                    .foregroundColor(.white.opacity(0.48))
                    .frame(width: geo.size.width, alignment: .leading)
                Text(content)
                    .font(.system(size: 88, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: geo.size.width, alignment: .leading)
                    // mask 默认居中对齐，会表现为从中间向两边展开；
                    // 显式指定 alignment: .leading，才是从左到右逐字渐亮
                    .mask(alignment: .leading) {
                        Rectangle()
                            .frame(width: geo.size.width * progress)
                    }
            }
            .lineLimit(2)
            .frame(width: geo.size.width, alignment: .leading)
            .animation(.linear(duration: 0.1), value: progress)
        }
        .frame(height: 108)
        .id("current")
    }
}

/// tvOS 可聚焦进度条：Slider 在 tvOS 不受支持，使用 focusable + onMoveCommand
struct TVSeekBar: View {
    @EnvironmentObject var audio: AudioEngine
    @ObservedObject private var clock = PlaybackClock.shared
    @Environment(\.isFocused) private var isFocused
    var step: Double = 5

    private var progress: Double {
        guard audio.duration.isFinite && audio.duration > 0 else { return 0 }
        return min(1, max(0, clock.currentTime / audio.duration))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.30))
                    .frame(height: isFocused ? 10 : 7)
                Capsule().fill(Theme.accent)
                    .frame(width: max(7, geo.size.width * progress), height: isFocused ? 12 : 7)
                Circle().fill(Color.white)
                    .frame(width: isFocused ? 26 : 12, height: isFocused ? 26 : 12)
                    .offset(x: max(0, geo.size.width * progress - (isFocused ? 13 : 6)))
                    .shadow(color: .black.opacity(0.20), radius: 4)
            }
            .frame(height: 48, alignment: .center)
            .padding(.horizontal, isFocused ? 10 : 0)
            .overlay(
                Capsule().stroke(Color.white.opacity(isFocused ? 0.85 : 0),
                                 lineWidth: isFocused ? 2 : 0)
            )
            .contentShape(Rectangle())
        }
        .frame(height: 48)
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

/// 封面下方星标 / 更多小按钮：高通透液态玻璃圆片，聚焦白底黑图标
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
