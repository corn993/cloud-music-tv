import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var audio: AudioEngine
    @Environment(\.dismiss) var dismiss

    private var track: Track? { audio.current }

    var body: some View {
        ZStack {
            // 氛围背景：深色渐变 + 模糊专辑图
            LinearGradient(
                colors: [Color(white: 0.06), Color(white: 0.12), Color(white: 0.04)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            if let s = track?.artworkURL, let url = URL(string: s) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                            .ignoresSafeArea()
                            .blur(radius: 48)
                            .opacity(0.28)
                    }
                }
            }
            Color.black.opacity(0.28).ignoresSafeArea()

            VStack(spacing: 28) {
                // 顶部栏
                HStack {
                    Button { dismiss() } label: {
                        Label("返回", systemImage: "chevron.left")
                            .font(.headline)
                    }
                    .buttonStyle(TVPillButtonStyle())
                    Spacer()
                    Text("正在播放 · \(track?.provider.title ?? "")")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }

                // 主体：左专辑图 + 右滚动歌词
                HStack(alignment: .top, spacing: 56) {
                    VStack(alignment: .leading, spacing: 24) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 28)
                                .fill(Color.white.opacity(0.08))
                                .shadow(color: .black.opacity(0.45), radius: 30, y: 18)
                            if let s = track?.artworkURL, let url = URL(string: s) {
                                AsyncImage(url: url) { phase in
                                    if case .success(let image) = phase {
                                        image.resizable().scaledToFill()
                                            .frame(width: 400, height: 400)
                                            .clipShape(RoundedRectangle(cornerRadius: 28))
                                    } else {
                                        placeholderArt
                                    }
                                }
                            } else {
                                placeholderArt
                            }
                        }
                        .frame(width: 400, height: 400)
                        .overlay(
                            RoundedRectangle(cornerRadius: 28)
                                .stroke(Color.white.opacity(0.16), lineWidth: 1)
                        )

                        VStack(alignment: .leading, spacing: 8) {
                            Text(track?.title ?? "未播放")
                                .font(.system(size: 38, weight: .bold))
                                .lineLimit(1)
                            Text(track?.artist.isEmpty == false ? (track?.artist ?? "") : "未知歌手")
                                .font(.title3)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            Text(track?.album ?? "")
                                .font(.subheadline)
                                .foregroundColor(.secondary.opacity(0.8))
                                .lineLimit(1)
                        }
                        .frame(width: 400, alignment: .leading)

                        if audio.isLoading {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("正在获取播放直链…").font(.caption).foregroundColor(.secondary)
                            }
                        }
                        if let err = audio.errorMessage {
                            Text("播放失败：\(err)")
                                .font(.caption)
                                .foregroundColor(.red)
                                .frame(width: 400, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    // 歌词面板
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("歌词", systemImage: "quote.bubble")
                                .font(.headline)
                                .foregroundColor(.secondary)
                            Spacer()
                            if !audio.lyrics.isEmpty {
                                Text("点按歌词可跳转")
                                    .font(.caption)
                                    .foregroundColor(.secondary.opacity(0.7))
                            }
                        }
                        .padding(.horizontal, 28)

                        ZStack {
                            RoundedRectangle(cornerRadius: 24)
                                .fill(Color.white.opacity(0.06))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 24)
                                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                                )

                            if audio.lyrics.isEmpty {
                                VStack(spacing: 14) {
                                    Image(systemName: "music.quarternote.3")
                                        .font(.system(size: 54))
                                        .foregroundColor(.secondary.opacity(0.5))
                                    Text("暂无同步歌词")
                                        .font(.title3)
                                        .foregroundColor(.secondary)
                                    Text("在网盘歌曲同目录放同名 .lrc 文件，重新扫描后即自动显示并滚动")
                                        .font(.caption)
                                        .foregroundColor(.secondary.opacity(0.8))
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 40)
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
                                        .padding(.vertical, 180)
                                    }
                                    .mask(
                                        LinearGradient(
                                            colors: [.clear, .white.opacity(0.25), .white, .white, .white.opacity(0.25), .clear],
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
                        .frame(height: 460)
                    }
                    .frame(maxWidth: .infinity)
                }

                // 底部进度 + 控制栏
                VStack(spacing: 18) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.18)).frame(height: 8)
                            Capsule()
                                .fill(LinearGradient(colors: [.accentColor, .white.opacity(0.9)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, geo.size.width * progress), height: 8)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 18, height: 18)
                                .offset(x: max(0, geo.size.width * progress - 9))
                                .shadow(radius: 4)
                        }
                    }
                    .frame(height: 18)

                    HStack {
                        Text(format(audio.currentTime))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(format(audio.duration))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                    }

                    HStack(spacing: 36) {
                        Button { audio.shuffle.toggle() } label: {
                            Image(systemName: "shuffle")
                                .font(.title2)
                                .foregroundColor(audio.shuffle ? .accentColor : .secondary)
                        }
                        .buttonStyle(TVCircleButtonStyle())

                        Button { audio.previous() } label: {
                            Image(systemName: "backward.fill").font(.title)
                        }
                        .buttonStyle(TVCircleButtonStyle())

                        Button { audio.seek(to: audio.currentTime - 15) } label: {
                            Image(systemName: "gobackward.15").font(.title2)
                        }
                        .buttonStyle(TVCircleButtonStyle())

                        Button { audio.toggle() } label: {
                            Image(systemName: audio.isLoading ? "ellipsis.circle.fill" : (audio.isPlaying ? "pause.circle.fill" : "play.circle.fill"))
                                .font(.system(size: 68))
                        }
                        .buttonStyle(TVCircleButtonStyle(primary: true))

                        Button { audio.seek(to: audio.currentTime + 15) } label: {
                            Image(systemName: "goforward.15").font(.title2)
                        }
                        .buttonStyle(TVCircleButtonStyle())

                        Button { audio.next() } label: {
                            Image(systemName: "forward.fill").font(.title)
                        }
                        .buttonStyle(TVCircleButtonStyle())

                        Button {
                            let all = RepeatMode.allCases
                            if let idx = all.firstIndex(of: audio.repeatMode) {
                                audio.repeatMode = all[(idx + 1) % all.count]
                            }
                        } label: {
                            Image(systemName: audio.repeatMode == .one ? "repeat.1" : "repeat")
                                .font(.title2)
                                .foregroundColor(audio.repeatMode == .off ? .secondary : .accentColor)
                        }
                        .buttonStyle(TVCircleButtonStyle())
                    }
                }
                .padding(.horizontal, 40)
            }
            .padding(.horizontal, 70)
            .padding(.vertical, 40)
        }
    }

    private var placeholderArt: some View {
        ZStack {
            LinearGradient(colors: [Color.accentColor.opacity(0.35), Color.white.opacity(0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.quarternote.3")
                .font(.system(size: 96))
                .foregroundColor(.white.opacity(0.55))
        }
        .frame(width: 400, height: 400)
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }

    private func lyricColor(_ index: Int) -> Color {
        if index == audio.currentLyricIndex { return .white }
        if index < audio.currentLyricIndex { return .white.opacity(0.35) }
        return .white.opacity(0.6)
    }

    private var progress: Double {
        guard audio.duration.isFinite && audio.duration > 0 else { return 0 }
        return min(1, max(0, audio.currentTime / audio.duration))
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 圆形媒体控制按钮：聚焦时发光放大
struct TVCircleButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: primary ? 96 : 60, height: primary ? 96 : 60)
            .background(
                (primary ? Color.accentColor.opacity(isFocused ? 0.8 : 0.45) : Color.white.opacity(isFocused ? 0.28 : 0.08)),
                in: Circle()
            )
            .overlay(
                Circle().stroke(isFocused ? Color.white : Color.white.opacity(0.12), lineWidth: isFocused ? 2.5 : 1)
            )
            .scaleEffect(isFocused ? 1.08 : 1.0)
            .shadow(color: isFocused ? Color.accentColor.opacity(0.5) : .clear, radius: 12)
    }
}
