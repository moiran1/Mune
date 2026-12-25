import XCTest
@testable import Mune

final class PlayerAndLyricTests: XCTestCase {
    func testLrcAndTranslationAlignment() {
        let data = LyricsData(
            lrc: "[00:01.00]Hello world\n[00:05.00]Second line",
            tlyric: "[00:01.10]你好世界\n[00:05.00]..."
        )
        let lines = LyricParser.parseLyricsData(data)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].translation, "你好世界")
        XCTAssertNil(lines[1].translation, "占位符译文应被过滤")
    }

    func testLyricClockStopsExtrapolatingWhenBuffering() {
        var clock = LyricClock()
        clock.sync(positionMs: 10_000, isPlaying: true, isBuffering: false, speed: 1.0, nowMs: 1000)
        XCTAssertEqual(clock.interpolatedPositionMs(nowMs: 1500), 10_500)

        clock.sync(positionMs: 10_500, isPlaying: true, isBuffering: true, speed: 1.0, nowMs: 1500)
        XCTAssertEqual(clock.interpolatedPositionMs(nowMs: 2500), 10_500, "缓冲期间不应外推时间")
    }

    func testLyricActiveLineBinarySearch() {
        let lines = [
            TimedLyricLine(startMs: 1000, text: "A"),
            TimedLyricLine(startMs: 3000, text: "B"),
            TimedLyricLine(startMs: 6000, text: "C")
        ]
        XCTAssertEqual(LyricClock.activeLineIndex(in: lines, positionMs: 500, scrollLeadMs: 0), -1)
        XCTAssertEqual(LyricClock.activeLineIndex(in: lines, positionMs: 2950, scrollLeadMs: 80), 1)
        XCTAssertEqual(LyricClock.activeLineIndex(in: lines, positionMs: 6100, scrollLeadMs: 80), 2)
    }

    func testChineseDetection() {
        XCTAssertTrue(LyricParser.isLikelyChineseText("山河无恙，人间皆安"))
        XCTAssertFalse(LyricParser.isLikelyChineseText("これは日本語の歌詞です"))
        XCTAssertFalse(LyricParser.isLikelyChineseText("Hello darkness my old friend"))
    }

    func testSourceMatchScore() {
        let a = Song(id: "1", provider: "netease", title: "晴天 (Live)", artists: [ArtistCredit(name: "周杰伦")], durationMs: 269_000)
        let b = Song(id: "2", provider: "qq", title: "晴天", artists: [ArtistCredit(name: "周杰伦")], durationMs: 270_000)
        let c = Song(id: "3", provider: "qq", title: "稻香", artists: [ArtistCredit(name: "周杰伦")], durationMs: 223_000)
        XCTAssertGreaterThanOrEqual(SourceSwitcher.scoreMatch(original: a, candidate: b), 90)
        XCTAssertEqual(SourceSwitcher.scoreMatch(original: a, candidate: c), 0)
    }
}
