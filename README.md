# Mune

> 無然 · 大音希声

**Mune** 是一款面向 **iOS 17.0+（iPhone / iPad）** 的原生 **SwiftUI + AVPlayer + JavaScriptCore** 音乐客户端。

本项目基于 [`Wow-CaiCai/Coda`](https://github.com/Wow-CaiCai/Coda)（`v0.1.7`）协议与架构演进，并融合 [`codamusic-for-harmony`](https://github.com/moiran1/codamusic-for-harmony) 与 [`codamusic-for-android`](https://github.com/moiran1/codamusic-for-android) 的跨端工程经验，完整兼容 `.codaplugin` 平台插件与洛雪自定义音源脚本。

## 开源协议

本项目遵循 **AGPL-3.0-or-later** 协议发布，详见 [LICENSE](LICENSE) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 下载与订阅更新（推荐 SideStore / AltStore）

- **最新 Release 下载**：https://github.com/moiran1/Mune/releases/latest
- **SideStore / AltStore 自动更新源**：
  ```text
  https://raw.githubusercontent.com/moiran1/Mune/main/altstore-source.json
  ```
  在 SideStore / AltStore 中添加一次该源地址，后续发布新版时即可一键更新。产物适用于 TrollStore、SideStore、AltStore 或个人签名工具侧载安装到 iOS 17.0+ 设备。

## 核心特性（v0.4.0）

- **原生轻量 `JavaScriptCore` 隔离沙箱**：每个插件/洛雪音源运行在独立的 `JSVirtualMachine` + `JSContext` + 串行队列中，零 WebView 渲染内存开销。
- **完整插件与洛雪音源生态**：兼容 `.codaplugin`（协议 `0.1.7`，已注册系统文件类型）与洛雪 `.js` 自定义音源；支持本地多选/剪贴板/粘贴/URL 导入、社区插件源按需安装、语义化版本自动更新检查、**三态管理（完整启用 / 仅用于匹配 / 停用）**、扫码/网页/短信验证码登录。
- **三端融合音源匹配与播控**：15 分钟完整流缓存（绝不缓存试听）、10 分钟同曲匹配缓存、`Range: bytes=0-41` 轻量探测与 **FLAC 真实采样率/位深头探测**、运行时试听片段二次拦截、网易云 CDN 孪生域名容灾、整文件下载兜底、切歌平滑淡入淡出（Crossfade）、鸿蒙对齐版并发换源页。
- **AMLL TTML 逐字歌词与画中画悬浮歌词**：内置 `TTMLParser` 与三路镜像 `AMLLLyricsClient`，支持逐字平滑亮度扫光、译文/罗马音对齐、对唱右对齐、间奏呼吸点、作词/作曲噪音过滤；内置零 Extension **画中画（PiP）桌面悬浮逐字歌词**（SideStore 与 LiveContainer 通用）。
- **封面实时取色与原生系统集成**：`ImageURLNormalizer` + 两级 `MuneImageCache`（修复网易云防盗链与参数转义）；`ArtworkColorExtractor` 驱动播放页动态呼吸流光与详情页沉浸底色；支持 `AVRoutePickerView` AirPlay 路由、Siri 快捷指令（`AppIntents`）、端侧「为你推荐」、「听歌统计」Bento 仪表盘、跨平台评论切换与 WebDAV 云同步。

## 本地构建

```bash
brew install xcodegen
xcodegen generate
open Mune.xcodeproj
```

## 说明

Mune 本身不提供任何受版权保护的音频内容或官方音源，所有在线数据均来自用户自行导入的第三方插件或自定义音源脚本。
