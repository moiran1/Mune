# HANDOFF.md — 当前交接状态

## 1. 当前基线
- **仓库**：https://github.com/moiran1/Mune （公开，AGPL-3.0-or-later）
- **分支**：`main`
- **当前版本 / Tag**：`v0.4.3`（`MARKETING_VERSION: 0.4.3`, `CURRENT_PROJECT_VERSION: 403`）
- **发布代码提交**：`8c00fa3`（功能提交 `46366ed`，Swift 5.9 闭包简化修复 `8c00fa3`）
- **GitHub Release**：https://github.com/moiran1/Mune/releases/tag/v0.4.3
- **直接下载**：https://github.com/moiran1/Mune/releases/download/v0.4.3/Mune-unsigned.ipa
- **SideStore / AltStore 订阅源**：https://raw.githubusercontent.com/moiran1/Mune/main/altstore-source.json
- **产物规格**：`Mune-unsigned.ipa`（`2,376,959` 字节 / 约 `2.27 MiB`，未签名，适用于 iOS 17.0+ 设备侧载安装）
- **Release Asset SHA256**：`80790775532b8a1f873c0e3f391b18813b0dda15ce85ff43841406c7130fded6`

## 2. CI 与测试记录
- **Push CI (`8c00fa3`)**：Run `51950916046` — `success`（`Lint Sandbox JS & Assets` + `Test & Build Unsigned IPA` 全绿）
- **Release CI (`v0.4.3`)**：Run `51952185113` — `success`（全步骤绿灯，已自动发布 Release 与上传 `Mune-unsigned.ipa`）
- **编译后 `Info.plist` 强校验**：`PASS`（`CFBundleShortVersionString: 0.4.3`、`2241 B`，含 `UILaunchScreen`、`UIBackgroundModes(audio)`、`UIFileSharingEnabled`、`NSAllowsArbitraryLoads`、`UTExportedTypeDeclarations`）
- **核心与 JSC 沙箱测试（`scripts/run_core_tests.swift`）**：**142 通过，0 失败**（新增 13 条 `bitrate` kbps/bps 与 `durationMs` 防御换算、合法/非法插件 ID、ZIP >200 条目拦截、逐字单字钳制/长尾奏软结束、单曲独立歌词偏移持久化断言）

## 3. `v0.4.3` 更新要点（三端统一热修复与审计加固同步发版）
- **音源与并发修复**：`AudioStreamValidator` 兼容 kbps/bps 与秒→毫秒防御换算；`SourceSwitcher` 复用唯一 `ownTask`（1.5s 独占窗口）、直连 LX 限并发 3、跨平台仅在直连失败后执行（前 2 命中平台 × 前 2 健康 LX，并发 <= 3）、版本错配惩罚统一 `-25`。
- **交互与安全加固**：`LoginModal` 增加 `activeQrChannelId` 去重与可取消 `qrCreateTask`；`SearchView` 新增 `searchGeneration`/`searchTask`（`P-02`）；`PluginManifestValidator`/`PluginManager` 强校验插件 ID 与路径前缀（`C-06`）；`MiniZipReader` 限制 200 条目 / 50MB（`C-10`）；`HostCrypto.randomBytes` 校验 `SecRandomCopyBytes` 返回值（`C-15`）。
- **歌词与长尾奏升级**：`LyricParser` 按原始时间轴补全后过滤噪音、单字钳制 `<=6000ms`、纯 LRC `>8000ms` 软结束；`NowPlayingSheet` 间奏点 `>4000ms` + 句尾渐暗；按曲目独立持久化歌词偏移量；歌词兜底匹配升级 `scoreCandidateMatch >= 85`；音频与原曲时长差 `>6s` 时后台静默热换歌词。

## 4. 历史版本
- `v0.4.2`（`768029a`）：https://github.com/moiran1/Mune/releases/tag/v0.4.2 （`2,372,110` 字节，129 通过 0 失败）
- `v0.4.1`（`5f1ed9e`）：https://github.com/moiran1/Mune/releases/tag/v0.4.1 （`2,265,793` 字节，115 通过 0 失败）
- `v0.4.0`（`fa94118`）：https://github.com/moiran1/Mune/releases/tag/v0.4.0 （`2,245,710` 字节，107 通过 0 失败）
- `v0.3.0`（`9274d4a`）：https://github.com/moiran1/Mune/releases/tag/v0.3.0 （`2,115,875` 字节，92 通过 0 失败）
- `v0.2.0`（`075b277`）：https://github.com/moiran1/Mune/releases/tag/v0.2.0 （`1,957,990` 字节，59 通过 0 失败）
- `v0.1.0`（`fa39f94`）：https://github.com/moiran1/Mune/releases/tag/v0.1.0 （`1,689,234` 字节，40 通过 0 失败）

## 5. 待真机回归验证清单
1. 通过 SideStore 订阅源一键更新至 `v0.4.3`。
2. 实测官方与洛雪音源点歌加载速度（确认不再因 kbps 误拒）、扫码登录不双发二维码、搜索快速切换关键词、长尾奏/跨平台歌曲歌词同步与单曲独立偏移。
