# HANDOFF.md — 当前交接状态

## 1. 当前基线
- **仓库**：https://github.com/moiran1/Mune （公开，AGPL-3.0-or-later）
- **分支**：`main`
- **当前版本 / Tag**：`v0.4.0`（`MARKETING_VERSION: 0.4.0`, `CURRENT_PROJECT_VERSION: 400`）
- **发布代码提交**：`fa94118`
- **GitHub Release**：https://github.com/moiran1/Mune/releases/tag/v0.4.0
- **直接下载**：https://github.com/moiran1/Mune/releases/download/v0.4.0/Mune-unsigned.ipa
- **SideStore / AltStore 订阅源**：https://raw.githubusercontent.com/moiran1/Mune/main/altstore-source.json
- **产物规格**：`Mune-unsigned.ipa`（`2,245,710` 字节 / 约 `2.14 MiB`，未签名，适用于 iOS 17.0+ 设备侧载安装）
- **Release Asset SHA256**：`b7a58e80c3119d6c317dc932c4912fbd40d24d8a0c0e21edd2351e4a59d7bcf5`
- **Push 构建 SHA256（`fa94118`）**：`0f5bf1db6861d149f409add61a99da5e7c83b84874df5287b7ab8db9a89c4065`

## 2. CI 与测试记录
- **Push CI (`fa94118`)**：Run `51921849136` — `success`（`Lint Sandbox JS & Assets` + `Test & Build Unsigned IPA` 全绿）
- **Release CI (`v0.4.0`)**：Run `51922821395` — `success`（全步骤绿灯，已自动发布 Release 与上传 `Mune-unsigned.ipa`）
- **编译后 `Info.plist` 强校验**：`PASS`（体积由旧版 `969 B` 恢复为 `2,241 B`，确认 `CFBundleShortVersionString: 0.4.0`、`CFBundleVersion: 400`、`UILaunchScreen`、`UIBackgroundModes(audio)`、`UIFileSharingEnabled`、`NSAllowsArbitraryLoads`、`UTExportedTypeDeclarations` 全部真实写入）
- **核心与 JSC 沙箱测试（`scripts/run_core_tests.swift`）**：**107 通过，0 失败**
  - 在 `v0.3.0` 92 条测试基础上新增 15 条：`TTMLParser`（4 种时间格式/逐字 span/译文/罗马音/对唱声部）、`AMLLLyricsClient` 目录映射、`LyricParser` 元数据噪音行过滤、`AudioStreamValidator.parseFlacHeader`（`24bit/96kHz` Hi-Res / `16bit/44.1kHz` CD / 非法头）以及 `AppPreferences` 的 `matchOnlySourceIds` 与 `crossfadeDurationSec` 持久化。

## 3. `v0.4.0` 关键修复与新增能力
| 类别 | 变更要点 |
|---|---|
| SideStore 黑边与权限根治 | 删除 `project.yml` 中触发 XcodeGen 模板覆写的 `info: path: Mune/Info.plist`，完整保留 `UILaunchScreen`、`UIBackgroundModes(audio)`、`UIFileSharingEnabled`、`NSAllowsArbitraryLoads`、`CADisableMinimumFrameDurationOnPhone` 与 `.codaplugin` `UTExportedTypeDeclarations`；CI 增设 `plutil` 强校验 |
| SideStore / AltStore 订阅源 | 新增根目录 `altstore-source.json`（含 `0.1.0`–`0.4.0` 全部版本及真实字节数），设置页支持一键复制 |
| 歌词与真音质 | 新增 `TTMLParser`、`AMLLLyricsClient`（三路镜像竞速升级精校逐字歌词）、作词/作曲噪音行过滤、逐字平滑扫光、对唱右对齐、前奏/间奏呼吸点、FLAC 42 字节头真音质探测徽标 |
| 视觉与系统级能力 | 新增 `ArtworkColorExtractor`（封面主色呼吸漂移流光 + 详情页沉浸底色）、`PiPLyricController`（零 Extension 画中画桌面悬浮逐字歌词，SideStore/LiveContainer 通用）、`AirPlayRouteButton` 与 `MuneAppIntents`（Siri/快捷指令） |
| 插件与交互增强 | 插件三态（完整启用 / 仅用于匹配 `matchOnly` / 停用）、跨平台评论切换、短信验证码登录（60s 倒计时）、切歌平滑淡入淡出（Crossfade） |

## 4. 历史版本
- `v0.3.0`（`9274d4a`）：https://github.com/moiran1/Mune/releases/tag/v0.3.0 （`2,115,875` 字节，92 通过 0 失败）
- `v0.2.0`（`075b277`）：https://github.com/moiran1/Mune/releases/tag/v0.2.0 （`1,957,990` 字节，59 通过 0 失败）
- `v0.1.0`（`fa39f94`）：https://github.com/moiran1/Mune/releases/tag/v0.1.0 （`1,689,234` 字节，40 通过 0 失败）

## 5. 待真机回归验证清单
1. 使用 **SideStore 独立侧载** 安装 `v0.4.0`，确认全屏无黑边、锁屏/切后台可持续播放、原生灵动岛音频态出现、「文件」App 可见 `Mune/Downloads`、`.codaplugin` 可直接点击导入。
2. 在 SideStore 添加 `https://raw.githubusercontent.com/moiran1/Mune/main/altstore-source.json` 验证源解析正常。
3. 播放支持 AMLL 或逐字歌词的歌曲，体验逐字扫光、对唱右对齐、间奏呼吸点与 FLAC 真实采样率徽标。
4. 点击播放页底部 PiP 按钮切回桌面体验画中画悬浮逐字歌词，测试窗内暂停/播放。
5. 验证插件「仅匹配」模式、评论跨平台切换、AirPlay 输出切换与 Siri 快捷指令。
