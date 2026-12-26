# HANDOFF.md — 当前交接状态

## 1. 当前基线
- **仓库**：https://github.com/moiran1/Mune （公开，AGPL-3.0-or-later）
- **分支**：`main`
- **当前版本 / Tag**：`v0.4.2`（`MARKETING_VERSION: 0.4.2`, `CURRENT_PROJECT_VERSION: 402`）
- **发布代码提交**：`768029a`
- **GitHub Release**：https://github.com/moiran1/Mune/releases/tag/v0.4.2
- **直接下载**：https://github.com/moiran1/Mune/releases/download/v0.4.2/Mune-unsigned.ipa
- **SideStore / AltStore 订阅源**：https://raw.githubusercontent.com/moiran1/Mune/main/altstore-source.json
- **产物规格**：`Mune-unsigned.ipa`（`2,372,110` 字节 / 约 `2.26 MiB`，未签名，适用于 iOS 17.0+ 设备侧载安装）
- **Release Asset SHA256**：`97372dc10bd251a33507f06e3ec1a48ccaccc96146eca3641e591be61e2d08f6`

## 2. CI 与测试记录
- **Push CI (`768029a`)**：Run `51930811937` — `success`（`Lint Sandbox JS & Assets` + `Test & Build Unsigned IPA` 全绿）
- **Release CI (`v0.4.2`)**：Run `51931465199` — `success`（全步骤绿灯，已自动发布 Release 与上传 `Mune-unsigned.ipa`）
- **编译后 `Info.plist` 强校验**：`PASS`（`CFBundleShortVersionString: 0.4.2`、`CFBundleVersion: 402`、`2241 B`，含 `UILaunchScreen`、`UIBackgroundModes(audio)`、`UIFileSharingEnabled`、`NSAllowsArbitraryLoads`、`UTExportedTypeDeclarations`）
- **核心与 JSC 沙箱测试（`scripts/run_core_tests.swift`）**：**129 通过，0 失败**（新增 14 条 `SourceHealthTracker` 熔断/排序/失败记忆、`WebSession` 嵌套 `finish` 协议解析、`QR` 状态兼容、`preloadNextAudio` 偏好持久化断言）

## 3. `v0.4.2` 更新要点（三端统一最优匹配同步发版）
- **扫码/网页登录修复**：`CIQRCodeGenerator` 渲染 `qr.url`、`qrChannels` 切换、`confirmed`/`scanned` 识别、15 次抖动容错、`cancelQr`、登录后立即 `restoreSession`、标准短信入参；`WebLoginSheet` 右上角新增「完成登录」确认按钮、解析嵌套 `options.finish.{ cookie, urlPrefix, button }`、500ms Cookie 轮询、`urlPrefix` 拦截、`WKUIDelegate` 同窗打开、`.nonPersistent()`、600s 超时。
- **插件源目录增强**：顶部「一键安装全部」、`installingUrls: Set<String>` 多任务独立转圈、绿色 `已安装 vX` / 橙色 `可更新 vX` 胶囊标注。
- **播放与统一 `QualityRace` 竞速引擎**：切歌入口立即销毁旧 `AVPlayer` 与定时器并归零进度/缓冲与拖拽态；升级为 URL + 歌词 + 封面 + 5s 后音频本体后台预缓存（配开关）；新增 `SourceHealthTracker`（2 次失败熔断 3 分钟、EMA 耗时排序、10 分钟单曲失败记忆），已登录非 VIP 原平台享 800ms 独占窗口后错峰并发，多 LX 并发首胜，官方完整源免除多余 `Range` 探测。

## 4. 历史版本
- `v0.4.1`（`5f1ed9e`）：https://github.com/moiran1/Mune/releases/tag/v0.4.1 （`2,265,793` 字节，115 通过 0 失败）
- `v0.4.0`（`fa94118`）：https://github.com/moiran1/Mune/releases/tag/v0.4.0 （`2,245,710` 字节，107 通过 0 失败）
- `v0.3.0`（`9274d4a`）：https://github.com/moiran1/Mune/releases/tag/v0.3.0 （`2,115,875` 字节，92 通过 0 失败）
- `v0.2.0`（`075b277`）：https://github.com/moiran1/Mune/releases/tag/v0.2.0 （`1,957,990` 字节，59 通过 0 失败）
- `v0.1.0`（`fa39f94`）：https://github.com/moiran1/Mune/releases/tag/v0.1.0 （`1,689,234` 字节，40 通过 0 失败）

## 5. 待真机回归验证清单
1. 通过 SideStore 订阅源一键更新至 `v0.4.2`。
2. 实测扫码登录（含 URL 型二维码展示）、网页登录确认按钮与自动关闭、插件一键安装与独立转圈、切歌进度条瞬时归零与推荐页点歌提速。
