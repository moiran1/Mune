# HANDOFF.md — 当前交接状态

## 1. 当前基线
- **仓库**：https://github.com/moiran1/Mune （公开）
- **分支**：`main`
- **当前版本**：`v0.1.0`（`MARKETING_VERSION: 0.1.0`, `CURRENT_PROJECT_VERSION: 100`）
- **产物**：GitHub Actions `macos-15` 自动运行 iOS Simulator 单元测试并打包未签名 `Mune-unsigned.ipa`
- **状态**：初始完整实现构建中（待 CI 验证回填）

## 2. 关键目录
- `project.yml` — XcodeGen 唯一工程事实源
- `.github/workflows/build-ipa.yml` — `macos-15` 单测、未签名 IPA 打包与 Release 自动发布
- `Mune/Core/Decryption/` — `HostCrypto`、`AudioContainer`、`QMCDecryptor`、`QishuiDecryptor`、`LyricDecryption`、`ContentDecryption`、`MiniZipReader`
- `Mune/Core/Sandbox/` — `JSCSandboxHost`（原生 `JavaScriptCore` 多槽隔离沙箱）
- `Mune/Core/Plugins/` — `PluginManager`、`PluginRuntime`、`LxRuntime`、`PluginManifestValidator`、`ScriptPlatform`
- `Mune/Core/Net/` — `CookieJar`、`NativeNetProvider`
- `Mune/Core/Player/` — `PlayerController`、`AudioCacheManager`、`MuneResourceLoader`、`LyricParser`、`LyricClock`、`SourceSwitcher`、`PublicLyricFallback`
- `Mune/Core/App/` — `AppRuntime`、`AppPreferences`、`LocalLibraryStore`、`LocalTasteRecommender`、`ListeningStatsStore`、`WebDavSyncService`、`ShareLinkParser`、`PlatformBrandHelper`、`CrashReporter`
- `Mune/UI/` — `MuneTheme`、`NavShellLayout`、`MainShellView`、`HomeView`、`ForYouView`、`StatsView`、`SearchView`、`LibraryView`、`DetailView`、`NowPlayingSheet`、`SettingsView` 与统一组件
- `MuneTests/` — 加密解密、ZIP、JSC 沙箱端到端、歌词时钟、推荐/统计/布局单元测试
