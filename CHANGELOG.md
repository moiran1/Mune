# 更新日志

## [v0.2.0] - 2026-12-26

集中修复真机首测反馈的 10 项问题，并进一步对齐鸿蒙版体验：

### 问题修复
- **修复文件导入「打开」无反应**：使用原生 `UIDocumentPickerViewController`（`asCopy: true` + `UTType.item`）替代 SwiftUI `.fileImporter`，支持多选导入与 `NSFileCoordinator` 回退，并自动剥离 UTF-8 BOM。
- **修复播放页横屏溢出/仅显示一小部分**：将 `FluidAmbientBackground` 收敛进 `GeometryReader` 与严格裁剪容器并置于前景背景层，彻底解决 `AsyncImage.scaledToFill()` 撑宽全屏播放页的问题。
- **修复长时间加载并误报「无有效音源」**：明文 HTTP/HTTPS 流式地址改为原生 `AVURLAsset` 直连播放（透传 `AVURLAssetHTTPHeaderFieldsKey`），增加 `AVPlayerItem.status` KVO 监听与真实缓冲看门狗；失败时自动清理旧实例，点击播放键可清黑名单立即重试。
- **修复缓存占用长期显示 0KB**：在线播放超过 2.5 秒后自动在后台下载完整音频写入磁盘缓存并触发 `onCacheChanged` 实时刷新占用大小与缓存曲目数（设置页支持手动刷新与清理）。
- **修复进度条无法点击跳转**：重写 `PlaybackSliderBar`，基于 `GeometryReader` + `DragGesture(minimumDistance: 0)` 与纯函数 `PlaybackSliderMath` 实现瞬时点击跳转与拖动预览，并展示缓冲进度轨。
- **优化切歌后歌词加载速度**：切歌后歌词与音频取链并行发起，跨平台歌词兜底改为并发竞速并在首个命中后取消其余任务。

### 体验升级
- **设置页二级菜单重构**：对齐鸿蒙版结构，拆分为「播放与外观」「音源匹配优先级」「平台账号管理」「插件与自定义音源」「存储、备份与日志」 5 张卡片，点击滑入不透明子页，并动态读取 `Bundle.main` 版本号。
- **插件源拉取按需安装与自动更新**：导入插件源 JSON 时仅订阅并拉取目录供自行勾选安装（不再强行全量安装）；新增语义化版本 `PluginUpdateChecker`，支持启动静默检查更新、更新提示横幅、单条升级与一键全部更新。
- **推荐页筛选完善**：升级为 3 分段弹窗（数据源 / 歌单控制 / 召回平台），支持「仅本地 / 仅平台 / 本地+平台」预设、逐歌单参考与去重双开关、实时摘要条、平台筛选胶囊、加载更多与换一批，保存后自动刷新推荐。
- **全站歌曲更多操作菜单**：首页新增「排行榜」分区并记忆分区选择；首页、推荐、搜索、详情、音乐库右侧按钮统一升级为 `SongActionModal`（下一首播放、喜欢、添加到歌单、下载到本地、查看歌手、查看专辑、不感兴趣）。

---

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
