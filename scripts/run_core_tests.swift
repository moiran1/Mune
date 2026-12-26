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

        // 8. v0.3.0 新增能力测试：封面归一化、网易云 CDN 孪生容灾、试听/残缺校验、鸿蒙同款换源排序
        let wyRaw = "http://p2.music.126.net/abc/123.jpg?imageView&thumbnail=300y300"
        let wyFallbacks = ImageURLNormalizer.fallbackURLs(for: wyRaw, targetPixelSize: 500)
        check(wyFallbacks.count >= 3, "ImageURLNormalizer 网易云多候选回退")
        check(wyFallbacks[0].scheme == "https" && wyFallbacks[0].absoluteString.contains("param=500y500") && wyFallbacks[0].absoluteString.contains("thumbnail=300y300"), "ImageURLNormalizer 网易云 HTTPS 升级且保留 imageView 原参数不转义")
        check(ImageURLNormalizer.headers(for: wyFallbacks[0])["Referer"] == "https://music.163.com/", "ImageURLNormalizer 网易云防盗链 Referer")
        let qqRaw = "http://y.gtimg.cn/music/photo_new/T002M000001abc.jpg"
        let qqUrl = ImageURLNormalizer.primaryURL(for: qqRaw, targetPixelSize: 240)
        check(qqUrl?.absoluteString.contains("T002R300x300M000") == true && qqUrl?.absoluteString.contains("param=") == false, "ImageURLNormalizer QQ 固定 R 档位且不追加 param=")
        let kgRaw = "http://imge.kugou.com/stdmusic/{size}/20240101/test.jpg"
        check(ImageURLNormalizer.primaryURL(for: kgRaw, targetPixelSize: 400)?.absoluteString.contains("/stdmusic/400/") == true, "ImageURLNormalizer 酷狗 {size} 替换")
        check(ImageURLNormalizer.referer(forHost: "y.qq.com") == "https://y.qq.com/" && ImageURLNormalizer.referer(forHost: "imge.kugou.com") == "https://www.kugou.com/", "ImageURLNormalizer QQ/酷狗 Referer")

        NeteaseCDNHost.reset()
        let m7 = URL(string: "https://m7.music.126.net/2026/song.mp3")!
        let m7c = NeteaseCDNHost.alternate(for: m7)
        check(m7c?.host == "m7c.music.126.net", "NeteaseCDNHost m7 -> m7c")
        check(NeteaseCDNHost.alternate(for: m7c!)?.host == "m7.music.126.net", "NeteaseCDNHost m7c -> m7")
        check(NeteaseCDNHost.alternate(for: URL(string: "https://m801.music.126.net/test.flac")!)?.host == "m801c.music.126.net", "NeteaseCDNHost m801 -> m801c")
        check(NeteaseCDNHost.alternate(for: URL(string: "https://example.com/song.mp3")!) == nil, "NeteaseCDNHost 非网易域名忽略")
        let dnsErr = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost)
        check(NeteaseCDNHost.failover(from: m7, after: dnsErr, now: 100)?.host == "m7c.music.126.net", "NeteaseCDNHost DNS 不可达切换孪生")
        check(NeteaseCDNHost.preferred(for: m7, now: 120).host == "m7c.music.126.net", "NeteaseCDNHost TTL 内优先使用孪生域名")
        NeteaseCDNHost.markReachable(m7, now: 130)
        check(NeteaseCDNHost.preferred(for: m7, now: 140).host == "m7.music.126.net", "NeteaseCDNHost 恢复可达后切回原域名")
        NeteaseCDNHost.reset()

        check(AudioStreamValidator.evaluateMetadata(url: "https://example.com/a.mp3", isTrialFlag: true, durationMs: 240_000, bitrate: 320_000, sizeBytes: 5_000_000, expectedDurationMs: 240_000).isTrialOrIncomplete, "AudioStreamValidator 显式试听标记拦截")
        check(AudioStreamValidator.evaluateMetadata(url: "https://example.com/trial/a.mp3", isTrialFlag: false, durationMs: 240_000, bitrate: 320_000, sizeBytes: 5_000_000, expectedDurationMs: 240_000).isTrialOrIncomplete, "AudioStreamValidator 试听 URL 拦截")
        check(AudioStreamValidator.evaluateMetadata(url: "https://example.com/a.mp3", isTrialFlag: false, durationMs: 30_000, bitrate: 128_000, sizeBytes: 480_000, expectedDurationMs: 240_000).isTrialOrIncomplete, "AudioStreamValidator 30s 短时长试听拦截")
        check(AudioStreamValidator.evaluateMetadata(url: "https://example.com/a.mp3", isTrialFlag: false, durationMs: 240_000, bitrate: 64_000, sizeBytes: 1_900_000, expectedDurationMs: 240_000).isTrialOrIncomplete, "AudioStreamValidator 低码率拦截")
        check(AudioStreamValidator.evaluateMetadata(url: "https://example.com/a.mp3", isTrialFlag: false, durationMs: 240_000, bitrate: 320_000, sizeBytes: 250_000, expectedDurationMs: 240_000).isTrialOrIncomplete, "AudioStreamValidator 小文件拦截")
        check(!AudioStreamValidator.evaluateMetadata(url: "https://example.com/a.flac", isTrialFlag: false, durationMs: 240_000, bitrate: 900_000, sizeBytes: 25_000_000, expectedDurationMs: 240_000).isTrialOrIncomplete, "AudioStreamValidator 完整无损放行")
        check(AudioStreamValidator.evaluateActualDuration(actualDurationMs: 30_000, expectedDurationMs: 210_000), "AudioStreamValidator 运行时 30s 隐瞒试听拦截")
        check(!AudioStreamValidator.evaluateActualDuration(actualDurationMs: 205_000, expectedDurationMs: 210_000), "AudioStreamValidator 运行时完整时长放行")
        check(AudioStreamValidator.evaluateRemoteProbe(statusCode: 200, contentType: "text/html", totalBytes: 1024, expectedDurationMs: 200_000).isTrialOrIncomplete, "AudioStreamValidator HTML 错误页拒绝")
        check(AudioStreamValidator.evaluateRemoteProbe(statusCode: 403, contentType: "audio/mpeg", totalBytes: 5_000_000, expectedDurationMs: 200_000).isTrialOrIncomplete, "AudioStreamValidator HTTP 403 拒绝")
        check(AudioStreamValidator.qualityFallbackChainForLx(.lossless) == ["flac", "320k", "128k"], "AudioStreamValidator LX 音质降档链")
        check(AudioStreamValidator.isVersionMismatch(originalTitle: "晴天", candidateTitle: "晴天 (DJ版)"), "AudioStreamValidator DJ 版本防误配")
        check(!AudioStreamValidator.isVersionMismatch(originalTitle: "晴天 (Live)", candidateTitle: "晴天 (Live)"), "AudioStreamValidator 原曲自带 Live 不误杀")

        let origTrack = Song(id: "o1", provider: "netease", title: "晴天", artists: [ArtistCredit(name: "周杰伦")], durationMs: 269_000)
        let djTrack = Song(id: "d1", provider: "qq", title: "晴天 (DJ Remix)", artists: [ArtistCredit(name: "周杰伦")], durationMs: 269_000)
        let goodTrack = Song(id: "g1", provider: "qq", title: "晴天", artists: [ArtistCredit(name: "周杰伦")], durationMs: 269_500)
        check(SourceSwitcher.scoreCandidateMatch(reference: origTrack, candidate: goodTrack) > SourceSwitcher.scoreCandidateMatch(reference: origTrack, candidate: djTrack), "SourceSwitcher 正版高于 DJ 翻唱")
        check(SourceSwitcher.computeCandidateReadinessTier(kind: .platformSong, isCurrentPlaying: true, isFailed: false, isActive: true, hasAuth: true, loggedIn: true) == 3, "就绪度层级：当前播放=3")
        check(SourceSwitcher.computeCandidateReadinessTier(kind: .lxSource, isCurrentPlaying: false, isFailed: false, isActive: true, hasAuth: false, loggedIn: false) == 2, "就绪度层级：LX就绪=2")
        check(SourceSwitcher.computeCandidateReadinessTier(kind: .platformSong, isCurrentPlaying: false, isFailed: false, isActive: true, hasAuth: true, loggedIn: false) == 1, "就绪度层级：未登录=1")
        check(SourceSwitcher.computeCandidateReadinessTier(kind: .platformSong, isCurrentPlaying: true, isFailed: true, isActive: true, hasAuth: true, loggedIn: true) == 0, "就绪度层级：失败=0")
        check(SourceSwitcher.shouldPreservePositionOnSwitch(reference: origTrack, candidate: goodTrack), "切源同曲接续进度判定")
        let candA = AudioCandidate(id: "a", kind: .platformSong, sourceId: "qq", sourceLabel: "QQ", isLx: false, song: goodTrack, quality: .lossless, matchScore: 185, isCurrentPlaying: false, readinessTier: 1)
        let candB = AudioCandidate(id: "b", kind: .lxSource, sourceId: "lx1", sourceLabel: "LX", isLx: true, song: origTrack, quality: .lossless, matchScore: 138, isCurrentPlaying: false, readinessTier: 2)
        let smart = SourceSwitcher.buildSmartRecommendations(byPlatform: ["qq": [candA]], directCandidates: [candB], platformOrder: ["qq"])
        check(smart.map(\.id) == ["b", "a"], "SourceSwitcher 智能推荐按就绪度优先排序")

        // 9. v0.4.0 新增能力测试：TTML 逐字歌词解析、AMLL 映射、歌词降噪、FLAC 真音质头、新偏好持久化
        check(TTMLParser.parseTimeMs("01:02.350") == 62_350, "TTML 时间解析 MM:SS.mmm")
        check(TTMLParser.parseTimeMs("00:01:05.500") == 65_500, "TTML 时间解析 HH:MM:SS.mmm")
        check(TTMLParser.parseTimeMs("12.5s") == 12_500, "TTML 时间解析 秒后缀")
        check(TTMLParser.parseTimeMs("4500ms") == 4_500, "TTML 时间解析 毫秒后缀")
        let sampleTTML = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <body><div>
            <p begin="00:01.000" end="00:04.000" ttm:agent="v1">
              <span begin="00:01.000" end="00:02.000">Hel</span><span begin="00:02.000" end="00:03.000">lo</span>
              <span ttm:role="x-translation">你好</span>
              <span ttm:role="x-roman">ni hao</span>
            </p>
            <p begin="00:05.000" end="00:08.000" ttm:agent="v2">World</p>
          </div></body>
        </tt>
        """
        let ttmlLines = TTMLParser.parse(sampleTTML)
        check(ttmlLines.count == 2, "TTML 行数解析")
        check(ttmlLines.first?.words.count == 2 && ttmlLines.first?.text == "Hello", "TTML 逐字 span 解析")
        check(ttmlLines.first?.translation == "你好" && ttmlLines.first?.romanization == "ni hao", "TTML 译文与罗马音解析")
        check(ttmlLines.first?.isOppositeAgent == false && ttmlLines.last?.isOppositeAgent == true, "TTML 对唱声部识别")
        check(AMLLLyricsClient.folder(for: "netease") == "ncm-lyrics" && AMLLLyricsClient.folder(for: "qq") == "qq-lyrics" && AMLLLyricsClient.folder(for: "apple") == "am-lyrics", "AMLL 平台目录映射")
        check(LyricParser.isMetadataNoiseLine("作词：方文山") && LyricParser.isMetadataNoiseLine("Composer: Jay Chou") && !LyricParser.isMetadataNoiseLine("天青色等烟雨"), "歌词元数据噪音行识别")
        let noisyLines = [
            TimedLyricLine(startMs: 0, text: "作词：方文山"),
            TimedLyricLine(startMs: 1000, text: "作曲：周杰伦"),
            TimedLyricLine(startMs: 5000, text: "素胚勾勒出青花笔锋浓转淡"),
            TimedLyricLine(startMs: 9000, text: "瓶身描绘的牡丹一如你初妆"),
            TimedLyricLine(startMs: 13000, text: "冉冉檀香透过窗心事我了然")
        ]
        check(LyricParser.filterNoiseLines(noisyLines).count == 3, "歌词过滤作词作曲保留正文")

        func makeFlacHeader(sampleRate: Int, bitDepth: Int, channels: Int) -> Data {
            var bytes = [UInt8](repeating: 0, count: 42)
            bytes[0] = 0x66; bytes[1] = 0x4C; bytes[2] = 0x61; bytes[3] = 0x43 // fLaC
            bytes[4] = 0x00; bytes[5] = 0x00; bytes[6] = 0x00; bytes[7] = 34
            let packed = (UInt64(sampleRate) << 44) | (UInt64(channels - 1) << 41) | (UInt64(bitDepth - 1) << 36)
            for i in 0..<8 {
                bytes[18 + i] = UInt8((packed >> (56 - i * 8)) & 0xFF)
            }
            return Data(bytes)
        }
        let hiResFlac = AudioStreamValidator.parseFlacHeader(makeFlacHeader(sampleRate: 96_000, bitDepth: 24, channels: 2))
        let cdFlac = AudioStreamValidator.parseFlacHeader(makeFlacHeader(sampleRate: 44_100, bitDepth: 16, channels: 2))
        check(hiResFlac?.isHiRes == true && hiResFlac?.badgeText == "24bit/96kHz", "FLAC Hi-Res 头探测 24bit/96kHz")
        check(cdFlac?.isHiRes == false && cdFlac?.badgeText == "16bit/44.1kHz", "FLAC CD 头探测 16bit/44.1kHz")
        check(AudioStreamValidator.parseFlacHeader(Data([0x49, 0x44, 0x33])) == nil, "FLAC 非法头返回 nil")

        let prefSuite = UserDefaults(suiteName: "com.moiran.mune.cli.v040.\(UUID().uuidString)")!
        let prefV4 = AppPreferences(defaults: prefSuite)
        prefV4.matchOnlySourceIds = ["qq", "kuwo"]
        prefV4.crossfadeDurationSec = 3.0
        check(prefV4.matchOnlySourceIds == ["qq", "kuwo"] && prefV4.crossfadeDurationSec == 3.0, "v0.4.0 偏好 matchOnly/crossfade 持久化")

        // 10. v0.4.1 插件下载与索引兼容性测试
        check(
            PluginManifestValidator.resolveUrl("https://github.com/u/r/blob/main/plugins/index.json")
                == "https://raw.githubusercontent.com/u/r/main/plugins/index.json",
            "GitHub /blob/ 自动转为 raw"
        )
        check(
            PluginManifestValidator.resolveUrl("./netease.codaplugin", relativeTo: "https://example.com/repo/index.json")
                == "https://example.com/repo/netease.codaplugin",
            "插件相对路径补全"
        )
        check(
            PluginManifestValidator.lfsMediaUrl(for: "https://raw.githubusercontent.com/u/r/main/a.codaplugin")
                == "https://media.githubusercontent.com/media/u/r/main/a.codaplugin",
            "GitHub LFS 媒体地址生成"
        )
        check(
            PluginManifestValidator.jsdelivrMirrorUrl(for: "https://raw.githubusercontent.com/u/r/main/index.json")
                == "https://cdn.jsdelivr.net/gh/u/r@main/index.json",
            "jsDelivr 镜像地址生成"
        )
        let validZip = MiniZipReader.makeStoredZip(["plugin.json": Data("{\"id\":\"z\",\"name\":\"z\"}".utf8)])
        var prefixedZip = Data("PREFIX".utf8)
        prefixedZip.append(validZip)
        check(PluginManifestValidator.looksLikeZipArchive(validZip), "标准 ZIP 包识别")
        check(PluginManifestValidator.looksLikeZipArchive(prefixedZip), "带前置字节 ZIP 包 EOCD 识别")
        check(!PluginManifestValidator.looksLikeZipArchive(Data("<html>error</html>".utf8)), "HTML 错误页拒绝为 ZIP")
        let aliasIndexJson = """
        { "data": { "plugins": [ { "id": "p1", "name": "测试", "version": "1.0.0", "download_url": "./p1.codaplugin" } ] } }
        """
        let aliasItems = PluginManifestValidator.parsePluginIndex(aliasIndexJson, baseUrl: "https://example.com/dir/index.json")
        check(aliasItems.count == 1 && aliasItems[0].url == "https://example.com/dir/p1.codaplugin", "插件索引兼容 data.plugins + download_url + 相对路径")

        // 11. v0.4.2 新增能力测试：SourceHealthTracker 熔断/排序/失败记忆、WebSession finish 协议、QR 状态兼容、预加载偏好
        let tracker = SourceHealthTracker()
        tracker.recordFailure(sourceKey: "lx:bad", nowMs: 1_000)
        check(!tracker.isInCooldown(sourceKey: "lx:bad", nowMs: 1_500), "SourceHealthTracker 单次失败不熔断")
        tracker.recordFailure(sourceKey: "lx:bad", nowMs: 2_000)
        check(tracker.isInCooldown(sourceKey: "lx:bad", nowMs: 3_000), "SourceHealthTracker 连续两次失败触发 3 分钟熔断")
        check(!tracker.isInCooldown(sourceKey: "lx:bad", nowMs: 2_000 + SourceHealthTracker.cooldownDurationMs + 1), "SourceHealthTracker 冷却到期自动恢复")
        tracker.recordSuccess(sourceKey: "lx:fast", latencyMs: 180, nowMs: 3_000)
        tracker.recordSuccess(sourceKey: "lx:slow", latencyMs: 1_800, nowMs: 3_000)
        let rankedKeys = tracker.rankSources(["lx:bad", "lx:slow", "lx:fast"], nowMs: 3_500)
        check(rankedKeys == ["lx:fast", "lx:slow", "lx:bad"], "SourceHealthTracker 按健康度与低延迟排序且冷却置尾")
        tracker.recordSuccess(sourceKey: "lx:bad", latencyMs: 200, nowMs: 4_000)
        check(!tracker.isInCooldown(sourceKey: "lx:bad", nowMs: 4_100), "SourceHealthTracker 成功一次立即解除冷却")
        tracker.recordTrackFailure(songKey: "wy:99", sourceKey: "official:qq", nowMs: 10_000)
        check(tracker.hasRecentTrackFailure(songKey: "wy:99", sourceKey: "official:qq", nowMs: 20_000), "SourceHealthTracker 单曲失败记忆生效")
        check(!tracker.hasRecentTrackFailure(songKey: "wy:99", sourceKey: "official:qq", nowMs: 10_000 + SourceHealthTracker.trackFailureTtlMs + 1), "SourceHealthTracker 单曲失败记忆过期清理")

        let parsedWs = PluginRuntime.parseWebSessionOptions([
            "url": "https://music.163.com/login",
            "title": "网易云登录",
            "finish": [
                "cookie": ["MUSIC_U", "MUSIC_A"],
                "urlPrefix": "https://music.163.com/done",
                "button": "我已完成登录"
            ],
            "cookies": [["name": "os", "value": "ios", "domain": ".163.com"]]
        ], defaultTitle: "默认")
        check(parsedWs.finishCookies == ["MUSIC_U", "MUSIC_A"], "WebSession 解析嵌套 finish.cookie")
        check(parsedWs.finishUrlPrefixes == ["https://music.163.com/done"], "WebSession 解析嵌套 finish.urlPrefix")
        check(parsedWs.finishButton == "我已完成登录", "WebSession 解析嵌套 finish.button")
        check(parsedWs.initialCookies.count == 1 && parsedWs.initialCookies[0]["name"] == "os", "WebSession 解析初始 cookies")
        check(ScriptPlatform.isQrConfirmedStatus("confirmed") && ScriptPlatform.isQrConfirmedStatus("authorized") && ScriptPlatform.isQrConfirmedStatus("success") && !ScriptPlatform.isQrConfirmedStatus("scanned"), "QR 登录 confirmed/authorized/success 状态兼容")

        let preloadSuite = UserDefaults(suiteName: "com.moiran.mune.cli.v042.\(UUID().uuidString)")!
        let prefV42 = AppPreferences(defaults: preloadSuite)
        check(prefV42.preloadNextAudio == true, "preloadNextAudio 默认开启")
        prefV42.preloadNextAudio = false
        check(prefV42.preloadNextAudio == false, "preloadNextAudio 持久化关闭")

        // 12. v0.4.3 紧急修复与安全/歌词加固测试
        let v43Kbps320 = AudioStreamValidator.evaluateMetadata(
            url: "https://a.com/s.mp3", isTrialFlag: false, durationMs: 240_000, bitrate: 320, sizeBytes: 9_600_000, expectedDurationMs: 240_000
        )
        check(!v43Kbps320.isTrialOrIncomplete, "AudioStreamValidator 兼容 320kbps 单位不误杀")
        let v43Flac999 = AudioStreamValidator.evaluateMetadata(
            url: "https://a.com/s.flac", isTrialFlag: false, durationMs: 240_000, bitrate: 999, sizeBytes: 28_000_000, expectedDurationMs: 240_000
        )
        check(!v43Flac999.isTrialOrIncomplete, "AudioStreamValidator 兼容 999kbps 单位不误杀")
        let v43LowKbps = AudioStreamValidator.evaluateMetadata(
            url: "https://a.com/s.mp3", isTrialFlag: false, durationMs: 240_000, bitrate: 64, sizeBytes: 1_900_000, expectedDurationMs: 240_000
        )
        check(v43LowKbps.isTrialOrIncomplete && v43LowKbps.reason.contains("64kbps"), "AudioStreamValidator 正确拦截 64kbps")
        let v43SecDur = AudioStreamValidator.evaluateMetadata(
            url: "https://a.com/s.mp3", isTrialFlag: false, durationMs: 240, bitrate: 320, sizeBytes: 9_600_000, expectedDurationMs: 240_000
        )
        check(!v43SecDur.isTrialOrIncomplete, "AudioStreamValidator durationMs 秒数防御换算")

        check(PluginManifestValidator.isValidPluginId("com.example.netease_1"), "合法插件 id 放行")
        check(!PluginManifestValidator.isValidPluginId("../escape"), "路径穿越插件 id 拦截")
        check(!PluginManifestValidator.isValidPluginId(".."), "双点插件 id 拦截")
        check(!PluginManifestValidator.isValidPluginId("bad/id"), "含斜杠插件 id 拦截")

        var manyFiles: [String: Data] = [:]
        for idx in 0...MiniZipReader.maxEntries {
            manyFiles["f\(idx).txt"] = Data("x".utf8)
        }
        var zipTooManyRejected = false
        do {
            _ = try MiniZipReader.readAllEntries(MiniZipReader.makeStoredZip(manyFiles))
        } catch {
            zipTooManyRejected = true
        }
        check(zipTooManyRejected, "MiniZipReader 拦截超限条目数 (>200)")

        let v43Yrc = LyricParser.parseLyricsData(LyricsData(
            yrc: "[0,30000](0,500,0)你(500,15000,0)好\n[30000,2000](30000,500,0)再(30500,500,0)见"
        ))
        check(v43Yrc.count == 2 && v43Yrc[0].words.last?.durationMs == 6_000, "LyricParser 钳制异常超长单字时长至 6000ms")
        let v43Lrc = LyricParser.parseLyricsData(LyricsData(
            lrc: "[00:10.00]短句\n[00:45.00]尾奏前最后一句歌词用来验证软结束时间\n"
        ))
        check(v43Lrc.count == 2 && (v43Lrc[0].endMs - v43Lrc[0].startMs) <= 8_000 && (v43Lrc[1].endMs - v43Lrc[1].startMs) <= 8_000, "LyricParser 长间奏/尾奏软结束时间生效")

        prefV42.setLyricOffsetMs(1_200, for: "wy:123")
        check(prefV42.lyricOffsetMs(for: "wy:123") == 1_200 && prefV42.lyricOffsetMs(for: "wy:456") == 0, "按曲目独立持久化歌词偏移量")
        prefV42.setLyricOffsetMs(0, for: "wy:123")
        check(prefV42.lyricOffsetMs(for: "wy:123") == 0, "清除单曲歌词偏移量")

        print("=== 结果：\(passed) 通过，\(failed) 失败 ===")
        exit(failed == 0 ? 0 : 1)
    }
}
