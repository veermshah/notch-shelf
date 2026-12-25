import AppKit
import SwiftUI
import XCTest
@testable import GoldenNotch

/// The clipboard window with a full history, really drawn: how long the app is busy each time you point at an
/// item, type a letter or copy something. A sixtieth of a second is 17 ms; more than about 50 ms can be felt.
@MainActor
final class ClipboardSpeedTests: XCTestCase {
    /// Something like a screenshot from a Retina display: hard to pack, big when unpacked.
    private static let screenshots: [Data] = (0..<6).compactMap { seed in
        let width = 2_880, height = 1_800
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        var state = UInt64(seed + 1) &* 0x9E37_79B9_7F4A_7C15
        for _ in 0..<9_000 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            context.setFillColor(red: CGFloat(state & 255) / 255, green: CGFloat(state >> 8 & 255) / 255, blue: CGFloat(state >> 16 & 255) / 255, alpha: 1)
            context.fill(CGRect(x: Int(state >> 24 & 4095) % width, y: Int(state >> 36 & 4095) % height, width: Int(state >> 48 & 127) + 4, height: Int(state >> 56 & 63) + 4))
        }
        return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    /// 400 copies: mostly short, some long, a few very long, and pictures every now and then.
    static func history() -> [ClipboardHistory.Entry] {
        let words = "open the settings and drag that slider to the right until everything on screen looks fine for you in the morning light".split(separator: " ")
        func text(_ index: Int, words count: Int) -> String {
            (0..<count).map { String(words[($0 * 7 + index * 3) % words.count]) + ($0 % 14 == 13 ? "\n" : "") }.joined(separator: " ")
        }
        let now = Date()
        return (0..<400).map { index in
            let date = now.addingTimeInterval(-Double(index) * 3_600)
            if index % 9 == 4 {
                var entry = ClipboardHistory.Entry(text: "Image, 1440 by 900", date: date, sourceApp: "Preview", kind: .image, imageData: screenshots[index % screenshots.count])
                entry.imageText = text(index, words: 60)
                return entry
            }
            if index == 11 { return ClipboardHistory.Entry(text: String(repeating: "{\"id\":\(index),\"name\":\"one endless line\"},", count: 4_000), date: date, sourceApp: "Safari") }
            if index % 50 == 11 { return ClipboardHistory.Entry(text: "\(index) " + text(index, words: 30_000), date: date, sourceApp: "Xcode") }
            if index % 10 == 7 { return ClipboardHistory.Entry(text: "\(index) " + text(index, words: 3_500), date: date, sourceApp: "Notes") }
            if index % 6 == 1 { return ClipboardHistory.Entry(text: "https://example.com/\(index)/page", date: date, sourceApp: "Safari") }
            return ClipboardHistory.Entry(text: "\(index) " + text(index, words: 25), date: date, sourceApp: "Mail")
        }
    }

    private func milliseconds(_ work: () -> Void) -> Double {
        let start = CACurrentMediaTime()
        work()
        return (CACurrentMediaTime() - start) * 1_000
    }

    private func report(_ name: String, _ times: [Double]) -> (typical: Double, worst: Double) {
        let sorted = times.sorted(), typical = sorted[sorted.count / 2], worst = sorted.last ?? 0
        print(String(format: "CLIPBOARD %@: typical %.1f ms, worst %.1f ms (%d times)", name.padding(toLength: 28, withPad: " ", startingAt: 0), typical, worst, times.count))
        return (typical, worst)
    }

    func testTheWindowKeepsUp() throws {
        // Off, the window only offers to turn it on.
        let defaults = UserDefaults.standard, key = Prefs.Key.clipboardEnabled, before = defaults.object(forKey: key)
        defaults.set(true, forKey: key)
        defer { defaults.set(before, forKey: key) }
        let clipboard = ClipboardHistory(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        clipboard.preview([ClipboardHistory.Entry(text: "hello", date: Date(), sourceApp: nil)])
        let state = ClipboardPanelState()
        let entries = Self.history()
        let view = ClipboardPanelView(clipboard: clipboard, state: state, actions: { _ in [] }, selectKind: { _ in }, startRecording: {}, stopRecording: {}, close: {})
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view)
        /// Everything the app does before it can answer again.
        func draw() {
            for _ in 0..<3 {
                // Not 0: only a loop that is about to rest draws what has changed.
                CFRunLoopRunInMode(.defaultMode, 0.001, false)
                host.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                CATransaction.flush()
            }
        }
        _ = report("the first window ever", [milliseconds {
            window.contentView = host
            window.orderFrontRegardless()
            draw()
        }])
        let opening = report("a full history", [milliseconds {
            clipboard.preview(entries)
            draw()
        }])
        let kinds: [(String, (ClipboardHistory.Entry) -> Bool)] = [
            ("a picture", { $0.kind == .image }), ("a very long text", { $0.text.count > 50_000 }), ("a long text", { (10_000..<50_000).contains($0.text.count) }),
            ("a short text", { $0.kind == .text && $0.text.count < 1_000 }),
        ]
        var slowest = 0.0
        for (name, isOne) in kinds {
            let places = entries.indices.filter { isOne(entries[$0]) }.prefix(6)
            slowest = max(slowest, report("pointing at " + name, places.map { index in milliseconds { state.selected = index; draw() } }).worst)
        }

        let pointing = report("pointing at an item", (0..<60).map { index in milliseconds { state.selected = index; draw() } })
        let again = report("pointing at it again", (0..<60).map { index in milliseconds { state.selected = index; draw() } })
        state.selected = 0
        draw()
        let typing = report("typing a letter", (1..."slider settings".count).map { count in
            milliseconds { state.query = String("slider settings".prefix(count)); draw() }
        })
        state.query = ""
        draw()
        let copying = report("a new copy arriving", (0..<10).map { index in
            milliseconds {
                clipboard.preview([ClipboardHistory.Entry(text: "new \(index)", date: Date(), sourceApp: "Mail")] + clipboard.entries)
                draw()
            }
        })
        window.orderOut(nil)
        window.contentView = nil
        print("CLIPBOARD window done")

        // The build machines are slower than any Mac this runs on, and share their processor.
        XCTAssertLessThan(opening.worst, 900)
        XCTAssertLessThan(slowest, 120)
        XCTAssertLessThan(pointing.typical, 40)
        XCTAssertLessThan(pointing.worst, 200)
        XCTAssertLessThan(again.typical, 30)
        XCTAssertLessThan(typing.typical, 60)
        XCTAssertLessThan(copying.typical, 60)
    }

    // MARK: What the speed must not change

    func testSearch() {
        let score = ClipboardHistory.score
        XCTAssertEqual(score("Open the Settings", "sett"), 1_000 - 9, "as typed, the earlier the better")
        XCTAssertGreaterThan(score("settings", "sett") ?? 0, score("Open the Settings", "sett") ?? 0)
        XCTAssertNotNil(score("GoldenNotch settings", "gnset"), "letters in order")
        XCTAssertNil(score("settings", "zebra"))
        XCTAssertEqual(score("anything", "  "), 0)
        XCTAssertNotNil(score("Café Ürün", "café ü"), "accents and capitals")
        XCTAssertGreaterThan(score("abcdef", "abc") ?? 0, score("a b c def", "abc") ?? 0, "side by side is better")
        let long = String(repeating: "lorem ipsum ", count: 1_500) + "needle"
        XCTAssertNotNil(score(long, "needle"), "the end of a long text is searched too")
        XCTAssertNil(score(long, "mzq"))
        XCTAssertNotNil(score("Re\u{301}sume\u{301}.pdf", "résumé"), "file names have their accents apart")
        XCTAssertNotNil(score("Re\u{301}sume\u{301}.pdf", "rsé"))
        XCTAssertNil(score("今天天气很好，我们去公园散步。", "中"), "a letter is found whole or not at all")
        XCTAssertNotNil(score("今天天气很好，我们去公园散步。", "公园"))
        XCTAssertNotNil(score("今天天气很好，我们去公园散步。", "今好散"))
    }

    func testTheSelectedItemStaysSelected() {
        let clipboard = ClipboardHistory(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let entries = (0..<5).map { ClipboardHistory.Entry(text: "\($0)", date: Date(), sourceApp: nil) }
        clipboard.preview(entries)
        let state = ClipboardPanelState()
        _ = state.filtered(clipboard)
        state.move(2)
        let new = ClipboardHistory.Entry(text: "new", date: Date(), sourceApp: nil)
        clipboard.preview([new] + entries)
        state.historyChanged(clipboard)
        XCTAssertEqual(state.selected, 3)
        XCTAssertEqual(state.selectedEntry(in: clipboard)?.text, "2")
        clipboard.preview(Array(entries.dropFirst()))
        state.historyChanged(clipboard)
        XCTAssertEqual(state.selectedEntry(in: clipboard)?.text, "2")
        state.selected = 0
        clipboard.preview([new] + entries)
        state.historyChanged(clipboard)
        XCTAssertEqual(state.selectedEntry(in: clipboard)?.text, "new", "nothing chosen yet: the newest")
    }

    func testFilesAndEndlessLines() {
        let files = ClipboardHistory.Entry(text: (0..<3_000).map { "/Users/me/Pictures/photo \($0).jpg" }.joined(separator: "\n"), date: Date(), sourceApp: nil, kind: .file)
        XCTAssertEqual(files.fileCount, 3_000)
        XCTAssertEqual(files.preview, "3000 files: photo 0.jpg, photo 1.jpg, photo 2.jpg")
        XCTAssertEqual(ClipboardHistory.Entry(text: "/tmp/a b.txt", date: Date(), sourceApp: nil, kind: .file).preview, "a b.txt")
        let endless = String(repeating: "{\"a\":1},", count: 20_000), book = String(repeating: "a line of a book\n", count: 10_000)
        XCTAssertEqual(ClipTextView.shown(endless).count, 12_001)
        XCTAssertEqual(ClipTextView.shown(book), book)
    }

    func testTheListIsWorkedOutAgainWhenItShouldBe() {
        let clipboard = ClipboardHistory(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var pinned = ClipboardHistory.Entry(text: "pinned apple", date: Date().addingTimeInterval(-90_000), sourceApp: nil)
        pinned.pinned = true
        let pear = ClipboardHistory.Entry(text: "pear", date: Date(), sourceApp: nil), link = ClipboardHistory.Entry(text: "https://apple.com", date: Date(), sourceApp: nil)
        clipboard.preview([pear, link, pinned])
        let filter = ClipFilter()
        XCTAssertEqual(filter.list(clipboard, query: "", kind: nil).map(\.text), ["pinned apple", "pear", "https://apple.com"])
        let version = filter.version
        XCTAssertEqual(filter.list(clipboard, query: " ", kind: nil).count, 3)
        XCTAssertEqual(filter.version, version, "nothing changed")
        XCTAssertEqual(filter.list(clipboard, query: "apple", kind: nil).map(\.text), ["pinned apple", "https://apple.com"])
        XCTAssertEqual(filter.list(clipboard, query: "apple", kind: .link).map(\.text), ["https://apple.com"])
        clipboard.preview([pear])
        XCTAssertEqual(filter.list(clipboard, query: "apple", kind: .link).count, 0)
        XCTAssertEqual(filter.list(clipboard, query: "pea", kind: nil).count, 1)
    }

    func testDays() throws {
        let calendar = Calendar.current
        let now = try XCTUnwrap(calendar.date(bySettingHour: 15, minute: 0, second: 0, of: Date()))
        func entry(_ hoursAgo: Double) -> ClipboardHistory.Entry { .init(text: "\(hoursAgo)", date: now.addingTimeInterval(-hoursAgo * 3_600), sourceApp: nil) }
        var pinned = entry(400)
        pinned.pinned = true
        let sections = ClipboardPanelState.sections(of: [pinned, entry(0), entry(14), entry(16), entry(38), entry(60), entry(24 * 12), entry(24 * 90)], isSearch: false, now: now)
        XCTAssertEqual(sections.map(\.title), ["Pinned", "Today", "Yesterday", "This Week", "This Month", "Older"])
        XCTAssertEqual(sections.map(\.items.count), [1, 2, 2, 1, 1, 1])
        XCTAssertEqual(sections.flatMap { $0.items.map(\.index) }, Array(0..<8))
    }

    /// Saved on the side, and all there the next time.
    func testSavesWithoutHoldingUpTheApp() throws {
        let defaults = UserDefaults.standard, key = Prefs.Key.clipboardEnabled, before = defaults.object(forKey: key)
        defaults.set(true, forKey: key)
        defer { defaults.set(before, forKey: key) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let clipboard = ClipboardHistory(folder: folder), entries = Self.history()
        clipboard.preview(entries)
        var longest = 0.0, last = CACurrentMediaTime()
        clipboard.togglePin(entries[3])
        let file = folder.appendingPathComponent("clipboard-history.json"), end = Date().addingTimeInterval(25)
        while Date() < end, !FileManager.default.fileExists(atPath: file.path) {
            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
            longest = max(longest, CACurrentMediaTime() - last)
            last = CACurrentMediaTime()
        }
        _ = report("busy while saving", [longest * 1_000])
        XCTAssertLessThan(longest, 0.15)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let again = ClipboardHistory(folder: folder)
        XCTAssertEqual(again.entries.count, entries.count)
        XCTAssertEqual(Set(again.entries.map(\.id)), Set(entries.map(\.id)))
        XCTAssertEqual(again.entries.filter(\.pinned).map(\.id), [entries[3].id])
        let picture = try XCTUnwrap(entries.first { $0.kind == .image })
        XCTAssertEqual(again.entries.first { $0.id == picture.id }?.imageData, picture.imageData)
    }

    func testCopiedPictures() throws {
        let png = Self.screenshots[0]
        XCTAssertEqual(ClipboardHistory.picture(from: png), png, "a PNG stays as it is")
        XCTAssertEqual(ClipboardHistory.pictureSize(png), NSSize(width: 2_880, height: 1_800))
        let tiff = try XCTUnwrap(NSBitmapImageRep(data: png)?.tiffRepresentation)
        XCTAssertFalse(ClipboardHistory.isPackedPicture(tiff))
        XCTAssertEqual(ClipboardHistory.pictureSize(tiff), NSSize(width: 2_880, height: 1_800))
        XCTAssertTrue(ClipboardHistory.isPackedPicture(try XCTUnwrap(ClipboardHistory.picture(from: tiff))), "anything else becomes one")
        XCTAssertNil(ClipboardHistory.picture(from: Data("no picture".utf8)))
        XCTAssertNil(ClipboardHistory.pictureSize(Data("no picture".utf8)))
    }
}
