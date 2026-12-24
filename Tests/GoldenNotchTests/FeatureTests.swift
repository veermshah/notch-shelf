import XCTest
@testable import GoldenNotch

/// The parts of the newer features that can be checked without a real keyboard, browser or music player.
final class FeatureTests: XCTestCase {
    // MARK: Volume and brightness

    func testMediaKeys() {
        // Volume up, pressed: key 0, state 0xA.
        XCTAssertEqual(MediaKey.Press(data1: 0x0000_0A00).map { [$0.key == .volumeUp, $0.isDown] }, [true, true])
        XCTAssertEqual(MediaKey.Press(data1: 0x0003_0B00).map { [$0.key == .brightnessDown, $0.isDown] }, [true, false])
        XCTAssertEqual(MediaKey.Press(data1: 0x0007_0A01)?.key, .mute, "a repeat still counts")
        XCTAssertNil(MediaKey.Press(data1: 0x0010_0A00), "play and pause isn't ours")
    }

    func testLevelsLandOnTheSameMarks() {
        XCTAssertEqual(MediaKey.step(from: 0.5, up: true, fine: false), 0.5625, accuracy: 1e-9)
        XCTAssertEqual(MediaKey.step(from: 0.5, up: false, fine: false), 0.4375, accuracy: 1e-9)
        XCTAssertEqual(MediaKey.step(from: 0.51, up: true, fine: false), 0.5625, accuracy: 1e-9, "goes to the next mark, not past it")
        XCTAssertEqual(MediaKey.step(from: 0.51, up: false, fine: false), 0.5, accuracy: 1e-9)
        XCTAssertEqual(MediaKey.step(from: 0.5, up: true, fine: true), 0.515625, accuracy: 1e-9)
        XCTAssertEqual(MediaKey.step(from: 0.99, up: true, fine: false), 1)
        XCTAssertEqual(MediaKey.step(from: 0, up: false, fine: false), 0)
        var level = 0.0
        for _ in 0..<16 { level = MediaKey.step(from: Double(Float(level)), up: true, fine: false) }
        XCTAssertEqual(level, 1, accuracy: 1e-6, "sixteen presses fill it, even after rounding to what the hardware keeps")
    }

    func testLevelActivities() {
        XCTAssertEqual(SystemHUD.activity(for: .volume(0.8, muted: true)).level, 0)
        XCTAssertEqual(SystemHUD.activity(for: .volume(0.8, muted: false)).symbol, "speaker.wave.3.fill")
        XCTAssertEqual(SystemHUD.activity(for: .brightness(0.3)).kind, .brightness)
    }

    // MARK: Lyrics

    func testReadsTimedLyrics() throws {
        let lyrics = try XCTUnwrap(SyncedLyrics(lrc: "[ar:Someone]\n[00:10.50]First\n[00:20.00][00:40.00]Chorus\n[00:30.00]\nnot timed"))
        XCTAssertEqual(lyrics.lines.map(\.text), ["First", "Chorus", "", "Chorus"])
        XCTAssertEqual(lyrics.lines.map(\.time), [10.5, 20, 30, 40])
        XCTAssertNil(lyrics.index(at: 3), "nobody is singing yet")
        XCTAssertEqual(lyrics.index(at: 10.5), 0)
        XCTAssertEqual(lyrics.index(at: 39.9), 2)
        XCTAssertEqual(lyrics.index(at: 500), 3)
        XCTAssertNil(SyncedLyrics(lrc: "Just words\nand more"))
        XCTAssertNil(SyncedLyrics(lrc: "[00:01.00]\n[00:02.00] "), "times without words")
    }

    func testLyricDetails() throws {
        XCTAssertEqual(SyncedLyrics.seconds("01:02.50"), 62.5)
        XCTAssertEqual(SyncedLyrics.seconds("01:02:50"), 62.5)
        XCTAssertNil(SyncedLyrics.seconds("ti:Song"))
        XCTAssertNil(SyncedLyrics.seconds("00:75.00"))
        XCTAssertEqual(SyncedLyrics(lrc: "[offset:500]\n[00:10.00]Early")?.lines.first?.time, 9.5)
        XCTAssertEqual(SyncedLyrics(lrc: "[00:10.00]<00:10.00> One <00:10.50> word")?.lines.first?.text, "One word")
    }

    func testLyricsRequests() throws {
        let song = LyricsService.Song(title: "C++ & Me", artist: "AC/DC", album: "", duration: 200.4)
        let url = try XCTUnwrap(LyricsService.exactURL(song)?.absoluteString)
        XCTAssertTrue(url.hasPrefix("https://lrclib.net/api/get?"))
        XCTAssertTrue(url.contains("C%2B%2B%20%26%20Me"), url)
        XCTAssertTrue(url.contains("duration=200"))
        XCTAssertFalse(url.contains("album_name"))
        XCTAssertTrue(LyricsService.userAgent.hasPrefix("GoldenNotch/"))
    }

    func testReadsPlayerTitles() {
        XCTAssertEqual(LyricsService.clean("Song (Official Video)"), "Song")
        XCTAssertEqual(LyricsService.clean("Song - 2011 Remaster"), "Song")
        XCTAssertEqual(LyricsService.clean("Song (Live)"), "Song (Live)")
        let video = LyricsService.guesses(title: "Band - Song [Lyrics]", artist: "BandVEVO", album: "", duration: 10)
        XCTAssertEqual(video.first?.title, "Song")
        XCTAssertEqual(video.first?.artist, "Band")
        XCTAssertTrue(LyricsService.guesses(title: "Meeting recording", artist: "", album: "", duration: 10).isEmpty, "not worth asking about")
    }

    func testPicksTheRightRecording() {
        let timed = "[00:01.00]Words"
        let list = [LyricsService.Found(duration: 300, syncedLyrics: timed, plainLyrics: "Words"),
                    LyricsService.Found(duration: 201, syncedLyrics: timed, plainLyrics: "Words")]
        XCTAssertEqual(LyricsService.best(list, duration: 200)?.duration, 201)
        let other = LyricsService.best([list[0]], duration: 200)
        XCTAssertNil(other?.syncedLyrics, "a different cut keeps the words but not the times")
        XCTAssertEqual(other?.plainLyrics, "Words")
        XCTAssertTrue(LyricsService.Found(plainLyrics: "Words", instrumental: true).result.isEmpty)
    }

    // MARK: Swipes

    private func swipe(_ steps: [(CGFloat, CGFloat)], reader: inout SwipeReader, at start: TimeInterval = 0) -> [SwipeReader.Direction] {
        steps.enumerated().compactMap { index, step in
            reader.add(x: step.0, y: step.1, began: index == 0, at: start + Double(index) * 0.01)
        }
    }

    func testSwipes() {
        var reader = SwipeReader()
        XCTAssertEqual(swipe(Array(repeating: (-8, 1), count: 20), reader: &reader), [.left], "one long swipe is one song, not five")
        XCTAssertEqual(swipe(Array(repeating: (8, 0), count: 5), reader: &reader, at: 1), [.right])
        XCTAssertEqual(swipe(Array(repeating: (0, 8), count: 5), reader: &reader, at: 2), [.down])
        XCTAssertEqual(swipe(Array(repeating: (6, 6), count: 20), reader: &reader, at: 3), [], "slanted")
        XCTAssertEqual(swipe([(5, 0), (5, 0)], reader: &reader, at: 4), [], "a nudge")
    }

    func testPauseStartsANewSwipe() {
        var reader = SwipeReader()
        XCTAssertNil(reader.add(x: 20, y: 0, began: false, at: 0))
        XCTAssertNil(reader.add(x: 20, y: 0, began: false, at: 1), "two nudges a second apart don't add up")
        XCTAssertEqual(reader.add(x: 20, y: 0, began: false, at: 1.05), .right)
    }

    // MARK: Downloads

    func testUnfinishedDownloads() {
        XCTAssertEqual(DownloadWatcher.finishedName("Film.mp4.crdownload"), "Film.mp4")
        XCTAssertEqual(DownloadWatcher.finishedName("Unconfirmed 81234.crdownload"), "Download")
        XCTAssertEqual(DownloadWatcher.finishedName("notes.txt"), "notes.txt")
        XCTAssertEqual(DownloadWatcher.finalNames("Film.mp4"), ["Film.mp4"])
        XCTAssertEqual(DownloadWatcher.finalNames("My.Film.Xy12AbCd.mp4"), ["My.Film.Xy12AbCd.mp4", "My.Film.mp4"], "Firefox")
    }

    func testOldLeftoversAreNotDownloads() {
        let now = Date()
        let partial = ["new.zip": now.addingTimeInterval(-5), "paused.zip": now.addingTimeInterval(-600), "unknown.zip": .distantPast]
        XCTAssertEqual(DownloadWatcher.growing(partial, now: now), ["new.zip"])
    }

    func testDownloadActivity() {
        XCTAssertNil(DownloadWatcher.activity(for: []))
        let one = DownloadWatcher.activity(for: [.init(name: "a", fraction: 0.426)])
        XCTAssertEqual(one?.text, "42%")
        let two = DownloadWatcher.activity(for: [.init(name: "a", fraction: 0.5), .init(name: "b", fraction: 1)])
        XCTAssertEqual(two?.level, 0.75)
        let unknown = DownloadWatcher.activity(for: [.init(name: "a", fraction: 0.5), .init(name: "b", fraction: nil)])
        XCTAssertNil(unknown?.level, "half known is not known")
        XCTAssertEqual(unknown?.text, "2 files")
    }

    func testRedrawsOnlyForWholePercents() {
        XCTAssertTrue(DownloadWatcher.isWorthShowing(from: 0.101, to: 0.112))
        XCTAssertFalse(DownloadWatcher.isWorthShowing(from: 0.101, to: 0.109))
    }

    // MARK: Status changes

    func testNetworkNews() {
        func news(_ a: (Bool, Bool), _ b: (Bool, Bool)) -> String? {
            SystemSignals.news(from: .init(online: a.0, vpn: a.1), to: .init(online: b.0, vpn: b.1))?.text
        }
        XCTAssertEqual(news((true, false), (false, false)), "Offline")
        XCTAssertEqual(news((true, true), (false, false)), "Offline", "not two messages")
        XCTAssertEqual(news((true, false), (true, true)), "VPN on")
        XCTAssertNil(news((true, true), (true, true)))
        XCTAssertTrue(SystemSignals.isVPNInterface("utun4"))
        XCTAssertFalse(SystemSignals.isVPNInterface("en0"))
        XCTAssertTrue(SystemSignals.canSeeRecording, "macOS still says when the screen is being captured")
        XCTAssertNotNil(SystemSignals.inputSourceName())
    }

    // MARK: Stopwatch and world clocks

    func testStopwatch() {
        let watch = Stopwatch()
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        watch.toggle(at: start)
        watch.lap(at: start.addingTimeInterval(10))
        watch.lap(at: start.addingTimeInterval(25))
        XCTAssertEqual(watch.laps, [10, 15])
        watch.toggle(at: start.addingTimeInterval(30))
        XCTAssertFalse(watch.isRunning)
        XCTAssertEqual(watch.elapsed(at: start.addingTimeInterval(500)), 30, accuracy: 1e-6, "time stands still while stopped")
        watch.toggle(at: start.addingTimeInterval(500))
        XCTAssertEqual(watch.elapsed(at: start.addingTimeInterval(505)), 35, accuracy: 1e-6)
        XCTAssertEqual(watch.currentLap(at: start.addingTimeInterval(505)), 10, accuracy: 1e-6)
        watch.reset()
        XCTAssertFalse(watch.isActive)
        XCTAssertEqual(Stopwatch.format(67.429), "1:07.42")
        XCTAssertEqual(Stopwatch.format(3727), "1:02:07")
    }

    func testWorldClock() throws {
        for id in WorldClock.choices { XCTAssertNotNil(TimeZone(identifier: id), id) }
        XCTAssertEqual(WorldClock.city("America/Argentina/Buenos_Aires"), "Buenos Aires")
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let kolkata = try XCTUnwrap(TimeZone(identifier: "Asia/Kolkata"))
        let noon = Date(timeIntervalSince1970: 1_750_000_000 - 1_750_000_000.truncatingRemainder(dividingBy: 86400) + 43200)
        XCTAssertEqual(WorldClock.difference(tokyo, from: utc, at: noon), "9 hours ahead")
        XCTAssertEqual(WorldClock.difference(tokyo, from: utc, at: noon.addingTimeInterval(6 * 3600)), "9 hours ahead, tomorrow")
        XCTAssertEqual(WorldClock.difference(utc, from: kolkata, at: noon), "5.5 hours behind")
        XCTAssertEqual(WorldClock.difference(utc, from: utc, at: noon), "Same time")
        XCTAssertTrue(WorldClock.isDay(utc, at: noon))
        XCTAssertFalse(WorldClock.isDay(tokyo, at: noon))
    }

    // MARK: Dragging a window to the notch

    func testTellsAMoveFromAResize() {
        let window = CGRect(x: 100, y: 100, width: 800, height: 600)
        XCTAssertTrue(SnapZones.isMove(from: window, to: window.offsetBy(dx: 30, dy: 0)))
        XCTAssertFalse(SnapZones.isMove(from: window, to: window), "selecting text, not dragging the window")
        XCTAssertFalse(SnapZones.isMove(from: window, to: CGRect(x: 130, y: 100, width: 770, height: 600)), "pulling its left edge")
    }

    func testFindsTheLayoutUnderThePointer() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        XCTAssertTrue(SnapZones.isNearNotch(CGPoint(x: 700, y: 975), screen: screen, top: 38))
        XCTAssertFalse(SnapZones.isNearNotch(CGPoint(x: 700, y: 800), screen: screen, top: 38))
        XCTAssertFalse(SnapZones.isNearNotch(CGPoint(x: 100, y: 975), screen: screen, top: 38))
        XCTAssertFalse(SnapZones.isNearNotch(CGPoint(x: 700, y: 946), screen: screen, top: 24), "the title bar of a window under a plain menu bar")
        XCTAssertTrue(SnapZones.isNearNotch(CGPoint(x: 700, y: 981), screen: screen, top: 0), "a menu bar that hides")
        let count = SnapZones.layouts.count
        let width = CGFloat(count) * SnapZones.tile.width + CGFloat(count - 1) * SnapZones.gap + SnapZones.padding * 2
        let row = CGRect(x: 400, y: 800, width: width, height: SnapZones.tile.height + SnapZones.padding * 2)
        for (index, layout) in SnapZones.layouts.enumerated() {
            let x = row.minX + SnapZones.padding + CGFloat(index) * (SnapZones.tile.width + SnapZones.gap) + SnapZones.tile.width / 2
            XCTAssertEqual(SnapZones.layout(at: CGPoint(x: x, y: row.midY), in: row), layout)
        }
        XCTAssertNil(SnapZones.layout(at: CGPoint(x: row.minX + SnapZones.padding + SnapZones.tile.width + SnapZones.gap / 2, y: row.midY), in: row), "between two")
        XCTAssertNil(SnapZones.layout(at: CGPoint(x: 10, y: 10), in: row))
    }

    // MARK: Settings

    func testDefaults() {
        // Anything that needs a permission or goes online waits for you to turn it on.
        XCTAssertFalse(Prefs.systemHUD || Prefs.onlineLyrics || Prefs.downloads || Prefs.lockScreenPlayer)
        XCTAssertEqual(Prefs.signals, [.focus, .recording, .inputSource])
    }
}
