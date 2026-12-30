import Foundation
import Combine

/// 10Hz 播放时间单独发布，避免 RootView / NowPlayingView 因每秒 10 次
/// objectWillChange 而重建整个 TabView 与控制坞，导致 tvOS 焦点丢失、控制 UI 一闪消失。
final class PlaybackClock: ObservableObject {
    static let shared = PlaybackClock()
    @Published var currentTime: Double = 0
    @Published var lyricIndex: Int = -1

    private init() {}
}
