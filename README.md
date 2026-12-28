# CloudMusicTV

纯 Apple TV 原生 tvOS 音乐播放器（SwiftUI），**通过百度网盘开放平台官方设备码授权，读取歌曲并直接播放**。

## 架构

```
Apple TV (CloudMusicTV-v0.x.ipa)
 ├── 设置 →「百度网盘扫码登录」
 │     └── 开放平台官方设备码模式（AppKey / SecretKey 见 BaiduOpenPlatform.swift）
 │           openapi.baidu.com/oauth/2.0/device/code → 二维码 + user_code
 │           oauth/2.0/token (device_token / refresh_token) → access_token
 │           pan.baidu.com/rest/2.0/xpan/file?method=list
 │           pan.baidu.com/rest/2.0/xpan/multimedia?method=filemetas&dlink=1
 │           dlink 必须拼接 access_token，下载 UA 必须为 pan.baidu.com
 ├── 凭据只保存在 tvOS Keychain
 ├── 扫描：仅扫描已添加的音乐目录；未添加目录时不扫描全盘
 ├── 封面/歌词：本地同名 .lrc / cover 优先；缺失时走「设置 → 封面与歌词 API」
 │           （内置网易云公开接口，或自定义 URL 模板）
 ├── 播放：AVPlayer + AVAssetResourceLoaderDelegate（注入 pan.baidu.com UA、正确设置 UTI/Range）
 │           MPRemoteCommandCenter + MPNowPlayingInfoCenter：遥控器播放/暂停/上下曲/进度拖动
 └── UI：顶部导航「正在播放 / 曲库 / 目录 / 收藏 / 设置」+ 自定义 tvOS App 图标与 Top Shelf
           正在播放页：专辑图 + 滚动歌词 + 可拖动进度条 + 红字播放诊断
```

### 遥控器操作（v0.6）

| 操作 | 效果 |
|---|---|
| 顶部导航选「正在播放」 | 显示当前歌曲、专辑图、滚动歌词与全部控制 |
| 在曲库/目录/收藏再次点选当前歌曲 | **不重新播放**，直接跳转到「正在播放」页 |
| 遥控器播放/暂停键 | 播放或暂停当前歌曲（与界面状态实时同步） |
| 长按播放键呼出系统「正在播放」面板 | 可拖动进度、切上一曲/下一曲，显示当前曲名、歌手、专辑与封面 |
| 聚焦进度条后轻点遥控器左右边缘 | 按 15 秒步进调整进度（也可用 ±15 秒按钮微调；tvOS 不支持 `Slider`，故采用可聚焦进度条） |
| 左右移动选中「随机」「单曲循环」按钮后点按 | 切换随机播放 / 不循环 → 列表循环 → 单曲循环 |
| 菜单键 | 从二级/全屏流程返回 |

## 编译 IPA（GitHub Actions）

从零自建时：

1. 在 GitHub 新建空仓库，把本目录所有文件（含 `.github/workflows/build-tvos.yml`）推送到 `main` 分支
2. 打开仓库 → **Actions** → **Build CloudMusicTV IPA** → **Run workflow**
3. 约 2～4 分钟后，在本次运行页面底部 **Artifacts** 下载 `CloudMusicTV-v0.x.ipa`
4. 侧载该未签名 IPA 到 Apple TV

> 免费 Apple ID 证书 7 天到期，由 atvloadly 自动续签（保持 N1 上的 atvloadly 容器运行即可）。

## 首次使用

1. 打开 Apple TV 上的 **CloudMusicTV** →「设置」标签
2. 点击 **「扫码登录」**，电视显示百度开放平台官方二维码与授权码
3. 用手机「百度网盘 App」/「百度 App」扫码，或在手机浏览器打开 `openapi.baidu.com/device` 输入授权码，点「允许授权」
4. 手机确认后，电视**自动进入「选择音乐目录」**：进入存放歌曲的文件夹，点「添加」或「添加此目录」加入曲库；可添加多个目录，也可随时移除
5. 点「完成并开始扫描」，App 只扫描已添加目录中的音频文件；**未添加目录时不会扫描全盘**
6. 之后可在「设置」→「音乐目录」重新增删目录，或点「重新扫描曲库」刷新曲库
7. 在「设置 → 封面与歌词 API」选择「内置网易云」（默认）或填自定义 URL 模板；本地同名 .lrc / 封面优先，缺失时自动调用 API 补齐
8. 登录失效或想换账号时，在「设置」里点「重新扫码」或「断开」

## 功能

- 百度网盘官方设备码授权，登录成功后可选择并添加音乐目录，仅扫描已添加目录的音频（最多 6 层 / 2000 首；未添加目录不扫描全盘）
- 曲库 / 按目录浏览 / 搜索（搜索框需蓝牙键盘）/ 收藏
- 播放 / 暂停 / 上一首 / 下一首 / ±15 秒快进退 / 单曲循环 / 列表循环 / 随机播放
- 支持 mp3、m4a、aac、flac、wav、alac、ogg、opus 等 AVPlayer 可解码格式
- 专辑封面（目录内 cover.jpg / album.png 或网盘大尺寸缩略图）+ 顶部导航「正在播放」页（点歌自动进入）与滚动歌词
- 自定义 App 图标（黑胶唱片 + 琥珀音符 + 声波环）与 Top Shelf 顶部货架横幅
- 歌词：自动匹配歌曲同目录同名 `.lrc`（忽略大小写/空白/序号前缀），支持点击歌词跳转、当前行高亮与渐变滚动
- 播放诊断：出错时播放页自动显示红字详细日志（HTTP 状态码、errno、UTI、AVError code 等），支持「重试播放」，可直接截图发我定位

## 已知限制（务必了解）

| 限制 | 说明 |
|---|---|
| 百度授权有效期 | 设备码授权后 access_token 30 天有效，App 自动用 refresh_token 续期；若失效在「设置」里重新扫码即可。需在百度开放平台为该应用开通 `netdisk` 权限 |
| 百度限速 | 非 SVIP 直链下载受百度限速影响；已按官方要求注入 `pan.baidu.com` UA |
| 编码格式 | APE / WMA 等 AVPlayer 不支持，扫描时会出现在列表但无法播放 |
| 侧载证书 | 免费 Apple ID 7 天有效期，由 atvloadly 自动续签；不要用主账号 |

## 目录说明

```
project.yml                      XcodeGen 工程描述
.github/workflows/build-tvos.yml GitHub Actions 云端编译（按 Info.plist 版本号命名 IPA）
CloudMusicTV/
  CloudMusicTVApp.swift          App 入口与全局状态
  Models.swift                   数据模型
  TokenStore.swift               Keychain 凭据 / 收藏持久化
  BaiduOpenPlatform.swift        百度开放平台设备码授权与令牌接口（含应用凭证）
  QRLoginService.swift           百度开放平台设备码二维码与异步轮询
  CloudDriveAPI.swift            百度 xpan 官方文件接口与串流
  AudioEngine.swift              AVPlayer 队列、遥控媒体命令与系统播放信息同步
  Assets.xcassets/               tvOS App 图标与 Top Shelf 横幅
  MetadataService.swift          封面与歌词 API（内置网易云 / 自定义模板）
  Theme.swift                    全局配色与胶囊按钮样式
  Info.plist
  Views/                         设置、扫码登录、音乐目录选择、曲库、目录、收藏、独立播放页
```
