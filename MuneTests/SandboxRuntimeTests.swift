import XCTest
@testable import Mune

final class SandboxRuntimeTests: XCTestCase {
    func testPreloadScriptsExistInBundle() {
        let host = JSCSandboxHost(bundle: Bundle(for: AppRuntime.self))
        XCTAssertFalse(host.polyfillScript.isEmpty, "缺少 jsc_polyfills.js")
        XCTAssertFalse(host.pluginPreloadScript.isEmpty, "缺少 plugin_preload.js")
        XCTAssertFalse(host.lxPreloadScript.isEmpty, "缺少 lx_preload.js")
    }

    func testLxRuntimeInitializesInJSC() async throws {
        let host = JSCSandboxHost(bundle: Bundle(for: AppRuntime.self))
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
        XCTAssertEqual(rt.metadata.name, "MuneTestLX")
        try await rt.initialize(timeoutSec: 5)
        XCTAssertTrue(rt.isReady)
        XCTAssertTrue(rt.supportsPlatform("wy"))
        let url = try await rt.getMusicUrl(lxPlatform: "wy", quality: "flac", songId: "12345", title: "测试曲", artist: "無然", timeoutSec: 5)
        XCTAssertEqual(url, "https://example.com/audio/12345.mp3")
    }

    func testPluginRuntimeActivatesInJSC() async throws {
        let host = JSCSandboxHost(bundle: Bundle(for: AppRuntime.self))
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
        XCTAssertTrue(rt.isActive)
        XCTAssertTrue(rt.listSourceIds().contains("demo"))
        let raw = try await rt.invokeMember(sourceId: "demo", capability: "search@1", member: "searchSongs", args: ["mune", 10], timeoutSec: 5)
        XCTAssertTrue(raw.contains("Song-mune"))
    }
}
