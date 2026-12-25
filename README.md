# Mune

> 無然 · 大音希声

**Mune** 是一款面向 **iOS 17.0+（iPhone / iPad）** 的原生 **SwiftUI + AVPlayer + JavaScriptCore** 音乐客户端。

本项目基于 [`Wow-CaiCai/Coda`](https://github.com/Wow-CaiCai/Coda)（`v0.1.7`）协议与架构演进，并融合 [`codamusic-for-harmony`](https://github.com/moiran1/codamusic-for-harmony) 与 [`codamusic-for-android`](https://github.com/moiran1/codamusic-for-android) 的跨端工程经验，完整兼容 `.codaplugin` 平台插件与洛雪自定义音源脚本。

## 开源协议

本项目遵循 **AGPL-3.0-or-later** 协议发布，详见 [LICENSE](LICENSE) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 核心特性（v0.1.0）

- **原生轻量 `JavaScriptCore` 隔离沙箱**：每个插件/洛雪音源运行在独立的 `JSVirtualMachine` + `JSContext` + 串行队列中，原生同步 `syncJson` 桥接无 IPC 死锁，零 WebView 渲染内存开销。
- **完整插件与洛雪音源兼容**：复用双端验证的 `plugin_preload.js`、`lx_preload.js` 协议，支持本地文件（`.codaplugin` / `.js` / `.zip`）、剪贴板一键导入、粘贴源码、URL 批量导入与插件运行状态诊断/一键重试。
- **原生加解密与压缩引擎**：基于 `CryptoKit` / `CommonCrypto` / `Security` / `libz` 实现 MD5/SHA/HMAC/AES/DES/RSA/Zlib，内置 `QMC`（v1/v2）、`Qishui`（汽水）、`QRC` / `KRC` / `LRCX` 解密与轻量纯 Swift ZIP 解析器。
- **AVPlayer 后台播放与边播边缓**：接入 `AVAudioSession(.playback)`、`MPNowPlayingInfoCenter` 与 `MPRemoteCommandCenter` 锁屏/蓝牙媒控；支持 `AVAssetResourceLoaderDelegate` 自定义请求头与 LRU 边播边缓、15 分钟取链缓存、串行 Seek 队列、看门狗与失败自动换源。
- **三端统一设计语言**：
  - iPad 横屏（`>= 840pt`）全宽悬浮双胶囊底栏（左 6 项可拖拽排序导航随层级自动隐显，右固定 `420pt` 紧凑迷你条）+ 经典左侧栏开关；
  - iPhone / iPad 竖屏（`< 840pt`）底栏 + 迷你条外层抬升零重叠；
  - 全站统一 `MuneSearchBar` 全胶囊（`42pt` / `34pt`）、全站中文平台名 + `MunePlatformBadge` 品牌色胶囊；
  - 二级页 / 详情页 / 播放页「底层常驻 + 上层 100% 不透明整页滑入/滑出」；
  - 6 套主题配色、深空流光背景、黑胶模式（竖屏点封面/胶片切歌词）、`33ms` 逐字歌词插值时钟（缓冲期自动停外推）、翻译/罗马音对齐、端侧「为你推荐」、独立「听歌统计」Bento 仪表盘、WebDAV 云同步。

## 构建与安装

- 本仓库通过 GitHub Actions（`macos-15` + `XcodeGen`）自动运行 iOS Simulator 单元测试并打包未签名 **`Mune-unsigned.ipa`**。
- 产物适用于 TrollStore、SideStore、AltStore 或个人签名工具侧载安装到 iOS 17.0+ 设备。
- 本地生成 Xcode 工程：
  ```bash
  brew install xcodegen
  xcodegen generate
  open Mune.xcodeproj
  ```

## 说明

Mune 本身不提供任何受版权保护的音频内容或官方音源，所有在线数据均来自用户自行导入的第三方插件或自定义音源脚本。
