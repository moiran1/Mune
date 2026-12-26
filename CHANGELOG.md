# 更新日志

## [v0.4.3] - 2026-12-26

同步三端统一热修复与审计安全加固，修复 `bitrate` 单位误判、原平台重复请求、二维码双发及搜索竞态，并升级长尾奏歌词体验：

### 紧急修复
- **修复 `bitrate` kbps/bps 单位误判**（`AudioStreamValidator.swift`）：兼容 `128`/`320`/`999`/`1411` kbps，避免正常音质被误拒，并新增 `durationMs` 秒→毫秒防御换算。
- **消除原平台重复请求 & 受限并发竞速**（`SourceSwitcher.swift`）：阶段 A 的 `1.5s` 独占窗口与阶段 B 复用同一个在飞 `ownTask`（不再取消重发）；直连 LX 限并发 `3`；跨平台回退改为仅在直连失败后执行（前 `2` 个命中平台 × 前 `2` 个健康 LX，总并发 `<= 3`）；版本错配惩罚由 `-65` 统一对齐为 `-25`。
- **修复 `LoginModal` 双发 `createQr`**（`AppModals.swift`）：增加 `activeQrChannelId` 去重与可取消的 `qrCreateTask`，防止打开弹窗时 `onAppear` 与 `onChange` 重复申请二维码。
- **修复搜索结果竞态覆盖（`P-02`）**（`SearchView.swift`）：新增 `searchGeneration` 与可取消 `searchTask`，丢弃过期慢搜索响应。

### 安全加固
- **插件 ID 与目录穿越校验（`C-06`）**（`PluginManifestValidator.swift`、`PluginManager.swift`）：强制校验 `^[A-Za-z0-9._-]{1,64}$`（禁止 `..`）与 `standardizedFileURL` 目录前缀。
- **ZIP 解压炸弹防护（`C-10`）**（`MiniZipReader.swift`）：限制最多 `200` 个条目、总解压体积 `<= 50MB`。
- **`SecRandomCopyBytes` 返回值校验（`C-15`）**（`HostCrypto.swift`）：拒绝静默忽略系统熵源错误。

### 歌词与长尾奏体验
- **异常单字与长尾奏软结束归一化**（`LyricParser.swift`）：基于原始时间轴补全行 `endMs` 后再过滤噪音行；逐字歌词单字时长钳制 `<= 6000ms`；纯 LRC 长尾奏/间奏（`> 8000ms`）按字数估算软结束。
- **间奏呼吸点与句尾渐暗**（`NowPlayingSheet.swift`）：间奏等待点阈值下调至 `> 4000ms`，超过 `endMs + 400ms` 的当前行柔和降亮。
- **单曲独立歌词偏移持久化 + 跨平台时长差异热换歌词**（`AppPreferences.swift`、`AppRuntime.swift`、`PlayerController.swift`）：按曲目保存独立时间偏移；歌词兜底匹配升级为 `scoreCandidateMatch >= 85`；解析音频与原曲时长差 `> 6s` 时后台静默重拉匹配歌词。

## [v0.4.2] - 2026-12-26

修复扫码与网页登录、增强插件源一键安装体验、修复切歌进度条延迟归零，并升级为统一 `QualityRace` 全源并发竞速匹配引擎与下一首后台预加载：

### 登录修复（对齐 Coda `auth@1` / `openWebSession` 规范）
- **扫码登录**：引入 `CoreImage`（`CIQRCodeGenerator`）将插件返回的 `qr.url` 渲染为高清二维码；兼容任意 `data:image/*;base64,`（去空白换行）；支持 `qrChannels` 渠道切换、打开自动获取二维码、`confirmed`/`authorized`/`success`/`scanned` 标准状态识别、连续 15 次网络抖动容错与关闭调用 `cancelQr`；透传真实插件报错。
- **网页登录**：`PluginRuntime` 正确解析嵌套 `options.finish.{ cookie, urlPrefix, button }` 与初始 `options.cookies`；`WebLoginSheet` 导航栏右上角新增「完成登录」（优先显示 `finish.button`）确认按钮，支持 500ms Cookie 轮询自动结束、`urlPrefix` 跳转拦截、`WKUIDelegate` 同窗打开第三方登录页与独立 `.nonPersistent()` 会话隔离；`webLogin` 超时放宽至 600s。
- **会话同步与短信登录**：登录保存后立即触发 `restoreSession`，退出登录调用 `logout`；兼容 Coda 标准对象入参的 `sendSmsCode` / `smsLogin`。

### 插件订阅源体验升级
- **一键安装全部**：目录存在未安装或可更新插件时，顶部显示「一键安装全部（N 项）」，限并发 2 实时展示进度与结果汇总。
- **多任务独立转圈**：`installingUrls: Set<String>` 取代单一字符串，并发点击多个插件各自独立显示加载动画互不干扰。
- **醒目已安装标注**：综合 `manifest.id`、`sourceUrl` 与插件名匹配，以绿色 `已安装 vX` / 橙色 `可更新 vX → vY` 胶囊清晰标识。

### 播放与统一最优匹配引擎
- **切歌进度条瞬时归零**：`startTrack` 入口第一时间释放旧 `AVPlayer` 与 `timeObserver`，立即清零进度、缓冲条并重置拖拽状态。
- **真·下一首预加载**：补齐封面预热与稳定播放 5s 后后台静默预缓存下一首音频本体（含加密流提前解密与 60MB 上限），提供「预加载下一首音频」开关（默认开启）。
- **统一 `QualityRace` 全源并发竞速 + 健康度熔断**：新增 `SourceHealthTracker`（连续失败 2 次冷却 3 分钟、EMA 耗时排序、10 分钟单曲失败记忆）；已登录且非 VIP 原平台享 800ms 独占窗口后自动错峰并发，未登录/VIP/冷却中 0ms 全源并发；多洛雪音源并发首胜（不再被坏脚本串行卡死）；官方元数据完整源免除阻塞式 `Range` 探测。

---

## [v0.4.1] - 2026-12-26

修复社区插件源拉取与 `.codaplugin` 安装报「不是有效包」的问题：

### 修复与改进
- **对齐原版 Coda 干净下载通道（`NativeNetProvider.downloadPluginAsset`）**：保留默认 Cookie 与重定向策略，不再向插件下载链接强行注入 Mobile Safari UA（避免网关返回 HTML 挑战页）；HTTP `403`/`406` 自动带浏览器 UA 重试。
- **支持 GitHub `/blob/` 转换、`jsDelivr` 镜像与 LFS 指针自动跳转**：拉取 `raw.githubusercontent.com` 失败时自动回退 `cdn.jsdelivr.net`；下载到 Git LFS 指针文本时自动切至 `media.githubusercontent.com` 拉取真实 `.codaplugin` 二进制包。
- **兼容更多插件源索引格式与相对路径**：`PluginManifestValidator.parsePluginIndex` 新增兼容 `list` / `sources` / `data.plugins` 及 `download_url` / `packageUrl` / `package` / `file` / `src`，并基于订阅源 URL 自动补全相对路径；`looksLikeZipArchive` 支持扫描尾部 EOCD 兼容带前置字节的 ZIP 包。
- **诊断信息增强**：下载或安装失败时记录完整 HTTP 状态码、`Content-Type`、文件体积、最终 URL 与内容预览至诊断日志，并在插件设置页常驻显示最近报错详情。

---

## [v0.4.0] - 2026-12-26

彻底修复 SideStore 侧载黑边与 `Info.plist` 覆写问题，上线 SideStore/AltStore 自动更新源，并批量补齐对齐原版 Coda `v0.1.7` 与系统级体验：

### 重大修复（SideStore 必升）
- **彻底修复 SideStore 侧载上下黑边与后台/文件权限丢失**：移除 `project.yml` 中触发 XcodeGen 模板覆写的 `info: path:` 声明，完整保留 `Mune/Info.plist` 中的 `UILaunchScreen`、`UIBackgroundModes: [audio]`、`UIFileSharingEnabled`、`LSSupportsOpeningDocumentsInPlace`、`NSAppTransportSecurity`、`CADisableMinimumFrameDurationOnPhone`（120Hz）与真实版本号；新增 `UTExportedTypeDeclarations` 注册 `.codaplugin` 文件类型；并在 CI 打包阶段增加 `plutil` 强校验门禁。
- **新增 SideStore / AltStore 订阅源 `altstore-source.json`**：支持一次性添加源后接收后续版本更新推送；「设置 → 存储、备份与日志」内提供一键复制源地址。

### 歌词与音质升级
- **AMLL TTML 逐字歌词库与降噪**：新增 `TTMLParser` 与 `AMLLLyricsClient`（支持 `ncm-lyrics` / `qq-lyrics` / `am-lyrics` / `spotify-lyrics` 三路镜像），切歌并发竞速自动升级精校逐字歌词；`LyricParser` 优先解析 TTML 并过滤作词/作曲/版权声明等非正文行。
- **歌词视觉与动效升级**：支持逐字平滑亮度扫光、对唱副声部（`ttm:agent="v2"`）右对齐，以及前奏/长间奏三点呼吸等待动画。
- **FLAC 真音质头探测**：`AudioStreamValidator.parseFlacHeader` 在轻量 `Range: bytes=0-41` 探测中直接解析真实采样率/位深/声道数（如 `24bit/96kHz`），并在播放页顶栏以徽标展示。

### 视觉与系统级能力
- **封面实时主色提取 + 动态漂移流光 + 详情页沉浸底色**：新增 `ArtworkColorExtractor`（`16×16` RGBA 采样 + `NSCache`），驱动 `FluidAmbientBackground` 低功耗呼吸漂移（播放停则静）与专辑/歌单详情页柔和主色渐变底色。
- **画中画（PiP）桌面悬浮逐字歌词（零 Extension）**：新增 `PiPLyricController`，利用 `AVSampleBufferDisplayLayer` + `AVPictureInPictureController` 在桌面/其他 App 上悬浮显示实时逐字歌词与翻译（SideStore 与 LiveContainer 通用），支持窗内播放/暂停与快进退。
- **原生 AirPlay / 蓝牙输出路由 + Siri 快捷指令**：播放页底栏接入 `AVRoutePickerView`；新增 `MuneAppIntents`（播放/暂停、下一首、喜欢当前歌曲、私人漫游）。

### 插件与交互增强
- **插件三态管理（完整启用 / 仅用于匹配 / 停用）**：支持将纯换源/纯歌词插件设为「仅匹配」，从首页/推荐/搜索隐藏，后台仍参与跨平台换源与歌词兜底。
- **跨平台评论切换**：歌曲详情评论栏支持一键切换其他支持评论的平台拉取热评。
- **短信验证码登录**：`LoginModal` 与 `ScriptPlatform` 补充 `sendSmsCode` / `loginBySms`（支持 60s 倒计时，插件声明时自动显现）。
- **切歌平滑淡入淡出（Crossfade）**：设置页「播放偏好」可选关闭 / 1.5s / 3s / 5s。

---

## [v0.3.0] - 2026-12-26

融合 iOS 原版 Coda (`Wow-CaiCai/Coda`)、鸿蒙版与安卓版三端经验，全面升级封面加载、全屏播放页视觉、音源匹配与流畅播控：

### 问题修复
- **消除全屏播放页上下黑边与露底**：将 `NowPlayingSheet` 提升至 `MainShellView` 最外层 `ZStack`，流光背景 `.ignoresSafeArea()` 铺满整块物理屏幕；顶部新增居中拖拽条（支持下拉关闭），歌词列表增加上下渐隐遮罩与发光当前行（`26pt bold`），贴近原版 Coda 沉浸观感。
- **彻底修复网易云等平台封面加载失败**：新增纯 Swift `ImageURLNormalizer` 与两级缓存 `MuneImageCache`（内存 `NSCache` + 128MB 磁盘 LRU + 请求合并）。自动升级 HTTPS、按 Host 注入防盗链 `Referer`/`User-Agent`、逐字节保留网易云 `imageView` 查询参数中的 `=`（防 HTTP 400），并对 QQ 固定 `R` 档位 / 酷狗 `{size}` 精准改写；`ScriptPlatform` 兜底读取 `picUrl`/`coverImgUrl`/`al.picUrl` 等字段；`MuneArtwork`、流光背景与锁屏封面全面告别不稳定 `AsyncImage`。
- **修复默认匹配到试听/受限/残缺音源**：新增 `AudioStreamValidator` 与轻量 `Range: bytes=0-41` 探测（3s 超时，不误杀超时或不支持 Range 的源），拦截 `freeTrialInfo`/试听 URL/短时长/低码率 `<96k`/小文件 `<450KB`/HTML 错误页；`AVPlayerItem.readyToPlay` 二次校验实际时长防隐瞒试听；`SourceSwitcher` 并行执行直连 LX 质量阶梯与 3 路并发跨平台搜索，并支持 Apple Music 等外源通过跨平台匹配 ID 驱动 LX 完整解链，仅在全源无完整版时才降级为试听兜底（且绝不写入 15 分钟缓存）。

### 体验升级
- **音源选择页 1:1 对齐鸿蒙版**：重写 `SourceSwitcherModal`，包含横向标签栏（`智能推荐` / 各平台检索状态与计数 / `自定义音源` 就绪数）、打开自动并发检索（并发度 3）并增量回填、跨平台 LX 联动、44x44 封面 + 彩色状态胶囊 + 音质标识 + 时长卡片；点击原子切源，失败原曲不断音并原地标红原因。
- **三端融合流畅播放机制**：移植 iOS 原版 Coda `NeteaseCDNHost` 孪生域名容灾（`m7 ↔ m7c` / `m801 ↔ m801c`）与流式解析失败整文件下载兜底；设置 `preferredForwardBufferDuration = 12` 预缓冲并监听 `AVPlayerItemPlaybackStalled` 自动微卡顿恢复；增加 10 分钟跨平台同曲匹配缓存与 DJ/伴奏/Live/翻唱版本防误配惩罚。

---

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
