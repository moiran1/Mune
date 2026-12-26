# HANDOFF.md — 当前交接状态

## 1. 当前基线
- **仓库**：https://github.com/moiran1/Mune （公开，AGPL-3.0-or-later）
- **分支**：`main`
- **当前版本 / Tag**：`v0.2.0`（`MARKETING_VERSION: 0.2.0`, `CURRENT_PROJECT_VERSION: 200`）
- **发布代码提交**：`075b277`
- **GitHub Release**：https://github.com/moiran1/Mune/releases/tag/v0.2.0
- **直接下载**：https://github.com/moiran1/Mune/releases/download/v0.2.0/Mune-unsigned.ipa
- **产物规格**：`Mune-unsigned.ipa`（`1,957,990` 字节 / 约 `1.87 MiB`，未签名，适用于 iOS 17.0+ 设备侧载安装）
- **Release Asset SHA256**：`b5ba945ca4a65217422434b14110717db6081090fd9618eaf5820df0b7317327`
- **Push 构建 SHA256（`075b277`）**：`f01fc21a38f4829b5c1737fd3964310dd82eddca79cbbe6a86cd2abebeb15367`

## 2. CI 与测试记录
- **Push CI (`075b277`)**：Run `51879761350` — `success`（`Lint Sandbox JS & Assets` + `Test & Build Unsigned IPA` 全绿）
- **Release CI (`v0.2.0`)**：Run `51880554629` — `success`（全步骤绿灯，已自动发布 Release 与上传 `Mune-unsigned.ipa`）
- **核心与 JSC 沙箱测试（`scripts/run_core_tests.swift`）**：**59 通过，0 失败**
  - 在 `v0.1.0` 40 条测试基础上新增：SemVer 与 `PluginUpdateChecker` 多源选最高版本、`PlaybackSliderMath` 点击与边界钳制、`AudioCacheManager` 写入/统计/清理归零、`LocalTasteRecommender` 预设/勾选状态转移/平台歌单种子与去重分离/摘要格式化、`PluginManager.stripBom` UTF-8 BOM 剥离。
- **Bundle 完整性校验**：确认 `Mune.app` 内含 `Mune` 可执行文件、`Info.plist`、`Assets.car`、`AppIcon60x60@2x.png`、`AppIcon76x76@2x~ipad.png`、`jsc_polyfills.js`、`plugin_preload.js`、`lx_preload.js`。

## 3. `v0.2.0` 真机反馈 10 项修复对照
| # | 用户反馈问题 | 本版修复方案 |
|---|---|---|
| 1 | 音源点击「打开」无反应 | 用原生 `UIDocumentPickerViewController`（`asCopy: true` + `UTType.item`）替代 `.fileImporter`，支持多选、`NSFileCoordinator` 回退与 UTF-8 BOM 剥离 |
| 2 | 播放页显示异常，仅显示一小部分 | 将 `FluidAmbientBackground` 收敛至 `GeometryReader` + 严格裁剪容器并置于前景背景层，阻止 `AsyncImage.scaledToFill()` 撑宽全屏页 |
| 3 | 切歌后歌词加载较慢 | 切歌时立即与音频取链并发发起 `loadLyricsAsync`，跨平台兜底改用 `withTaskGroup` 并发竞速并在首个命中后取消其余任务 |
| 4 | 需要设置页二级菜单 | 重构为鸿蒙版风格 5 张卡片入口（播放与外观 / 音源匹配优先级 / 平台账号管理 / 插件与自定义音源 / 存储、备份与日志），滑入不透明子页并动态读取版本号 |
| 5 | 导入插件源后无法自选安装且缺自动更新 | 导入 JSON 源仅订阅并拉取目录供按需勾选安装；新增 `PluginUpdateChecker` 支持启动静默检查、更新提示横幅、单条/一键更新及开关 |
| 6 | 长时间加载并提示无有效音源，点播放又可播 | 明文 HTTP/HTTPS 流式直连原生 `AVURLAsset`（透传请求头），增加 `AVPlayerItem.status` KVO 与真实缓冲看门狗；失败清理旧实例，点播放清黑名单重试 |
| 7 | 缓存占用一直显示 0KB | 在线播放超过 2.5s 后后台下载完整音频写入磁盘缓存并触发 `onCacheChanged` 实时刷新体积与曲目数，设置页提供手动刷新与清理 |
| 8 | 进度条无法点击跳转 | 重写 `PlaybackSliderBar`（`GeometryReader` + `DragGesture(minimumDistance: 0)` + `PlaybackSliderMath`），支持点击直跳、拖动预览与缓冲轨展示 |
| 9 | 推荐页筛选不完善 | 升级为 3 分段弹窗（数据源 / 歌单控制 / 召回平台），支持仅本地/仅平台/混合预设、逐歌单参考与去重双开关、摘要条、平台胶囊、加载更多/换一批与保存自动刷新 |
| 10 | 首页歌曲右侧只有加入歌单按钮 | 首页新增「排行榜」分区并记忆分区；全站（首页/推荐/搜索/详情/音乐库）右侧按钮统一升级为 `SongActionModal`（下一首/喜欢/加歌单/下载/歌手/专辑/不感兴趣） |

## 4. 历史版本
- `v0.1.0`（`fa39f94`）：https://github.com/moiran1/Mune/releases/tag/v0.1.0 （`1,689,234` 字节，Push CI `51838995074`，Release CI `51840038891`，40 通过 0 失败）

## 5. 已规避的 CI / 工程坑点
1. GitHub Actions 在 2026-12 期间 arm64 池（`macos-15` / `macos-latest`）容量紧张且 `macos-14` 已退役，切换到 `macos-26-intel` 后稳定获取 Runner。
2. `macos-26-intel` 上 Homebrew 安装 XcodeGen 较慢且 iOS 26.5 Simulator 启动易挂死：改为直下预编译 `xcodegen.zip`（2 秒完成），并用 macOS 原生 `swiftc` 毫秒级运行 `scripts/run_core_tests.swift`。
3. XcodeGen Target 不支持顶层 `resources:` 键：改为在 `sources:` 中显式配置 `buildPhase: resources` 并保留 `Assets.xcassets`，CI 强校验 `Assets.car` 与 3 个沙箱 JS。

## 6. 待真机回归验证清单
1. 覆盖安装 `v0.2.0` 未签名 IPA，验证「文件」导入带空格/中文/BOM 的 `.js` 音源与多选导入是否一次成功。
2. 打开全屏播放页核验封面、标题、控制栏与流光背景均严格对齐屏幕宽度，无偏移裁剪。
3. 验证切歌起播速度、误报「无有效音源」是否消除、点击进度条任意位置是否立即跳转。
4. 听歌超过 5 秒后进入「设置 → 存储、备份与日志」核验缓存占用与曲目数正常增长。
5. 验证设置页 5 个二级菜单、插件源拉取按需安装与更新检查、推荐页 3 分段筛选及全站歌曲更多操作菜单。

## 7. 关键目录
- `project.yml` — XcodeGen 唯一工程事实源
- `.github/workflows/build-ipa.yml` — `ubuntu-latest` 资产校验 + `macos-26-intel` 核心测试/Release 编译/IPA 校验/自动发版
- `scripts/run_core_tests.swift` — macOS 原生核心引擎与 JSC 沙箱端到端测试 runner
- `Mune/Core/` — 解密、ZIP、网络、Cookie、JSC 沙箱、插件/洛雪运行时、更新检查、AVPlayer 播放/缓存/进度计算/歌词/换源、推荐、统计、WebDAV
- `Mune/UI/` — 6 套主题、响应式双胶囊/左侧栏/窄屏主壳、全站统一组件与完整业务页面
- `MuneTests/` — Xcode XCTest 套件（供本地 Xcode 使用）
