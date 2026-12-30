import SwiftUI

private enum MoreMenuFocus: Hashable {
    case close, favorite, library
}

/// 正在播放页（参考极简左右分栏样式）：
/// - 左栏：方形专辑图 → 歌名/歌手与星标/更多 → 细进度条与时间/音质 → 一行常驻控制按钮
/// - 右栏：竖排大歌词，当前句清晰、上下句模糊淡化
/// - 控制区是页面主体的一部分，不贴屏幕底边、不使用系统材质，避免 tvOS 焦点丢失或控制 UI 消失
struct NowPlayingView: View {
    @EnvironmentObject var audio: AudioEngine
    @EnvironmentObject var router: NavRouter
    @FocusState private var menuFocus: MoreMenuFocus?
    @State private var isFavorite = false
    @State private var showMore = false
    @State private var showQueue = false
    @State private var showMetadata = false

    private var track: Track? { audio.current }
    private var palette: ArtworkColors {
        if let image = audio.artworkImage {
            return ArtworkPalette.extract(from: image, cacheKey: track?.id ?? "current")
        }
        return .fallback
    }

    var body: some View {
        ZStack {
            darkBackdrop

            HStack(alignment: .center, spacing: 140) {
                leftColumn
                    .frame(width: 630, alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .center)

                LyricsStage()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .disabled(showMore || showQueue || showMetadata)
            .padding(.horizontal, 80)
            // 顶部为导航栏留位，底部对称留白，整体垂直居中
            .padding(.top, 100)
            .padding(.bottom, 100)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showMore {
                moreMenu
            }
            if showQueue {
                queueMenu
            }
            if showMetadata {
                MetadataSettingsView { showMetadata = false }
            }
        }
        .onAppear { syncFavorite() }
        .onChange(of: audio.current?.id) { _, _ in syncFavorite() }
        .onChange(of: showMore) { _, showing in
            if showing { menuFocus = .close }
        }
        .onChange(of: showQueue) { _, showing in
            if showing { menuFocus = .close }
        }
        .onChange(of: showMetadata) { _, showing in
            if showing { menuFocus = .close }
        }
    }

    /// 深色氛围背景：取封面主色轻微晕染，整体保持深灰近黑，不喧宾夺主
    private var darkBackdrop: some View {
        ZStack {
            Color(red: 0.055, green: 0.060, blue: 0.072)
            if let image = audio.artworkImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 110)
                    .scaleEffect(1.15)
                    .opacity(0.28)
            }
            LinearGradient(
                colors: [palette.primary.opacity(0.14), Color.black.opacity(0.35)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
        .ignoresSafeArea()
    }

    private func syncFavorite() {
        isFavorite = track.map { TokenStore.shared.isFavorite($0.id) } ?? false
    }

    // MARK: - 左栏：封面 + 信息 + 进度 + 控制

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 28) {
            bigArtwork

            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(track?.title ?? "未播放")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(track?.artist.isEmpty == false ? (track?.artist ?? "") : "未知歌手")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundColor(.white.opacity(0.62))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)

                Button {
                    if let current = track {
                        isFavorite = TokenStore.shared.toggleFavorite(current)
                    }
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .font(.system(size: 18, weight: .semibold))
                }
                .buttonStyle(SmallCircleButtonStyle())

                Button { showQueue = true } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 18, weight: .semibold))
                }
                .buttonStyle(SmallCircleButtonStyle())

                Button { showMore = true } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 19, weight: .bold))
                }
                .buttonStyle(SmallCircleButtonStyle())
            }

            TimelineBar()

            ControlRow()
        }
    }

    private var bigArtwork: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.18), Color(white: 0.07)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .clipShape(RoundedRectangle(cornerRadius: 18))

            if let image = audio.artworkImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            } else if let urlString = track?.artworkURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                    } else {
                        artPlaceholder
                    }
                }
            } else {
                artPlaceholder
            }
        }
        .frame(width: 560, height: 560)
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 26, y: 14)
    }

    private var artPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.accent.opacity(0.35), Color(white: 0.10)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
                .font(.system(size: 104, weight: .light))
                .foregroundColor(.white.opacity(0.55))
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - 更多操作面板

    private var moreMenu: some View {
        ZStack {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture { showMore = false }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(track?.title ?? "未播放")
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                    Button { showMore = false } label: {
                        Label("返回", systemImage: "chevron.left")
                            .foregroundColor(.white)
                    }
                    .buttonStyle(TVPillButtonStyle(compact: true))
                    .focused($menuFocus, equals: .close)
                    .onAppear { menuFocus = .close }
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
                    showQueue = true
                } label: {
                    Label("查看播放列表", systemImage: "list.bullet")
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(TVPillButtonStyle())
                .focused($menuFocus, equals: .library)

                Button {
                    showMore = false
                    showMetadata = true
                } label: {
                    Label("封面与歌词 API", systemImage: "music.mic")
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
                        .foregroundColor(.white.opacity(0.70))
                        .padding(.top, 6)
                }
            }
            .padding(28)
            .frame(width: 520)
            .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.16), lineWidth: 1))
            .onAppear { menuFocus = .close }
        }
    }

    /// 播放列表面板：显示当前队列，点选任一曲目立即播放
    private var queueMenu: some View {
        ZStack {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture { showQueue = false }

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("播放列表（\(audio.queue.count) 首）")
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white)
                    Spacer()
                    Button { showQueue = false } label: {
                        Label("返回", systemImage: "chevron.left")
                            .foregroundColor(.white)
                    }
                    .buttonStyle(TVPillButtonStyle(compact: true))
                    .focused($menuFocus, equals: .close)
                    .onAppear { menuFocus = .close }
                }
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(audio.queue) { item in
                            Button {
                                audio.play(item, queue: audio.queue)
                                showQueue = false
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: item.id == track?.id ? "waveform" : "music.note")
                                        .foregroundColor(item.id == track?.id ? Theme.accent : .white.opacity(0.6))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.body.weight(item.id == track?.id ? .bold : .regular))
                                            .foregroundColor(item.id == track?.id ? Theme.accent : .white)
                                            .lineLimit(1)
                                        Text(item.artist.isEmpty ? item.album : item.artist)
                                            .font(.caption)
                                            .foregroundColor(.white.opacity(0.55))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 620)
            }
            .padding(28)
            .frame(width: 640)
            .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.16), lineWidth: 1))
            .onAppear { menuFocus = .close }
        }
    }
}

// MARK: - 细进度条 + 时间 + 音质

/// 独立订阅 10Hz 时钟；可聚焦并用遥控器左右键拖动进度，聚焦时高亮
private struct TimelineBar: View {
    @EnvironmentObject var audio: AudioEngine
    @ObservedObject private var clock = PlaybackClock.shared
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                let ratio = audio.duration > 0
                    ? min(1, max(0, clock.currentTime / audio.duration)) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(isFocused ? 0.32 : 0.18))
                        .frame(height: isFocused ? 10 : 6)
                    Capsule().fill(isFocused ? Color.white : Theme.accent)
                        .frame(width: max(6, geo.size.width * ratio), height: isFocused ? 10 : 6)
                    if isFocused {
                        Circle().fill(Color.white)
                            .frame(width: 22, height: 22)
                            .offset(x: max(0, geo.size.width * ratio - 11))
                            .shadow(color: .black.opacity(0.35), radius: 4)
                    }
                }
                .frame(height: 24, alignment: .center)
                .padding(.horizontal, isFocused ? 11 : 0)
                .overlay(
                    Capsule().stroke(Color.white.opacity(isFocused ? 0.75 : 0),
                                     lineWidth: isFocused ? 1.5 : 0)
                )
                .contentShape(Rectangle())
            }
            .frame(height: 24)
            .focusable()
            .onMoveCommand { dir in
                switch dir {
                case .left: audio.seek(to: audio.currentTime - 5)
                case .right: audio.seek(to: audio.currentTime + 5)
                default: break
                }
            }

            HStack(spacing: 8) {
                Text(format(clock.currentTime))
                    .font(.system(size: 16, weight: .medium).monospacedDigit())
                    .foregroundColor(isFocused ? .white : .white.opacity(0.58))
                Spacer(minLength: 0)
                Text(audio.qualityBadge)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.45))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text("-" + format(max(0, audio.duration - clock.currentTime)))
                    .font(.system(size: 16, weight: .medium).monospacedDigit())
                    .foregroundColor(isFocused ? .white : .white.opacity(0.58))
            }
        }
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - 一行常驻控制按钮

/// 容器不订阅 10Hz 时钟，按钮树在播放期间保持稳定，tvOS 焦点不会丢失
private struct ControlRow: View {
    @EnvironmentObject var audio: AudioEngine

    var body: some View {
        HStack(spacing: 44) {
            ControlButton(icon: "shuffle", size: 26, active: audio.shuffle) {
                audio.setShuffle(!audio.shuffle)
            }
            ControlButton(icon: "backward.fill", size: 33) { audio.previous() }
            ControlButton(icon: audio.isLoading ? "ellipsis"
                          : (audio.isPlaying ? "pause.fill" : "play.fill"),
                          size: 42, primary: true) { audio.toggle() }
            ControlButton(icon: "forward.fill", size: 33) { audio.next() }
            ControlButton(icon: audio.repeatMode == .one ? "repeat.1" : "repeat",
                          size: 26, active: audio.repeatMode != .off) {
                audio.cycleRepeatMode()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}

private struct ControlButton: View {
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
        .buttonStyle(ControlButtonStyle(primary: primary, active: active))
    }
}

private struct ControlButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(isFocused ? Color.black
                             : (active ? Theme.accent : Color.white))
            .frame(width: primary ? 104 : 88, height: primary ? 92 : 78)
            .background(
                isFocused ? Color.white
                    : (primary ? Color.white.opacity(0.14) : Color.clear),
                in: RoundedRectangle(cornerRadius: 20)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(isFocused ? Color.white : Color.clear, lineWidth: 1)
            )
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

private struct SmallCircleButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(isFocused ? Color.black : Color.white.opacity(0.85))
            .frame(width: 42, height: 42)
            .background(
                isFocused ? Color.white : Color.white.opacity(0.12),
                in: Circle()
            )
    }
}

// MARK: - 右栏：竖排大歌词（当前行清晰，上下模糊）

private struct LyricsStage: View {
    @EnvironmentObject var audio: AudioEngine
    @ObservedObject private var clock = PlaybackClock.shared

    private var idx: Int { clock.lyricIndex }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer(minLength: 0)
            if audio.lyrics.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text(audio.current?.title ?? "准备播放")
                        .font(.system(size: 52, weight: .bold))
                        .foregroundColor(.white.opacity(0.92))
                        .lineLimit(2)
                    Text(audio.current?.artist ?? "")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundColor(.white.opacity(0.45))
                }
            } else {
                lyricRow(-2)
                lyricRow(-1)
                CurrentLyricLine(index: idx)
                lyricRow(1)
                lyricRow(2)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.25), value: idx)
    }

    @ViewBuilder
    private func lyricRow(_ offset: Int) -> some View {
        let i = idx + offset
        let near = abs(offset) == 1
        if audio.lyrics.indices.contains(i) {
            let content = audio.lyrics[i].text.isEmpty ? "♪" : audio.lyrics[i].text
            Text(content)
                .font(.system(size: near ? 56 : 48, weight: near ? .semibold : .regular))
                .foregroundColor(.white.opacity(near ? 0.42 : 0.20))
                .blur(radius: near ? 2.5 : 4)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id("row-\(offset)")
        } else {
            Text(" ")
                .font(.system(size: near ? 56 : 48))
                .frame(maxWidth: .infinity, alignment: .leading)
                .id("empty-\(offset)")
        }
    }
}

/// 当前歌词行：从左向右逐字渐亮，独立订阅 10Hz 时钟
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
                    .font(.system(size: 68, weight: .bold))
                    .foregroundColor(.white.opacity(0.55))
                    .frame(width: geo.size.width, alignment: .leading)
                Text(content)
                    .font(.system(size: 68, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: geo.size.width, alignment: .leading)
                    .mask(alignment: .leading) {
                        Rectangle()
                            .frame(width: geo.size.width * progress)
                    }
            }
            .lineLimit(2)
            .frame(width: geo.size.width, alignment: .leading)
            .animation(.linear(duration: 0.1), value: progress)
        }
        .frame(height: 94)
        .id("current")
    }
}

/// 进度条可聚焦支持遥控器左右键拖动（Slider 在 tvOS 不可用）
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
            }
            .frame(height: 48, alignment: .center)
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

// MARK: - 供其他视图复用的按钮样式

struct TVGlassButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(isFocused ? .black : .white)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(isFocused ? Color.white : Color.white.opacity(0.10), in: Capsule())
            .scaleEffect(isFocused ? 1.05 : 1.0)
    }
}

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
                    : (primary ? Theme.accent : Color.white.opacity(0.10)),
                in: Circle()
            )
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}
