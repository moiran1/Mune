import XCTest
@testable import Mune

final class AppLogicAndLayoutTests: XCTestCase {
    func testNavShellLayoutMetricsNoOverlap() {
        let wideTop = NavShellLayout.compute(width: 1024, layoutPref: .floatingDock, atTopLevel: true, hasCurrentSong: true)
        XCTAssertTrue(wideTop.isWideScreen)
        XCTAssertTrue(wideTop.useFloatingDock)
        XCTAssertTrue(wideTop.showNavCapsule)
        XCTAssertEqual(wideTop.miniPlayerWidth, 420)

        let wideDetail = NavShellLayout.compute(width: 1024, layoutPref: .floatingDock, atTopLevel: false, hasCurrentSong: true)
        XCTAssertFalse(wideDetail.showNavCapsule)

        let portraitTop = NavShellLayout.compute(width: 390, layoutPref: .floatingDock, atTopLevel: true, hasCurrentSong: true)
        XCTAssertFalse(portraitTop.isWideScreen)
        XCTAssertTrue(portraitTop.showBottomBar)
        XCTAssertGreaterThanOrEqual(portraitTop.miniPlayerBottomOffset, NavShellLayout.bottomBarHeight)

        let portraitDetail = NavShellLayout.compute(width: 390, layoutPref: .floatingDock, atTopLevel: false, hasCurrentSong: true)
        XCTAssertFalse(portraitDetail.showBottomBar)
        XCTAssertEqual(portraitDetail.miniPlayerBottomOffset, 16)
    }

    func testTasteRecommenderDedupAndDislike() {
        let s1 = Song(id: "1", provider: "netease", title: "夜曲", artists: [ArtistCredit(name: "周杰伦")])
        let s2 = Song(id: "2", provider: "qq", title: "夜曲 (Remastered)", artists: [ArtistCredit(name: "周杰伦")])
        let s3 = Song(id: "3", provider: "qq", title: "兰亭序", artists: [ArtistCredit(name: "周杰伦")])
        let s4 = Song(id: "4", provider: "kugou", title: "七里香", artists: [ArtistCredit(name: "周杰伦")])

        let disliked = [DislikedSongEntry(key: s4.stableKey, signature: LocalTasteRecommender.songSignature(s4), title: s4.title)]
        let dedup = Set([LocalTasteRecommender.songSignature(s1)])
        let result = LocalTasteRecommender.filterAndRank(candidates: [s1, s2, s3, s4], dedupSignatures: dedup, disliked: disliked)
        XCTAssertEqual(result.map(\.title), ["兰亭序"])
    }

    func testShareLinkParser() {
        XCTAssertEqual(ShareLinkParser.parse("https://music.163.com/playlist?id=123456"), .playlist(provider: "netease", id: "123456"))
        XCTAssertEqual(ShareLinkParser.parse("https://y.qq.com/n/ryqq/songDetail/001abc"), .song(provider: "qq", id: "001abc"))
        XCTAssertEqual(ShareLinkParser.parse("https://www.kuwo.cn/playlist_detail/987"), .playlist(provider: "kuwo", id: "987"))
        XCTAssertNil(ShareLinkParser.parse("普通搜索关键词"))
    }

    func testPlatformBrandHelper() {
        XCTAssertEqual(PlatformBrandHelper.displayName(for: "netease"), "网易云音乐")
        XCTAssertEqual(PlatformBrandHelper.toLxPlatform("qq"), "tx")
        XCTAssertEqual(PlatformBrandHelper.toLxPlatform("netease"), "wy")
    }

    func testNavTabOrderNormalization() {
        let normalized = AppPreferences.normalizeNavOrder([.stats, .home, .home])
        XCTAssertEqual(normalized.count, NavTabId.defaultOrder.count)
        XCTAssertEqual(normalized.first, .stats)
    }

    func testListeningStatsAggregation() {
        let suite = UserDefaults(suiteName: "com.moiran.mune.test.stats.\(UUID().uuidString)")!
        let prefs = AppPreferences(defaults: suite)
        let store = ListeningStatsStore(prefs: prefs)
        let song = Song(id: "s1", provider: "netease", title: "青花瓷", artists: [ArtistCredit(name: "周杰伦")], album: AlbumRef(name: "我很忙"))
        store.recordListen(song: song, durationMs: 120_000, countAsPlay: true)
        XCTAssertEqual(store.snapshot.totalPlays, 1)
        XCTAssertEqual(store.topSongs.first?.title, "青花瓷")
        XCTAssertEqual(store.topArtists.first?.name, "周杰伦")
        XCTAssertEqual(store.topAlbums.first?.name, "我很忙")
    }
}
