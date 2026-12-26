# HANDOFF.md — 当前交接状态

## 1. 当前基线
- **仓库**：https://github.com/moiran1/Mune （公开，AGPL-3.0-or-later）
- **分支**：`main`
- **当前版本 / Tag**：`v0.3.0`（`MARKETING_VERSION: 0.3.0`, `CURRENT_PROJECT_VERSION: 300`）
- **发布代码提交**：`9274d4a`
- **GitHub Release**：https://github.com/moiran1/Mune/releases/tag/v0.3.0
- **直接下载**：https://github.com/moiran1/Mune/releases/download/v0.3.0/Mune-unsigned.ipa
- **产物规格**：`Mune-unsigned.ipa`（`2,115,875` 字节 / 约 `2.02 MiB`，未签名，适用于 iOS 17.0+ 设备侧载安装）
- **Release Asset SHA256**：`4e9f9c000f67dbd5508492e938422dee0ff730cb727f245807560aba2d12401b`
- **Push 构建 SHA256（`9274d4a`）**：`55ffa3324526e2781479e9c85ebe4655e40d335b3f50830aab04173652bfd29e`

## 2. CI 与测试记录
- **Push CI (`9274d4a`)**：Run `51885276890` — `success`（`Lint Sandbox JS & Assets` + `Test & Build Unsigned IPA` 全绿）
- **Release CI (`v0.3.0`)**：Run `51886128420` — `success`（全步骤绿灯，已自动发布 Release 与上传 `Mune-unsigned.ipa`）
- **核心与 JSC 沙箱测试（`scripts/run_core_tests.swift`）**：**92 通过，0 失败**
  - 在 `v0.2.0` 59 条测试基础上新增 33 条：`ImageURLNormalizer`（网易云 HTTPS 升级/保留 `imageView` 查询参数不转义/防盗链 Referer/QQ `R300x300M000` 档位/酷狗 `{size}`）、`NeteaseCDNHost`（`m7↔m7c`、`m801↔m801c` 孪生容灾与恢复）、`AudioStreamValidator`（显式试听/URL 标记/30s 短时长/低码率/小文件/运行时隐瞒试听/HTML 与 403 拒绝/LX 降档链/DJ 与 Live 版本防误配）、`SourceSwitcher`（正版高于 DJ 翻唱、就绪度 3/2/1/0、接续进度判定、智能推荐降序排序）。
- **Bundle 完整性校验**：确认 `Mune.app` 内含 `Mune` 可执行文件、`Info.plist`、`Assets.car`、`AppIcon60x60@2x.png`、`AppIcon76x76@2x~ipad.png`、`jsc_polyfills.js`、`plugin_preload.js`、`lx_preload.js`。

## 3. `v0.3.0` 三端融合升级与问题修复对照
| # | 用户反馈问题 | 本版根因与修复方案 |
|---|---|---|
| 1 | 播放页上下有黑边（露底页） | `NowPlayingSheet` 原被包裹在 `GeometryReader` 安全区内。已提升至 `MainShellView` 最外层 `ZStack`，`FluidAmbientBackground` `.ignoresSafeArea()` 铺满整屏，并升级双层柔亮流光 + 顶部居中拖拽条（下拉关闭）+ 歌词上下渐隐遮罩与发光当前行（`26pt bold`） |
| 2 | 网易云封面加载不出来 | 原 `AsyncImage` 缺少防盗链 `Referer`/`User-Agent`、未升级 HTTPS 且易被列表滚动取消。已新建 `ImageURLNormalizer`（逐字节保留网易云 `imageView` 查询参数不转义、QQ 固定 `R` 档位保留 `M000`、酷狗 `{size}`、多候选回退）+ `MuneImageCache`（内存 `NSCache` + 128MB 磁盘 LRU + 请求合并）+ `ScriptPlatform.extractCoverUrl` 兜底字段；`MuneArtwork`、流光背景与锁屏封面全站替换 |
| 3 | 默认匹配不完整/受限音源 & 换源页未对齐鸿蒙 | 新建 `AudioStreamValidator` 与 `Range: bytes=0-41` 轻量探测（3s），拦截 `freeTrialInfo`/试听 URL/短时长/低码率 `<96k`/小文件 `<450KB`/HTML 错误页，并在 `AVPlayerItem.readyToPlay` 二次校验实际时长；`SourceSwitcher` 并行直连 LX 质量阶梯与 3 路并发跨平台搜索，支持外源通过跨平台匹配 ID 驱动 LX 解链；`SourceSwitcherModal` 1:1 对齐鸿蒙 `SourceSwitcherSheet.ets`（标签栏状态、打开自动并发检索、彩色状态胶囊、原子切源不断原曲） |
| 4 | 多方学习三端播放与加载机制 | 移植 iOS 原版 Coda `NeteaseCDNHost` 孪生域名容灾与 `playsAsWholeFile` 整文件下载兜底；融合鸿蒙版并发度 3 短超时搜索、就绪度分层与版本修饰词防误配惩罚；借鉴安卓版 `ExoPlayer` 预缓冲思路设 `preferredForwardBufferDuration = 12` 与 `AVPlayerItemPlaybackStalled` 自动微卡顿恢复，以及 10 分钟跨平台同曲匹配缓存 |

## 4. 历史版本
- `v0.2.0`（`075b277`）：https://github.com/moiran1/Mune/releases/tag/v0.2.0 （`1,957,990` 字节，Push CI `51879761350`，Release CI `51880554629`，59 通过 0 失败）
- `v0.1.0`（`fa39f94`）：https://github.com/moiran1/Mune/releases/tag/v0.1.0 （`1,689,234` 字节，Push CI `51838995074`，Release CI `51840038891`，40 通过 0 失败）

## 5. 待真机回归验证清单
1. 覆盖安装 `v0.3.0` 未签名 IPA，打开全屏播放页核验上下黑边与露底彻底消失，流光背景通透且下拉拖拽条可关闭。
2. 浏览网易云歌单、推荐页、播放页与锁屏，确认网易云封面正常加载且列表快速滚动不闪烁裂图。
3. 播放 VIP/受限/Apple Music 歌曲，确认自动跳过 30s 试听优先切到完整音源，并验证右上角换源页（智能推荐/平台状态/自定义音源跨平台 LX 联动/原子切源不断原曲）。
4. 弱网或连续切歌体验预缓冲、CDN 容灾与整文件解析兜底稳定性。

## 6. 关键目录
- `project.yml` — XcodeGen 唯一工程事实源
- `.github/workflows/build-ipa.yml` — `ubuntu-latest` 资产校验 + `macos-26-intel` 核心测试/Release 编译/IPA 校验/自动发版
- `scripts/run_core_tests.swift` — macOS 原生核心引擎与 JSC 沙箱端到端测试 runner
- `Mune/Core/Net/` — `CookieJar`、`ImageURLNormalizer`、`MuneImageCache`、`NativeNetProvider`
- `Mune/Core/Player/` — `PlayerController`、`SourceSwitcher`、`AudioStreamValidator`、`NeteaseCDNHost`、`AudioCacheManager`、`PlaybackSliderMath`、`LyricParser`、`LyricClock`
- `Mune/UI/` — 6 套主题、响应式主壳、`MuneArtwork`、`FluidAmbientBackground`、全屏播放页与鸿蒙对齐版换源弹窗
