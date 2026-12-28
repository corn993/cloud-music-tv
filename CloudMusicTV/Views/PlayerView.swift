import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var audio: AudioEngine
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(spacing: 32) {
            HStack {
                Button("返回") { dismiss() }
                Spacer()
                Text(audio.current?.provider.title ?? "").foregroundColor(.secondary)
            }

            Spacer(minLength: 10)

            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 360, height: 360)
                if let s = audio.current?.artworkURL, let url = URL(string: s) {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill().frame(width: 360, height: 360).clipShape(RoundedRectangle(cornerRadius: 24))
                        } else {
                            Image(systemName: "music.quarternote.3").font(.system(size: 96)).foregroundColor(.secondary)
                        }
                    }
                } else {
                    Image(systemName: "music.quarternote.3")
                        .font(.system(size: 96))
                        .foregroundColor(.secondary)
                }
            }

            VStack(spacing: 8) {
                Text(audio.current?.title ?? "未播放")
                    .font(.title.bold())
                    .lineLimit(1)
                Text(audio.current?.artist.isEmpty == false ? audio.current!.artist : (audio.current?.album ?? ""))
                    .font(.title3)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            // tvOS 没有 SwiftUI Slider，用遥控器可聚焦的快退/快进按钮 + 进度条
            VStack(spacing: 10) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18)).frame(height: 8)
                        Capsule().fill(Color.accentColor)
                            .frame(width: max(8, geo.size.width * progress), height: 8)
                    }
                }
                .frame(height: 8)
                HStack {
                    Text(format(audio.currentTime))
                    Spacer()
                    Button("−15 秒") { audio.seek(to: audio.currentTime - 15) }
                    Button("+15 秒") { audio.seek(to: audio.currentTime + 15) }
                    Spacer()
                    Text(format(audio.duration))
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
            .frame(width: 760)

            HStack(spacing: 48) {
                Button {
                    audio.shuffle.toggle()
                } label: {
                    Image(systemName: "shuffle").font(.title2)
                        .foregroundColor(audio.shuffle ? .accentColor : .secondary)
                }
                Button { audio.previous() } label: {
                    Image(systemName: "backward.fill").font(.largeTitle)
                }
                Button { audio.toggle() } label: {
                    Image(systemName: audio.isLoading ? "ellipsis.circle.fill" : (audio.isPlaying ? "pause.circle.fill" : "play.circle.fill"))
                        .font(.system(size: 64))
                }
                Button { audio.next() } label: {
                    Image(systemName: "forward.fill").font(.largeTitle)
                }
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
            }

            if let err = audio.errorMessage {
                Text("播放失败：\(err)").foregroundColor(.red).font(.caption)
            }
            Spacer()
        }
        .padding(60)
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
