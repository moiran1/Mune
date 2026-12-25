# 更新日志

## [v0.1.0] - 2026-12-25

Mune 首个可用版本（iOS 17.0+，未签名 IPA）：

### 核心引擎
- **原生 `JavaScriptCore` 隔离沙箱**：完整兼容 `.codaplugin`（协议 `0.1.7`）与洛雪（LX Music 2.0）自定义音源 `.js`；内置 `jsc_polyfills.js` 补齐 `btoa/atob`、`TextEncoder/TextDecoder`、`URL/URLSearchParams`、`crypto.getRandomValues` 与 `console`。
- **原生加解密与解压**：基于 `CryptoKit` / `CommonCrypto` / `Security` / `libz` 实现 MD5 / SHA / HMAC / AES / DES / RSA / Zlib，支持 `QMC`（v1/v2）、汽水（`qishui`）、`QRC` / `KRC` / `LRCX` 解密与纯 Swift `MiniZipReader`（`.codaplugin` ZIP 解包）。
- **网络与会话**：`URLSession` 原生代理（默认浏览器 `User-Agent`、`bodyText` UTF-8 快路径与 `bodyBase64` 二进制路径）、持久化 `CookieJar` 与 `WKWebView` 内嵌网页登录自动同步 Cookie。
- **插件与音源管理**：支持本地文件（`.codaplugin`/`.js`/`.zip`）、剪贴板一键导入、粘贴源码、URL 批量导入、三态管理、运行态汇总/错误详情/一键重试、后台异步恢复账号会话。

### 音频播放与歌词
- **AVPlayer 后台播放**：`AVAudioSession(.playback)`、`MPNowPlayingInfoCenter`、`MPRemoteCommandCenter`、耳机拔出暂停、来电打断恢复与 `beginBackgroundTask` 息屏切歌保护。
- **流式边播边缓与解密**：`AVAssetResourceLoaderDelegate` 自定义请求头与 LRU 磁盘缓存（200MB / 500MB / 1GB 可配），加密音轨自动下载解密缓存；支持离线下载至「文件」App 可见目录。
- **播放稳定性**：15 分钟取链缓存、下一首预加载、歌词两级预热、串行 Seek 队列、卡顿看门狗、同源续播重试与失败自动切源、倍速播放与睡眠定时器。
- **逐字歌词引擎**：LRC / YRC / QRC / KRC 解析、翻译/罗马音两阶段区间对齐与占位过滤、`33ms` 本地插值时钟（缓冲期自动停外推）、`80ms` 滚动提前量、`0.1s` 偏移微调与逐字扫光高亮。

### 界面与生态
- **三端统一响应式主壳**：iPad 横屏（`>= 840pt`）全宽悬浮双胶囊底栏 + 经典左侧栏切换；iPhone / iPad 竖屏（`< 840pt`）零重叠底栏抬升；6 项一级导航与音源优先级均支持纯拖动排序。
- **全站统一组件与过渡**：`MuneSearchBar` 胶囊搜索栏、`MunePlatformBadge` 品牌色中文平台徽章（单平台自动隐藏）、6 套主题配色 + 跟随系统深浅色、不透明整页滑入/滑出无模糊残影。
- **完整功能页**：首页多平台聚合、为你推荐（端侧口味引擎 + 逐歌单参考/去重双开关 + 不感兴趣闭环）、听歌统计 Bento 仪表盘（宽屏双栏独立滚动）、搜索与分享链接识别、音乐库与 5 个快捷二级子页（接通最近播放/已下载/云盘/收藏专辑/关注歌手真实数据）、详情页（多选批量操作与简介全文弹窗）、沉浸流光全屏播放页（黑胶/封面/歌词/换源/评论/相似/队列纯拖拽）、设置与 WebDAV 云同步。
