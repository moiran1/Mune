# HANDOFF.md — 当前交接状态

## 1. 当前基线
- **仓库**：https://github.com/moiran1/Mune （公开，AGPL-3.0-or-later）
- **分支**：`main`
- **当前版本 / Tag**：`v0.4.1`（`MARKETING_VERSION: 0.4.1`, `CURRENT_PROJECT_VERSION: 401`）
- **发布代码提交**：`5f1ed9e`
- **GitHub Release**：https://github.com/moiran1/Mune/releases/tag/v0.4.1
- **直接下载**：https://github.com/moiran1/Mune/releases/download/v0.4.1/Mune-unsigned.ipa
- **SideStore / AltStore 订阅源**：https://raw.githubusercontent.com/moiran1/Mune/main/altstore-source.json
- **产物规格**：`Mune-unsigned.ipa`（`2,265,793` 字节 / 约 `2.16 MiB`，未签名，适用于 iOS 17.0+ 设备侧载安装）
- **Release Asset SHA256**：`4e9ff43e132e022fd90cafa3cf3622c5c1e1f368377d1f4f0e8c73fb6008f0f7`
- **Push 构建 SHA256（`5f1ed9e`）**：`602df1356d3c7c45960c8032b184861b555b688d6bc8bb35b4d6dd403fc910d7`

## 2. CI 与测试记录
- **Push CI (`5f1ed9e`)**：Run `51925460830` — `success`（`Lint Sandbox JS & Assets` + `Test & Build Unsigned IPA` 全绿）
- **Release CI (`v0.4.1`)**：Run `51926288981` — `success`（全步骤绿灯，已自动发布 Release 与上传 `Mune-unsigned.ipa`）
- **编译后 `Info.plist` 强校验**：`PASS`（`CFBundleShortVersionString: 0.4.1`、`CFBundleVersion: 401`，含 `UILaunchScreen`、`UIBackgroundModes(audio)`、`UIFileSharingEnabled`、`NSAllowsArbitraryLoads`、`UTExportedTypeDeclarations`）
- **核心与 JSC 沙箱测试（`scripts/run_core_tests.swift`）**：**115 通过，0 失败**（新增 8 条插件 URL/镜像/LFS/EOCD ZIP/索引别名测试）

## 3. `v0.4.1` 修复要点
- 对齐原版 Coda 干净下载通道 `NativeNetProvider.downloadPluginAsset`（保留默认 Cookie 与重定向、不强行伪装 Mobile Safari UA；`403`/`406` 自动带 UA 重试）。
- 自动转换 GitHub `/blob/` → `raw`、`raw` 失败回退 `cdn.jsdelivr.net` 镜像、识别 Git LFS 指针自动跳转 `media.githubusercontent.com`。
- 增强 `PluginManifestValidator.parsePluginIndex`（兼容 `list`/`sources`/`data.plugins`、`download_url`/`packageUrl`/`package`/`file`/`src` 与相对路径补全）与 `looksLikeZipArchive`（扫描尾部 EOCD 兼容前置字节 ZIP）。
- 失败时记录完整 HTTP 状态码、`Content-Type`、文件体积、最终 URL 与内容预览至诊断日志，并在插件设置页常驻显示最近报错详情。

## 4. 历史版本
- `v0.4.0`（`fa94118`）：https://github.com/moiran1/Mune/releases/tag/v0.4.0 （`2,245,710` 字节，107 通过 0 失败，修复 SideStore 黑边与 `Info.plist` 覆写并新增 TTML/PiP/FLAC 探测/三态插件/AirPlay/Siri）
- `v0.3.0`（`9274d4a`）：https://github.com/moiran1/Mune/releases/tag/v0.3.0 （`2,115,875` 字节，92 通过 0 失败）
- `v0.2.0`（`075b277`）：https://github.com/moiran1/Mune/releases/tag/v0.2.0 （`1,957,990` 字节，59 通过 0 失败）
- `v0.1.0`（`fa39f94`）：https://github.com/moiran1/Mune/releases/tag/v0.1.0 （`1,689,234` 字节，40 通过 0 失败）

## 5. 待真机回归验证清单
1. 通过 **SideStore 订阅源一键更新** 至 `v0.4.1`，验证插件源目录拉取与 `.codaplugin` 安装恢复正常；若仍失败，直接复制设置页常驻报错详情或诊断日志即可精准定位。
2. 回归检查全面屏无黑边、锁屏/后台播放、原生灵动岛音频态、画中画悬浮逐字歌词与 AMLL TTML 歌词体验。
