import Carbon.HIToolbox
import XCTest
@testable import GoldenNotch

@MainActor
final class ClipboardPasteTests: XCTestCase {
    private func step(_ elapsed: TimeInterval, holding: Bool = false, inFront: Bool = true, modifiers: Bool = false) -> ClipboardPaster.Step {
        ClipboardPaster.step(elapsed: elapsed, holding: holding, inFront: inFront, modifiersDown: modifiers)
    }

    func testWaitsForTheKeyboard() {
        XCTAssertEqual(step(0), .wait, "the other app needs a moment first")
        XCTAssertEqual(step(0.1), .press)
        XCTAssertEqual(step(0.1, holding: true), .wait, "the notch still has the keyboard")
        XCTAssertEqual(step(0.1, inFront: false), .wait)
        XCTAssertEqual(step(0.1, modifiers: true), .wait, "Shift-click: Shift isn't let go yet")
    }

    func testGivesUpInsteadOfPastingIntoItself() {
        let late = ClipboardPaster.longestWait
        XCTAssertEqual(step(late, holding: true), .giveUp)
        XCTAssertEqual(step(late, inFront: false), .giveUp)
        XCTAssertEqual(step(late, modifiers: true), .press, "a key held on purpose doesn't lose the paste")
    }

    func testOneClickPastes() {
        XCTAssertEqual(ClipboardPanelState.clickAction([]), "paste")
        XCTAssertEqual(ClipboardPanelState.clickAction(.shift), "plain")
        XCTAssertEqual(ClipboardPanelState.clickAction(.command), "copy")
        XCTAssertEqual(ClipboardPanelState.clickAction([.command, .shift]), "copy")
        XCTAssertEqual(ClipboardPanelState.clickAction(.capsLock), "paste")
    }

    func testRestingPointerDoesNotSelect() {
        let state = ClipboardPanelState()
        state.reset()
        state.point(at: 4)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(state.selected, 0, "the window opened under the pointer")
        let here = NSEvent.mouseLocation
        state.point(at: 4, pointer: CGPoint(x: here.x + 20, y: here.y))
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(state.selected, 4)
    }

    func testNotchOnlyTakesTheKeyboardWhileOpen() {
        let panel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 32))
        XCTAssertFalse(panel.canBecomeKey)
        panel.takesKeyboard = true
        XCTAssertTrue(panel.canBecomeKey)
        panel.giveUpKeyboard()
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.isKeyWindow)
    }

    func testPasteKeyFollowsTheLayout() throws {
        func layout(_ id: String) -> Data? {
            let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
            guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource], let source = list.first,
                  let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
            return Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        }
        let us = try XCTUnwrap(layout("com.apple.keylayout.US"))
        XCTAssertEqual(ClipboardPaster.keyCode(typing: "v", in: us), CGKeyCode(kVK_ANSI_V))
        let dvorak = try XCTUnwrap(layout("com.apple.keylayout.Dvorak"))
        XCTAssertEqual(ClipboardPaster.keyCode(typing: "v", in: dvorak), CGKeyCode(kVK_ANSI_Period))
        let qwertyCommand = try XCTUnwrap(layout("com.apple.keylayout.DVORAK-QWERTYCMD"))
        XCTAssertEqual(ClipboardPaster.keyCode(typing: "v", in: qwertyCommand), CGKeyCode(kVK_ANSI_V))
    }

    func testFormattingIsKeptWithinReason() throws {
        XCTAssertNil(ClipboardHistory.Rich(rtf: nil, html: nil))
        XCTAssertNil(ClipboardHistory.Rich(rtf: Data(), html: Data(count: ClipboardHistory.Rich.limit + 1)))
        let rich = try XCTUnwrap(ClipboardHistory.Rich(rtf: nil, html: Data("<b>hi</b>".utf8)))
        XCTAssertEqual(try PropertyListDecoder().decode(ClipboardHistory.Rich.self, from: PropertyListEncoder().encode(rich)), rich)
    }

    func testCopyKeepsFormattingUnlessPlain() throws {
        SnapshotMode.isActive = true
        defer { SnapshotMode.isActive = false }
        let clipboard = ClipboardHistory()
        var entry = ClipboardHistory.Entry(text: "hi", date: Date(), sourceApp: nil)
        entry.rich = ClipboardHistory.Rich(rtf: nil, html: Data("<b>hi</b>".utf8))
        clipboard.preview([entry])
        let board = NSPasteboard.general
        clipboard.copy(entry)
        XCTAssertEqual(board.string(forType: .string), "hi")
        XCTAssertEqual(board.data(forType: .html), Data("<b>hi</b>".utf8))
        clipboard.copy(entry, plainText: true)
        XCTAssertEqual(board.string(forType: .string), "hi")
        XCTAssertNil(board.data(forType: .html))
    }

    func testRowTextIsShort() {
        let entry = ClipboardHistory.Entry(text: "\n\n  first line\nsecond" + String(repeating: " more", count: 5_000), date: Date(), sourceApp: nil)
        XCTAssertTrue(entry.preview.hasPrefix("first line second more"))
        XCTAssertLessThanOrEqual(entry.preview.count, 400)
        XCTAssertNotNil(ClipboardHistory.score(entry.searchText, "second"))
    }
}

/// Pastes into a real TextEdit window, the way a person would. Needs a Mac that lets the test press keys
/// (Accessibility) and it takes over the pointer and keyboard, so it runs only with GOLDENNOTCH_E2E=1.
@MainActor
final class PasteEndToEndTests: XCTestCase {
    private var textEdit: NSRunningApplication?

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GOLDENNOTCH_E2E"] == "1", "set GOLDENNOTCH_E2E=1 to run")
        try XCTSkipUnless(AXIsProcessTrusted(), "this process isn't allowed to press keys")
        // Sample data only: nothing is read from or written to the real clipboard history.
        SnapshotMode.isActive = true
        UserDefaults.standard.setVolatileDomain([Prefs.Key.clipboardEnabled: true], forName: UserDefaults.argumentDomain)
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        try openTextEdit()
    }

    override func tearDown() async throws {
        textEdit?.forceTerminate()
        spin(0.5)
        SnapshotMode.isActive = false
    }

    /// Runs the app's event loop, which XCTest doesn't do by itself.
    private func spin(_ seconds: TimeInterval, until done: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() {
            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) {
                if [.leftMouseDown, .leftMouseUp].contains(event.type) {
                    seen.append("\(event.type == .leftMouseDown ? "down" : "up") at \(event.locationInWindow) clicks \(event.clickCount) in \(event.window.map { String(describing: type(of: $0)) } ?? "no window")")
                }
                NSApp.sendEvent(event)
            }
        }
    }

    /// The clicks this process received, for the message when a test fails.
    private var seen: [String] = []

    /// A picture of the whole screen, kept with the run's other pictures (see the Build workflow).
    private func keepPicture(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["GOLDENNOTCH_PICTURES"] else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "\(folder)/\(name).png"]
        try? task.run()
        task.waitUntilExit()
    }

    private func openTextEdit() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("paste-\(UUID().uuidString).txt")
        try Data().write(to: file)
        let app = try XCTUnwrap(NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit"))
        NSWorkspace.shared.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        spin(20) { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.TextEdit" && self.typed != nil }
        textEdit = NSWorkspace.shared.frontmostApplication
        XCTAssertEqual(textEdit?.bundleIdentifier, "com.apple.TextEdit")
        XCTAssertEqual(typed, "")
    }

    /// What's in TextEdit's text area.
    private var typed: String? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXValueAttribute as CFString, &value)
        return value as? String
    }

    private func click(at point: CGPoint) {
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            // One click, as a mouse reports it. Without this the event says "zero clicks".
            if type != .mouseMoved { event?.setIntegerValueField(.mouseEventClickState, value: 1) }
            event?.post(tap: .cghidEventTap)
            spin(0.08)
        }
    }

    /// The bug: a panel that took a click keeps the keyboard, and Command-V goes to it.
    func testKeysMissTheAppWhileTheNotchHasTheKeyboard() {
        let panel = NotchPanel(contentRect: NSRect(x: 300, y: 300, width: 200, height: 60))
        panel.takesKeyboard = true
        panel.orderFrontRegardless()
        panel.makeKey()
        spin(0.4)
        XCTAssertTrue(panel.isKeyWindow)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("lost", forType: .string)
        ClipboardPaster.pressCommandV()
        spin(1)
        XCTAssertEqual(typed, "", "Command-V went to the notch")

        panel.giveUpKeyboard()
        spin(0.4)
        XCTAssertFalse(panel.isKeyWindow)
        XCTAssertTrue(panel.isVisible)
        ClipboardPaster.pressCommandV()
        spin(3) { self.typed == "lost" }
        XCTAssertEqual(typed, "lost", "and reaches the app once the notch lets go")
        panel.orderOut(nil)
    }

    func testPasteFromTheOpenNotch() throws {
        let services = SnapshotRenderer.makeServices()
        let controller = NotchWindowController(services: services)
        controller.start()
        defer { controller.stop() }
        controller.showClipboard()
        spin(1)
        XCTAssertEqual(controller.panelWindow?.isKeyWindow, true)
        let entry = try XCTUnwrap(services.clipboard.entries.first { $0.sourceApp == "Messages" })
        ClipboardPaster.paste(entry, plain: false, clipboard: services.clipboard, model: controller.model)
        spin(4) { self.typed == entry.text }
        XCTAssertEqual(typed, entry.text)
        XCTAssertFalse(controller.model.isExpanded)
    }

    func testOneClickInTheClipboardWindow() throws {
        let services = SnapshotRenderer.makeServices()
        let window = ClipboardPanelController(clipboard: services.clipboard)
        window.show()
        spin(1)
        let panel = try XCTUnwrap(NSApp.windows.first { $0 is ClipboardFloatingPanel && $0.isVisible })
        // The first row, under the search bar and the "Pinned" heading.
        let top = (NSScreen.screens.first?.frame.height ?? 0) - panel.frame.maxY
        keepPicture("clipboard-window-before-click")
        click(at: CGPoint(x: panel.frame.minX + 150, y: top + 112))
        let expected = services.clipboard.ordered.first?.text
        spin(4) { self.typed == expected }
        keepPicture("clipboard-window-after-click")
        let story = "window \(panel.frame), screen \(NSScreen.screens.first?.frame ?? .zero), clicks seen: \(seen), paste \(ClipboardPaster.lastOutcome)"
        XCTAssertEqual(typed, expected, story)
        XCTAssertFalse(window.isShown, story)
    }

    /// TEMPORARY: when does Command-V reach the app after our window lets go of the keyboard?
    func testProbeFocusDelay() throws {
        var story: [String] = []
        for clicks in [false, true] {
            for delay in [0.0, 0.03, 0.06, 0.1, 0.2, 0.4, 0.8] {
                let panel = ClipboardFloatingPanel(contentRect: NSRect(x: 200, y: 250, width: 300, height: 200))
                panel.contentView = NSView()
                panel.makeKeyAndOrderFront(nil)
                spin(0.5)
                if clicks { click(at: CGPoint(x: 300, y: (NSScreen.screens.first?.frame.height ?? 0) - 300)) }
                let word = "w\(clicks ? 1 : 0)d\(Int(delay * 1000)) "
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(word, forType: .string)
                let system = AXUIElementCreateSystemWide()
                func focusedApp() -> String {
                    var value: CFTypeRef?
                    let status = AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &value)
                    guard status == .success, let value else { return "error \(status.rawValue)" }
                    var pid: pid_t = 0
                    AXUIElementGetPid(value as! AXUIElement, &pid)
                    return pid == getpid() ? "us" : (NSRunningApplication(processIdentifier: pid)?.localizedName ?? "\(pid)")
                }
                let before = focusedApp()
                panel.orderOut(nil)
                let after = focusedApp()
                spin(delay)
                let later = focusedApp()
                ClipboardPaster.pressCommandV()
                spin(1.5) { self.typed?.contains(word) == true }
                story.append("\(word)landed=\(typed?.contains(word) == true) focus \(before)/\(after)/\(later)")
            }
        }
        XCTFail(story.joined(separator: "; "))
    }
}
