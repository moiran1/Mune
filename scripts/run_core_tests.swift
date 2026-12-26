import Foundation

var passed = 0
var failed = 0

func check(_ cond: @autoclosure () -> Bool, _ name: String, _ detail: String = "") {
    if cond() {
        passed += 1
        print("  [PASS] \(name)")
    } else {
        failed += 1
        print("  [FAIL] \(name) \(detail)")
    }
}

@main
struct CoreTestRunner {
    static func main() async {
        print("=== Mune 核心引擎与 JSC 沙箱测试 ===")

        // 1. Crypto & Zlib
        do {
            let md5 = try HostCrypto.hash(algorithm: "md5", data: Data("mune".utf8))
            check(HostCrypto.encodeHex(md5).count == 32, "HostCrypto MD5")
            let sha = try HostCrypto.hash(algorithm: "sha256", data: Data("mune".utf8))
            check(sha.count == 32, "HostCrypto SHA256")
            let mac = try HostCrypto.hmac(algorithm: "sha256", key: Data("secret".utf8), data: Data("hello".utf8))
            check(mac.count == 32, "HostCrypto HMAC-SHA256")

            let key = Data("0123456789abcdef".utf8)
            let iv = Data("abcdef0123456789".utf8)
            let plain = Data("Mune 無然 · 大音希声".utf8)
            let cbcEnc = try HostCrypto.cipher(algorithm: "aes", mode: "cbc", encrypt: true, data: plain, key: key, iv: iv, padding: true)
            let cbcDec = try HostCrypto.cipher(algorithm: "aes", mode: "cbc", encrypt: false, data: cbcEnc, key: key, iv: iv, padding: true)
            check(cbcDec == plain, "AES-CBC 往返")

            let ctrEnc = try HostCrypto.cipher(algorithm: "aes", mode: "ctr", encrypt: true, data: plain, key: key, iv: iv, padding: false)
            let ctrDec = try HostCrypto.cipher(algorithm: "aes", mode: "ctr", encrypt: false, data: ctrEnc, key: key, iv: iv, padding: false)
            check(ctrDec == plain, "AES-CTR 往返")

            let gcmIv = Data("123456789012".utf8)
            let aad = Data("header".utf8)
            let sealed = try HostCrypto.cipher(algorithm: "aes", mode: "gcm", encrypt: true, data: plain, key: key, iv: gcmIv, aad: aad)
            let opened = try HostCrypto.cipher(algorithm: "aes", mode: "gcm", encrypt: false, data: sealed, key: key, iv: gcmIv, aad: aad)
            check(opened == plain, "AES-GCM 往返")

            let bigPlain = Data(repeating: 0x41, count: 1024) + Data("Mune zlib check".utf8)
            for fmt in ["zlib", "gzip", "raw"] {
                let comp = try HostCrypto.deflate(bigPlain, format: fmt)
                let inf = try HostCrypto.inflate(comp, format: fmt)
                check(inf == bigPlain, "libz 往返 (\(fmt))")
            }
        } catch {
            check(false, "Crypto & Zlib 异常", error.localizedDescription)
        }

        // 2. AudioContainer & ZIP & PluginManifest
        do {
            check(AudioContainer.sniff(Data("fLaC0000".utf8)) == "flac", "AudioContainer FLAC")
            check(AudioContainer.sniff(Data("OggS0000".utf8)) == "ogg", "AudioContainer OGG")
            check(AudioContainer.sniff(Data([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x41, 0x56, 0x45])) == "wav", "AudioContainer WAV")
            check(AudioContainer.sniff(Data([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70])) == "m4a", "AudioContainer M4A")
            check(AudioContainer.sniff(Data([0xFF, 0xFB, 0x90, 0x64])) == "mp3", "AudioContainer MP3")

            let manifestJson = """
            {
              "id": "demo.mune",
              "name": { "zh-Hans": "示例插件" },
              "version": "1.2.3",
              "main": "main.js",
              "hosts": ["api.example.com"],
              "sources": [{ "id": "demo", "name": "演示源", "requires": [] }]
            }
            """
            let zip = MiniZipReader.makeStoredZip([
                "plugin.json": Data(manifestJson.utf8),
                "main.js": Data("console.log('ok');".utf8),
                "locales/zh-Hans.json": Data("{\"hello\":\"你好\"}".utf8)
            ])
            let unpacked = try PluginManifestValidator.unpackCodaPlugin(zip)
            check(unpacked.manifest.id == "demo.mune", "MiniZipReader 解包 ID")
            check(unpacked.manifest.name == "示例插件", "MiniZipReader 本地化名称")
            check(PluginManifestValidator.manifestAllowsHost(unpacked.manifest, host: "api.example.com"), "Host 白名单允许")
            check(!PluginManifestValidator.manifestAllowsHost(unpacked.manifest, host: "evil.com"), "Host 白名单拦截")
        } catch {
            check(false, "ZIP / Manifest 异常", error.localizedDescription)
        }

        // 3. LyricDecryption (KRC & LRCX)
        do {
            let plain = "[0,1000]<0,500,0>你<500,500,0>好"
            let comp = try HostCrypto.deflate(Data(plain.utf8), format: "zlib")
            let krcKey: [UInt8] = [0x40, 0x47, 0x61, 0x77, 0x5E, 0x32, 0x74, 0x47, 0x51, 0x36, 0x31, 0x2D, 0xCE, 0xD2, 0x6E, 0x69]
            var payload = Data([0x6B, 0x72, 0x63, 0x31])
            for (i, b) in comp.enumerated() { payload.append(b ^ krcKey[i % krcKey.count]) }
            let decoded = LyricDecryption.decryptKrc(HostCrypto.encodeBase64(payload))
            check(decoded == plain, "KRC 解密")

            let lrcx = "[kuwo:13]\n[00:01.00]<200,0>你<600,200>好"
            let parsed = LyricDecryption.parseLrcx(lrcx)
            check(parsed.lrc.contains("你好"), "LRCX 解析")
        } catch {
            check(false, "LyricDecryption 异常", error.localizedDescription)
        }

        // 4. JSC Sandbox 端到端真跑 plugin_preload.js 与 lx_preload.js
        let host = JSCSandboxHost(bundle: .main)
        let sandboxDir = FileManager.default.currentDirectoryPath + "/Mune/Resources/Sandbox"
        host.polyfillScript = (try? String(contentsOfFile: sandboxDir + "/jsc_polyfills.js", encoding: .utf8)) ?? ""
        host.pluginPreloadScript = (try? String(contentsOfFile: sandboxDir + "/plugin_preload.js", encoding: .utf8)) ?? ""
        host.lxPreloadScript = (try? String(contentsOfFile: sandboxDir + "/lx_preload.js", encoding: .utf8)) ?? ""
        check(!host.polyfillScript.isEmpty && !host.pluginPreloadScript.isEmpty && !host.lxPreloadScript.isEmpty, "加载 3 个沙箱 JS 文件")

        do {
            let lxCode = """
            /**
             * @name MuneTestLX
             * @version 1.0.0
             * @author moiran1
             */
            const { EVENT_NAMES, on, send } = globalThis.lx;
            on(EVENT_NAMES.request, async ({ source, action, info }) => {
              if (action === 'musicUrl') {
                return 'https://example.com/audio/' + info.musicInfo.songmid + '.mp3';
              }
              throw new Error('unsupported');
            });
            send(EVENT_NAMES.inited, {
              status: true,
              sources: {
                wy: { name: '网易云', type: 'music', actions: ['musicUrl'], qualitys: ['128k', 'flac'] }
              }
            });
            """
            let rt = LxRuntime(id: "test_lx", code: lxCode, sandboxHost: host)
            defer { rt.dispose() }
            try await rt.initialize(timeoutSec: 5)
            check(rt.isReady && rt.supportsPlatform("wy"), "LxRuntime 在 JSC 初始化成功")
            let url = try await rt.getMusicUrl(lxPlatform: "wy", quality: "flac", songId: "12345", title: "测试曲", artist: "無然", timeoutSec: 5)
            check(url == "https://example.com/audio/12345.mp3", "LxRuntime musicUrl 端到端返回")
        } catch {
            check(false, "LxRuntime JSC 测试异常", error.localizedDescription)
        }

        do {
            let manifest = PluginManifest(
                id: "test.mune.plugin",
                name: "测试插件",
                version: "1.0.0",
                sources: [PluginSourceDecl(id: "demo", name: "演示平台", requires: ["search@1"])]
            )
            let script = """
            module.exports = {
              activate(coda) {
                coda.sources.register({
                  id: 'demo',
                  capabilities: {
                    'search@1': {
                      searchSongs(keyword, limit) {
                        const digest = coda.crypto.md5(keyword, 'hex');
                        return [{ id: String(digest).slice(0, 8), provider: 'demo', title: 'Song-' + keyword, artists: [{ name: '無然' }] }];
                      }
                    }
                  }
                });
              }
            };
            """
            let rt = PluginRuntime(manifest: manifest, scriptSource: script, sandboxHost: host)
            defer { rt.dispose() }
            try await rt.activate(timeoutSec: 5)
            check(rt.isActive && rt.listSourceIds().contains("demo"), "PluginRuntime 在 JSC 激活成功")
            let raw = try await rt.invokeMember(sourceId: "demo", capability: "search@1", member: "searchSongs", args: ["mune", 10], timeoutSec: 5)
            check(raw.contains("Song-mune"), "PluginRuntime invokeMember 端到端返回")
        } catch {
            check(false, "PluginRuntime JSC 测试异常", error.localizedDescription)
        }

        // 5. Lyric Parser & Clock
        let lrcData = LyricsData(
            lrc: "[00:01.00]Hello world\n[00:05.00]Second line",
            tlyric: "[00:01.10]你好世界\n[00:05.00]..."
        )
        let lines = LyricParser.parseLyricsData(lrcData)
        check(lines.count == 2 && lines[0].translation == "你好世界" && lines[1].translation == nil, "歌词解析/翻译对齐/占位过滤")

        var clock = LyricClock()
        clock.sync(positionMs: 10_000, isPlaying: true, isBuffering: false, speed: 1.0, nowMs: 1000)
        check(clock.interpolatedPositionMs(nowMs: 1500) == 10_500, "歌词时钟正常外推")
        clock.sync(positionMs: 10_500, isPlaying: true, isBuffering: true, speed: 1.0, nowMs: 1500)
        check(clock.interpolatedPositionMs(nowMs: 2500) == 10_500, "歌词时钟缓冲期暂停外推")
        check(LyricParser.isLikelyChineseText("山河无恙，人间皆安"), "中文歌词识别")
        check(!LyricParser.isLikelyChineseText("これは日本語の歌詞です"), "日文歌词识别")

        // 6. Layout, Recommender, ShareLink, Brand, Stats
        let wideTop = NavShellLayout.compute(width: 1024, layoutPref: .floatingDock, atTopLevel: true, hasCurrentSong: true)
        let wideDetail = NavShellLayout.compute(width: 1024, layoutPref: .floatingDock, atTopLevel: false, hasCurrentSong: true)
        let portraitTop = NavShellLayout.compute(width: 390, layoutPref: .floatingDock, atTopLevel: true, hasCurrentSong: true)
        check(wideTop.useFloatingDock && wideTop.showNavCapsule && wideTop.miniPlayerWidth == 420, "宽屏双胶囊布局")
        check(!wideDetail.showNavCapsule, "宽屏详情页收起导航胶囊")
        check(portraitTop.showBottomBar && portraitTop.miniPlayerBottomOffset >= NavShellLayout.bottomBarHeight, "竖屏底栏零重叠避让")

        let s1 = Song(id: "1", provider: "netease", title: "夜曲", artists: [ArtistCredit(name: "周杰伦")])
        let s2 = Song(id: "2", provider: "qq", title: "夜曲 (Remastered)", artists: [ArtistCredit(name: "周杰伦")])
        let s3 = Song(id: "3", provider: "qq", title: "兰亭序", artists: [ArtistCredit(name: "周杰伦")])
        let s4 = Song(id: "4", provider: "kugou", title: "七里香", artists: [ArtistCredit(name: "周杰伦")])
        let disliked = [DislikedSongEntry(key: s4.stableKey, signature: LocalTasteRecommender.songSignature(s4), title: s4.title)]
        let ranked = LocalTasteRecommender.filterAndRank(candidates: [s1, s2, s3, s4], dedupSignatures: [LocalTasteRecommender.songSignature(s1)], disliked: disliked)
        check(ranked.map(\.title) == ["兰亭序"], "端侧推荐跨平台去重与屏蔽")

        check(ShareLinkParser.parse("https://music.163.com/playlist?id=123456") == .playlist(provider: "netease", id: "123456"), "分享链接解析")
        check(PlatformBrandHelper.displayName(for: "netease") == "网易云音乐", "平台中文名")
        check(PlatformBrandHelper.toLxPlatform("qq") == "tx", "洛雪平台映射")
        check(AppPreferences.normalizeNavOrder([.stats, .home, .home]).count == NavTabId.defaultOrder.count, "导航顺序归一化")

        let suite = UserDefaults(suiteName: "com.moiran.mune.cli.stats.\(UUID().uuidString)")!
        let stats = ListeningStatsStore(prefs: AppPreferences(defaults: suite))
        stats.recordListen(song: Song(id: "s1", provider: "netease", title: "青花瓷", artists: [ArtistCredit(name: "周杰伦")], album: AlbumRef(name: "我很忙")), durationMs: 120_000, countAsPlay: true)
        check(stats.snapshot.totalPlays == 1 && stats.topArtists.first?.name == "周杰伦", "听歌统计聚合")

        let matchA = Song(id: "1", provider: "netease", title: "晴天 (Live)", artists: [ArtistCredit(name: "周杰伦")], durationMs: 269_000)
        let matchB = Song(id: "2", provider: "qq", title: "晴天", artists: [ArtistCredit(name: "周杰伦")], durationMs: 270_000)
        check(SourceSwitcher.scoreMatch(original: matchA, candidate: matchB) >= 90, "换源匹配打分")

        // 7. v0.2.0 新增能力测试：更新检查、进度条数学、缓存统计、口味预设与平台歌单、BOM 剥离
        check(PluginUpdateChecker.parseSemanticVersion("v1.2.3-beta+1") == [1, 2, 3], "SemVer 解析带前缀/预发布标签")
        check(PluginUpdateChecker.parseSemanticVersion("1.2") == [1, 2], "SemVer 解析两位版本")
        check(PluginUpdateChecker.isNewerVersion(current: "1.2", candidate: "1.2.1"), "SemVer 新版本比较")
        check(!PluginUpdateChecker.isNewerVersion(current: "1.2.0", candidate: "v1.2"), "SemVer 同版本比较")
        let installedRec = InstalledPluginRecord(
            manifest: PluginManifest(id: "demo.pkg", name: "演示插件", version: "1.0.0"),
            scriptPath: "/tmp/demo/main.js",
            enabled: true
        )
        let catalog: [String: [PluginSourceIndexItem]] = [
            "https://src1.example/index.json": [
                PluginSourceIndexItem(id: "demo.pkg", name: "演示插件", version: "1.1.0", url: "https://src1.example/110.codaplugin", description: "s1")
            ],
            "https://src2.example/index.json": [
                PluginSourceIndexItem(id: "demo.pkg", name: "演示插件", version: "1.3.0", url: "https://src2.example/130.codaplugin", description: "s2")
            ]
        ]
        let foundUpdates = PluginUpdateChecker.computePluginUpdates(installed: [installedRec], catalogBySource: catalog)
        check(foundUpdates.count == 1 && foundUpdates[0].latestVersion == "1.3.0", "PluginUpdateChecker 多源选最高版本")

        check(PlaybackSliderMath.msForLocation(x: -10, width: 200, durationMs: 100_000) == 0, "进度条左边界钳制")
        check(PlaybackSliderMath.msForLocation(x: 50, width: 200, durationMs: 100_000) == 25_000, "进度条点击位置换算")
        check(PlaybackSliderMath.msForLocation(x: 260, width: 200, durationMs: 100_000) == 100_000, "进度条右边界钳制")
        check(PlaybackSliderMath.msForLocation(x: 50, width: 200, durationMs: 0) == 0, "进度条零时长保护")
        check(abs(PlaybackSliderMath.fraction(positionMs: 30_000, durationMs: 120_000) - 0.25) < 0.0001, "进度条比例计算")

        do {
            let tmpBase = FileManager.default.temporaryDirectory.appendingPathComponent("mune-cache-test-\(UUID().uuidString)", isDirectory: true)
            let tmpCache = tmpBase.appendingPathComponent("cache", isDirectory: true)
            let tmpDl = tmpBase.appendingPathComponent("dl", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tmpBase) }
            let cm = AudioCacheManager(customCacheDir: tmpCache, customDownloadsDir: tmpDl)
            let audioBytes = Data("ID3".utf8) + Data(repeating: 0x01, count: 2048)
            _ = try cm.saveCachedAudio(audioBytes, forKey: "track_abc", suggestedExt: "mp3")
            check(cm.cachedFileCount() == 1 && cm.totalCacheBytes() == Int64(audioBytes.count), "AudioCacheManager 写入与统计")
            cm.clearCache()
            check(cm.cachedFileCount() == 0 && cm.totalCacheBytes() == 0, "AudioCacheManager 清理归零")
        } catch {
            check(false, "AudioCacheManager 测试异常", error.localizedDescription)
        }

        let localCfg = LocalTasteRecommender.config(for: .local)
        let hybridCfg = LocalTasteRecommender.config(for: .hybrid)
        check(LocalTasteRecommender.inferPreset(from: localCfg) == .local && LocalTasteRecommender.inferPreset(from: hybridCfg) == .hybrid, "口味预设推断")
        let toggled1 = LocalTasteRecommender.toggleSelection(currentMode: "all", currentIds: [], allIds: ["a", "b"], togglingId: "a", enabled: false)
        check(toggled1.mode == "selected" && toggled1.ids == ["b"], "歌单勾选 all->selected")
        let toggled2 = LocalTasteRecommender.toggleSelection(currentMode: "selected", currentIds: ["b"], allIds: ["a", "b"], togglingId: "b", enabled: false)
        check(toggled2.mode == "none" && toggled2.ids.isEmpty, "歌单勾选 selected->none")
        let toggled3 = LocalTasteRecommender.toggleSelection(currentMode: "selected", currentIds: ["b"], allIds: ["a", "b"], togglingId: "a", enabled: true)
        check(toggled3.mode == "all" && toggled3.ids.isEmpty, "歌单勾选 selected->all")

        var platCfg = LocalTasteRecommender.config(for: .platform)
        platCfg.platformPlaylistSeedMode = "selected"
        platCfg.selectedPlatformSeedPlaylistKeys = ["netease:pl1"]
        platCfg.platformPlaylistDedupMode = "selected"
        platCfg.selectedPlatformDedupPlaylistKeys = ["netease:pl2"]
        let plTrack1 = Song(id: "p1", provider: "netease", title: "稻香", artists: [ArtistCredit(name: "周杰伦")])
        let plTrack2 = Song(id: "p2", provider: "netease", title: "告白气球", artists: [ArtistCredit(name: "周杰伦")])
        let seeds = LocalTasteRecommender.buildSeedSongs(
            config: platCfg,
            likedSongs: [],
            localPlaylists: [],
            platformLikedSongs: [],
            platformPlaylists: ["netease:pl1": [plTrack1], "netease:pl2": [plTrack2]]
        )
        let dedups = LocalTasteRecommender.buildDedupSignatures(
            config: platCfg,
            likedSongs: [],
            localPlaylists: [],
            platformLikedSongs: [],
            platformPlaylists: ["netease:pl1": [plTrack1], "netease:pl2": [plTrack2]]
        )
        check(seeds.map(\.id) == ["p1"] && dedups.contains(LocalTasteRecommender.songSignature(plTrack2)) && !dedups.contains(LocalTasteRecommender.songSignature(plTrack1)), "平台歌单种子与去重分离")
        let summaryText = LocalTasteRecommender.formatSummary(config: platCfg, localPlaylistCount: 1, platformPlaylistCount: 2, recallPlatformCount: 3)
        check(summaryText.contains("平台红心") && summaryText.contains("1个平台歌单"), "口味筛选摘要格式化")

        check(PluginManager.stripBom("\u{FEFF}/** @name BOMTest */") == "/** @name BOMTest */", "PluginManager UTF-8 BOM 剥离")

        print("=== 结果：\(passed) 通过，\(failed) 失败 ===")
        exit(failed == 0 ? 0 : 1)
    }
}
