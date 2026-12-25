# HANDOFF.md — 当前交接状态

## 1. 当前基线
- **仓库**：https://github.com/moiran1/Mune （公开，AGPL-3.0-or-later）
- **分支**：`main`
- **当前版本 / Tag**：`v0.1.0`（`MARKETING_VERSION: 0.1.0`, `CURRENT_PROJECT_VERSION: 100`）
- **发布代码提交**：`fa39f94`
- **GitHub Release**：https://github.com/moiran1/Mune/releases/tag/v0.1.0
- **直接下载**：https://github.com/moiran1/Mune/releases/download/v0.1.0/Mune-unsigned.ipa
- **产物规格**：`Mune-unsigned.ipa`（`1,689,234` 字节 / 约 `1.61 MB`，未签名，适用于 iOS 17.0+ 设备侧载安装）
- **验证 SHA256（Push 构建 `fa39f94`）**：`d64e89736c240b3e9d9d4d10e176341bb6e62f04bfa6d2a50adf83332568150b`

## 2. CI 与测试记录
- **Push CI (`fa39f94`)**：Run `51838995074` — `success`（`Lint Sandbox JS & Assets` + `Test & Build Unsigned IPA` 全绿）
- **Release CI (`v0.1.0`)**：Run `51840038891` — `success`（全步骤绿灯，已自动发布 Release 与上传 `Mune-unsigned.ipa`）
- **核心与 JSC 沙箱测试（`scripts/run_core_tests.swift`）**：**40 通过，0 失败**
  - 覆盖：`HostCrypto`（MD5/SHA256/HMAC/AES-CBC/AES-CTR/AES-GCM/`libz` zlib+gzip+raw）、`AudioContainer`、`MiniZipReader` + `PluginManifestValidator`、KRC/LRCX 解密、`LxRuntime` 与 `PluginRuntime` 在原生 `JavaScriptCore` 沙箱中的端到端激活与调用、歌词解析/翻译对齐/占位过滤/缓冲停外推/中日文识别、宽窄屏布局零重叠、推荐去重与屏蔽、分享链接、平台中文名/映射、导航归一化、听歌统计聚合、换源匹配打分。
- **Bundle 完整性校验**：确认 `Mune.app` 内含 `Mune` 可执行文件、`Info.plist`、`Assets.car`、`AppIcon60x60@2x.png`、`AppIcon76x76@2x~ipad.png`、`jsc_polyfills.js`、`plugin_preload.js`、`lx_preload.js`。

## 3. 已规避的 CI / 工程坑点
1. GitHub Actions 在 2026-12 期间 arm64 池（`macos-15` / `macos-latest`）容量紧张且 `macos-14` 已退役，切换到 `macos-26-intel` 后秒抢 Runner。
2. `macos-26-intel` 上 Homebrew 安装 XcodeGen 较慢且 iOS 26.5 Simulator 启动易挂死：已改为直下预编译 `xcodegen.zip`（2 秒完成），并用 macOS 原生 `swiftc` 毫秒级运行 `scripts/run_core_tests.swift`。
3. XcodeGen Target 不支持顶层 `resources:` 键：已改为在 `sources:` 中显式配置 `buildPhase: resources` 并保留 `Assets.xcassets`，CI 强校验 `Assets.car` 与 3 个沙箱 JS。

## 4. 待真机验证清单
1. 使用 TrollStore / SideStore / AltStore / 自签工具安装 `Mune-unsigned.ipa` 到 iOS 17.0+ 设备，检查居中音符图标与深浅色主题启动。
2. 导入 `.codaplugin` 插件或洛雪 `.js` 音源（文件 / 剪贴板 / 粘贴源码 / URL），确认「设置」运行状态徽章与失败重试正常。
3. 验证首页聚合、搜索与分享链接直达、为你推荐（口味设置 + 不感兴趣）、听歌统计、音乐库快捷子页（云盘/收藏专辑/关注歌手）。
4. 验证在线播控、边播边缓、锁屏封面/进度条/蓝牙切歌、逐字歌词高亮与 0.1s 偏移微调、换源、纯拖动排序（一级导航/音源优先级/播放队列）、WebDAV 同步。

## 5. 关键目录
- `project.yml` — XcodeGen 唯一工程事实源
- `.github/workflows/build-ipa.yml` — `ubuntu-latest` 资产校验 + `macos-26-intel` 核心测试/Release 编译/IPA 校验/自动发版
- `scripts/run_core_tests.swift` — macOS 原生核心引擎与 JSC 沙箱端到端测试 runner
- `Mune/Core/` — 解密、ZIP、网络、Cookie、JSC 沙箱、插件/洛雪运行时、AVPlayer 播放/缓存/歌词/换源、推荐、统计、WebDAV
- `Mune/UI/` — 6 套主题、响应式双胶囊/左侧栏/窄屏主壳、全站统一组件与完整业务页面
- `MuneTests/` — Xcode XCTest 套件（供本地 Xcode 使用）
