# AGENTS.md — AI 协作与开发规范

本文件面向参与 `Mune`（iOS 17.0+ 原生 SwiftUI 音乐客户端）开发的 AI 助手与人类协作者。

## 1. 项目概览
- **应用名称**：`Mune`（源自网名「無然」，寓「大音希声」）
- **仓库**：`moiran1/Mune`（公开）
- **Bundle ID**：`com.moiran.mune`
- **最低系统**：iOS 17.0+（Universal：iPhone + iPad）
- **构建体系**：XcodeGen（`project.yml` 为唯一事实源，`.xcodeproj/` 不入库）+ GitHub Actions `macos-15`
- **语言规范**：回复、文档、提交说明、`CHANGELOG.md`、`HANDOFF.md`、代码注释统一使用简体中文；技术标识符保持原样。

## 2. 架构与红线
1. **沙箱选择 `JavaScriptCore`**：每个插件/洛雪音源使用独立 `JSVirtualMachine` + `JSContext` + 串行 `DispatchQueue`，原生支持同步 `syncJson`，避免 `WKWebView` 内存与异步 IPC 限制；所有注入 `JSContext` 的闭包必须使用 `[weak self]` 防强引用环。
2. **Zlib 必须使用系统 `libz`**：`import zlib` 调用 `inflateInit2_` / `deflateInit2_`（支持 RFC 1950 zlib / gzip / raw deflate），禁止用仅支持 raw 的 `Compression` 框架代替。
3. **Swift 并发设置**：`project.yml` 保持 `SWIFT_VERSION: "5.9"` 与 `SWIFT_STRICT_CONCURRENCY: minimal`。
4. **高频进度隔离**：`PlayerController` 拆分 `PlayerUIState`（低频）与 `PlayerProgressState`（高频），`MiniPlayerBar` 与进度条单独订阅高频状态；缓冲期暂停 `33ms` 歌词插值外推。
5. **UI 设计规范**：全站复用 `MuneSearchBar`（`42pt`/`34pt`）、`MunePlatformBadge`（单平台自动隐藏）、不透明叠层过渡（禁用模糊封面 `opacity` 淡出防残影）、宽屏双胶囊（`>= 840pt`）与窄屏零重叠底栏。
6. **安全红线**：绝不将 Token、密钥或证书密码写入仓库文件、`.git/config`、提交信息或日志。
7. **发版规范**：同步更新 `project.yml`、`CHANGELOG.md`、`.github/workflows/build-ipa.yml` 默认 tag 与 `HANDOFF.md`。
