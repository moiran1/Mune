# 第三方鸣谢与来源声明

Mune 遵循 **AGPL-3.0-or-later** 开源协议，在实现过程中参考或移植了以下开源项目的协议与核心算法：

1. **Coda (`Wow-CaiCai/Coda`)**
   - 协议：AGPL-3.0-or-later
   - 说明：Mune 的插件协议（`PluginSDK` / `coda.d.ts` `v0.1.7`）、统一解密入口、`QMC` / `Qishui` / `QRC` / `KRC` / `LRCX` 解密架构、音频容器嗅探及整体交互设计均基于 Coda 协议演进。
2. **MeloX**
   - 说明：QQ 音乐改良 DES 与 QRC 歌词解码算法经由 Coda 移植。
3. **libresoda**
   - 说明：汽水音乐 `play_auth` 密钥还原与 MP4 AES-128-CTR 解密算法经由 Coda 移植。
4. **Coda Music for HarmonyOS & Android (`moiran1/codamusic-for-harmony` / `moiran1/codamusic-for-android`)**
   - 说明：`plugin_preload.js`、`lx_preload.js` 桥接协议、三端统一视觉规范、端侧推荐口味引擎、听歌统计 v2 与播放稳定性守卫。
