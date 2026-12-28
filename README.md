# CloudMusicTV

纯 Apple TV 原生 tvOS 音乐播放器（SwiftUI），**分别扫码登录百度网盘 / 阿里云盘，读取歌曲并直接播放**。全程在 Apple TV 的 IPA 内完成，不依赖 NAS、不依赖自建后端、**也不经过 OpenList 公共中继**。

## 架构

```
Apple TV (CloudMusicTV.ipa)
 ├── 设置 →「百度网盘登录」/「阿里云盘登录」
 │     ├── 百度：开放平台官方设备码模式（AppKey / SecretKey 见 BaiduOpenPlatform.swift）
 │     │         openapi.baidu.com/oauth/2.0/device/code → 二维码 + user_code
 │     │         oauth/2.0/token (device_token / refresh_token) → access_token
 │     │         pan.baidu.com/rest/2.0/xpan/file?method=list、/xpan/multimedia?method=filemetas
 │     └── 阿里：passport.aliyundrive.com/newlogin/qrcode/generate.do 官方二维码
 │               query.do 轮询 → bizExt 解码 refreshToken
 │               auth.alipan.com/v2/account/token 刷新 → api.alipan.com/v2/* 文件接口
 ├── 凭据只保存在 tvOS Keychain
 └── 播放：AVPlayer + AVAssetResourceLoaderDelegate
           （为百度直链注入 Cookie / User-Agent / Referer）
```

## 编译 IPA（GitHub Actions）

本机 Windows 无法编译 tvOS，用 GitHub 云端 macOS 编译。已验证构建通过的仓库：<https://github.com/corn993/cloud-music-tv>（Actions Artifacts 中可直接下载 `CloudMusicTV-IPA`）。

从零自建时：

1. 在 GitHub 新建空仓库，把本目录所有文件（含 `.github/workflows/build-tvos.yml`）推送到 `main` 分支
2. 打开仓库 → **Actions** → **Build CloudMusicTV IPA** → **Run workflow**
3. 约 2～4 分钟后，在本次运行页面底部 **Artifacts** 下载 `CloudMusicTV-IPA`（即 `CloudMusicTV.ipa`）
4. 用 **atvloadly**（`http://<N1_IP>:5533`）侧载该未签名 IPA 到 Apple TV

> 免费 Apple ID 证书 7 天到期，由 atvloadly 自动续签（保持 N1 上的 atvloadly 容器运行即可）。

## 首次使用（分别扫码登录）

1. 打开 Apple TV 上的 **CloudMusicTV** →「设置」标签
2. 点击 **「百度网盘登录」** 或 **「阿里云盘登录」**，电视显示对应官方二维码
3. 用手机上的对应网盘 App 扫一扫（百度也可在手机浏览器打开 openapi.baidu.com/device 输入电视显示的授权码），并在手机上点「确认登录 / 允许授权」
4. 手机确认后，电视**自动进入「选择音乐目录」**：进入存放歌曲的文件夹，点「添加」或「添加此目录」加入曲库；可添加多个目录，也可随时移除
5. 点「完成并开始扫描」， App 只扫描已添加的目录；也可点「扫描整个网盘」兜底全盘扫描
6. 两个网盘可同时登录，在「曲库」里合并显示；之后可在「设置」→「音乐目录」重新增删目录
7. 登录失效或想换账号时，在「设置」里点「重新扫码」或「断开」

## 功能

- 百度网盘 + 阿里云盘同时接入，登录成功后可选择并添加音乐目录，按目录精确扫描（最多 6 层目录 / 2000 首）
- 曲库 / 按目录浏览 / 搜索（搜索框需蓝牙键盘）/ 收藏
- 播放 / 暂停 / 上一首 / 下一首 / ±15 秒快进退 / 单曲循环 / 列表循环 / 随机播放
- 支持 mp3、m4a、aac、flac、wav、alac、ogg、opus 等 AVPlayer 可解码格式
- 专辑封面（目录内 cover.jpg / album.png 或网盘缩略图）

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
.github/workflows/build-tvos.yml GitHub Actions 云端编译
CloudMusicTV/
  CloudMusicTVApp.swift          App 入口与全局状态
  Models.swift                   数据模型
  TokenStore.swift               Keychain 凭据 / 收藏持久化
  BaiduOpenPlatform.swift        百度开放平台设备码授权与令牌接口（含应用凭证）
  QRLoginService.swift           百度 & 阿里云盘官方扫码登录引擎
  CloudDriveAPI.swift            百度 & 阿里云盘官方文件接口与串流
  AudioEngine.swift              AVPlayer 队列与自定义请求头串流
  Info.plist
  Views/                         设置、扫码登录、音乐目录选择、曲库、目录、收藏、播放器
```
