# CloudMusicTV

纯 Apple TV 原生 tvOS 音乐播放器（SwiftUI），**直接登录百度网盘 / 阿里云盘读取歌曲并播放**，全程在 Apple TV 的 IPA 内完成，不依赖 NAS、不依赖任何自建后端。

## 架构

```
Apple TV (CloudMusicTV.ipa)
 ├── 配对：前台 NWListener 局域网 HTTP 服务(:8899) + 电视显示二维码
 │         手机扫码 → 提交 Refresh Token → 存进 tvOS Keychain
 ├── 曲库：直连 pan.baidu.com/rest/2.0/xpan/*
 │         直连 openapi.alipan.com/adrive/v1.0/openFile/*
 ├── 刷新：api.oplist.org 公共中继接口换取 access_token
 └── 播放：AVPlayer + AVAssetResourceLoaderDelegate
           （为百度网盘 >20MB 文件注入 User-Agent: pan.baidu.com）
```

授权令牌、收藏只保存在 Apple TV 本机，不经过 N1 或第三方自建服务器。

## 编译 IPA（GitHub Actions）

本机 Windows 无法编译 tvOS，用 GitHub 云端 macOS 编译。已验证构建通过的仓库：<https://github.com/corn993/cloud-music-tv>（Artifacts 中可直接下载 `CloudMusicTV-IPA`）。

从零自建时：

1. 在 GitHub 新建空仓库，把本目录所有文件（含 `.github/workflows/build-tvos.yml`）推送到 `main` 分支
2. 打开仓库 → **Actions** → **Build CloudMusicTV IPA** → **Run workflow**
3. 约 3～5 分钟后，在本次运行页面底部 **Artifacts** 下载 `CloudMusicTV-IPA`（即 `CloudMusicTV.ipa`）
4. 用你已跑通的 **atvloadly**（`http://<N1_IP>:5533`）侧载该 IPA 到 Apple TV

> 产物为未签名 IPA，atvloadly/PlumeImpactor 会在安装时自动用你的 Apple ID 签名。免费 Apple ID 证书 7 天到期，atvloadly 会自动续签（保持 N1 上的 atvloadly 容器运行即可）。

## 首次使用（网盘授权）

tvOS 没有文本输入框，也没有摄像头，所以采用「电视显示二维码 → 手机提交令牌」的方式：

1. 打开 Apple TV 上的 **CloudMusicTV** → 进入「设置」标签
2. 手机与 Apple TV 连**同一个 Wi-Fi**，用手机扫描电视上的二维码
3. 在手机打开的页面里按提示：
   - 打开 <https://api.oplist.org/>
   - 百度网盘：选「百度网盘 验证登录」或「百度网盘 OOB 验证」，勾选「使用 OpenList 提供的参数」
   - 阿里云盘：选「阿里云盘 应用登录」，勾选「使用 OpenList 提供的参数」
   - 用网盘 App 扫码授权，复制页面给出的 **Refresh Token（刷新令牌）**
4. 回到手机扫码打开的配对页，选择对应网盘、粘贴 Refresh Token、点「发送到 Apple TV」
5. 回到电视，App 会自动保存令牌并开始扫描歌曲；也可以在「设置」里随时断开或重新扫描

## 功能

- 百度网盘 + 阿里云盘同时接入，曲库自动扫描（最多 6 层目录 / 2000 首）
- 曲库 / 按目录浏览 / 搜索（搜索框需蓝牙键盘）/ 收藏
- 播放 / 暂停 / 上一首 / 下一首 / ±15 秒快进退 / 单曲循环 / 列表循环 / 随机播放
- 支持 mp3、m4a、aac、flac、wav、alac、ogg、opus 等 AVPlayer 可解码格式
- 专辑封面（目录内 cover.jpg / album.png 或网盘缩略图）

## 已知限制（务必了解）

| 限制 | 说明 |
|---|---|
| 令牌刷新依赖公共中继 | `api.oplist.org` 是 OpenList 官方公共接口，免开发者账号，但属于第三方公共服务，偶发限流或不可用时换取 access_token 会失败；令牌本身只存在你的 TV 上 |
| 百度网盘限速 | 非 SVIP 官方接口大文件限速；>20MB 已自动带 `pan.baidu.com` UA，否则会失败 |
| 编码格式 | APE / WMA 等 AVPlayer 不支持，扫描时会出现在列表但无法播放 |
| 局域网配对 | 手机与 Apple TV 需在同一 Wi-Fi；配对服务仅在 App 前台、仅局域网监听 `8899` |
| 侧载证书 | 免费 Apple ID 7 天有效期，由 atvloadly 自动续签；不要用主账号 |

## 目录说明

```
project.yml                      XcodeGen 工程描述
.github/workflows/build-tvos.yml GitHub Actions 云端编译
CloudMusicTV/
  CloudMusicTVApp.swift          App 入口与全局状态
  Models.swift                   数据模型
  TokenStore.swift               Keychain 令牌 / 收藏持久化
  CloudDriveAPI.swift            百度 & 阿里云盘开放 API
  PairingServer.swift            局域网配对 HTTP 服务 + 二维码生成
  AudioEngine.swift              AVPlayer 队列与自定义 UA 串流
  Info.plist
  Views/                         曲库、目录、收藏、设置、播放器
```
