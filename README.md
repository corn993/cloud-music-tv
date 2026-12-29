# Coda TV

面向 Apple TV（tvOS 17+）的原生 SwiftUI 音乐播放器：**Coda 的视觉语言与核心体验 + 百度网盘音乐播放**。

Coda TV 参考开源项目 [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda)（AGPL-3.0）的设计语言与封面取色算法，针对 tvOS 遥控器交互重新实现原生界面，并接入百度网盘开放平台官方设备码授权与流式播放链路。

## 核心特性

- **封面取色流光背景**：从专辑封面提取主色/辅色（饱和度加权圆形均值），生成缓慢流动的色晕，播放时流动、暂停时静止
- **Cover Flow 封面流**：按专辑自动分组，3D 翻转封面 + 倒影 + 聚焦放大，遥控器左右键翻封面，点按播放整张专辑
- **全屏歌词**：专辑取色背景 + 逐行高亮 + 当前行逐字渐亮，点击歌词不跳转；顶部与底部控制 UI 在 5 秒无操作后自动隐藏，任意遥控器操作立即唤回
- **百度网盘音乐**：开放平台官方设备码授权（二维码 + 授权码），仅扫描用户手动添加的音乐目录（未添加目录不扫描全盘），`dlink` 拼接 `access_token` 并注入 `pan.baidu.com` UA 流式播放
- **Apple Music 风格全局配色**：纯黑背景、系统深灰卡片、Music 红 `#FC3C44`、白底黑字焦点
- **遥控器完整控制**：播放/暂停、上下曲、进度拖动、随机、单曲/列表循环、系统「正在播放」面板

## 导航结构

`正在播放 / 封面流 / 曲库 / 网盘 / 收藏 / 设置`

- **曲库**：紧凑单行歌名列表，点当前歌曲只跳转播放页、不重新播放
- **网盘**：浏览百度网盘目录、直接播放目录内音频、收藏
- **设置**：百度网盘扫码登录与音乐目录管理、封面与歌词 API（内置网易云公开接口或自定义 URL 模板）、重新扫描曲库

## 首次使用

1. 打开 Apple TV 上的 **Coda TV** →「设置」
2. 点「扫码登录」，电视显示百度开放平台官方二维码与授权码
3. 用手机「百度网盘 App」/「百度 App」扫码，或打开 `openapi.baidu.com/device` 输入授权码并点「允许授权」
4. 手机确认后自动进入「选择音乐目录」，添加存放歌曲的文件夹后点「完成并开始扫描」
5. 到「封面流」翻看专辑封面，或到「曲库」选歌播放

## 编译 IPA（GitHub Actions）

工作流 `.github/workflows/build-tvos.yml` 从 `Info.plist` 读取版本号，产出 `CodaTV-v${VERSION}.ipa`：

1. 将本目录推送到 `main` 分支
2. 打开仓库 → **Actions** → **Build Coda TV IPA** → **Run workflow**
3. 在 Artifacts 下载 `CodaTV-v0.x.ipa`，由 atvloadly 等工具签名侧载到 Apple TV

## 已知限制

| 限制 | 说明 |
|---|---|
| 百度授权有效期 | access_token 30 天有效，App 自动用 refresh_token 续期；失效时在「设置」重新扫码。需在百度开放平台为该应用开通 `netdisk` 权限 |
| 百度限速 | 非 SVIP 直链下载受百度限速影响，已按官方要求注入 `pan.baidu.com` UA |
| 编码格式 | APE / WMA 等 AVPlayer 不支持的格式无法播放 |
| 移植范围 | Coda 的 iOS/macOS 插件系统（JavaScriptCore 自定义音源）、AutoMix/BeatNet、iCloud 同步、逐字 TTML 歌词库未移植到 tvOS；当前歌词为 LRC 逐行 + 进度逐字渐亮 |

## 目录说明

```
project.yml                      XcodeGen 工程描述
.github/workflows/build-tvos.yml GitHub Actions 云端编译
CloudMusicTV/
  CloudMusicTVApp.swift          App 入口与全局状态
  ArtworkPalette.swift           封面主色提取（参考 Coda 算法）
  FluidArtworkBackground.swift   封面取色流光背景
  AudioEngine.swift              AVPlayer 队列、遥控媒体命令与系统播放信息同步
  BaiduOpenPlatform.swift        百度开放平台设备码授权与令牌接口
  QRLoginService.swift           二维码与异步轮询
  CloudDriveAPI.swift            百度 xpan 官方文件接口与目录扫描
  MetadataService.swift          封面与歌词 API（内置网易云 / 自定义模板）
  TokenStore.swift               Keychain 凭据 / 音乐目录 / 收藏持久化
  Theme.swift                    全局 Apple Music 配色与按钮样式
  Views/
    RootView.swift               顶部导航与迷你播放条
    CoverFlowView.swift          Coda 风格 Cover Flow 封面流
    NowPlayingView.swift         全屏歌词、流光背景、5 秒自动隐藏控制
    LibraryView.swift            紧凑曲库与收藏
    BrowseView.swift             百度网盘目录浏览
    PairingView.swift            设置与 API 配置
    QRLoginView.swift            扫码授权
    FolderPickerView.swift       音乐目录选择
```
