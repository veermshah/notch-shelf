import XCTest
@testable import GoldenNotch

/// Buddy working the Mac: what it may do by itself, when it waits, and what it hears.
final class BuddyGuardTests: XCTestCase {
    private func ask(_ label: String, role: String = "AXButton") -> String? {
        ActionGuard.question(clicking: .init(role: role, label: label))?.verb
    }

    func testAsksBeforeWhatCannotBeUndone() {
        XCTAssertEqual(ask("Send"), "send")
        XCTAssertEqual(ask("Send Message"), "send")
        XCTAssertEqual(ask("Place your order"), "pay")
        XCTAssertEqual(ask("Buy Now"), "pay")
        XCTAssertEqual(ask("Move to Trash"), "delete")
        XCTAssertEqual(ask("Delete…", role: "AXMenuItem"), "delete")
        XCTAssertEqual(ask("Log Out Sam…", role: "AXMenuItem"), "sign out")
    }

    func testLeavesEverythingElseAlone() {
        XCTAssertNil(ask("Save"))
        XCTAssertNil(ask("Reply"))
        XCTAssertNil(ask("Sender"), "a word that only starts the same")
        XCTAssertNil(ask("Send to Back"), "arranging shapes")
        XCTAssertNil(ask("Send me the file when you get a chance"), "somebody's message in a list")
        XCTAssertNil(ask("Send", role: "AXTextArea"), "clicking into text")
        XCTAssertNil(ActionGuard.question(clicking: nil))
        XCTAssertNil(ask(""))
    }

    func testKeysThatSend() {
        let slack = ActionGuard.Place(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack")
        let notes = ActionGuard.Place(bundleID: "com.apple.Notes", appName: "Notes")
        let web = ActionGuard.Place(bundleID: "com.apple.Safari", appName: "Safari", windowTitle: "(3) WhatsApp")
        let finder = ActionGuard.Place(bundleID: "com.apple.finder", appName: "Finder")
        XCTAssertEqual(ActionGuard.question(pressing: "Return", in: slack)?.verb, "send")
        XCTAssertEqual(ActionGuard.question(pressing: "Return", in: web)?.verb, "send")
        XCTAssertNil(ActionGuard.question(pressing: "shift+Return", in: slack), "a new line")
        XCTAssertNil(ActionGuard.question(pressing: "Return", in: notes))
        XCTAssertEqual(ActionGuard.question(pressing: "cmd+Return", in: notes)?.verb, "send")
        XCTAssertEqual(ActionGuard.question(pressing: "cmd+BackSpace", in: finder)?.verb, "delete")
        XCTAssertNil(ActionGuard.question(pressing: "cmd+BackSpace", in: notes))
        XCTAssertEqual(ActionGuard.question(typing: "On my way\n", in: slack)?.verb, "send")
        XCTAssertNil(ActionGuard.question(typing: "On my way", in: slack))
        XCTAssertNil(ActionGuard.question(typing: "one\ntwo", in: notes))
    }

    func testUnderstandsYesAndNo() {
        for yes in ["Yes", "yeah, send it", "Go ahead.", "OK", "do it"] { XCTAssertEqual(ActionGuard.answer(yes), true, yes) }
        for no in ["No", "don’t", "Stop!", "no, wait", "Yes, but don't send it"] { XCTAssertEqual(ActionGuard.answer(no), false, no) }
        XCTAssertNil(ActionGuard.answer("make it say fifteen minutes instead"))
        XCTAssertNil(ActionGuard.answer(""))
    }

    @MainActor func testOneYesCoversTheClickItWasAbout() {
        let send = ActionGuard.Question(verb: "send", text: "Click “Send”?", cue: "send")
        let buy = ActionGuard.Question(verb: "pay", text: "Click “Buy Now”?", cue: "buy")
        XCTAssertTrue(ComputerSession.covers("Send \"See you at 6\" to Sam?", send))
        XCTAssertTrue(ComputerSession.covers("Buy the ticket for $20?", buy))
        XCTAssertFalse(ComputerSession.covers("Open the draft?", send), "a yes to something else")
    }

    @MainActor func testSmallKnocksAreNotTakingOver() {
        var meter = Takeover.Meter()
        let start = Date()
        XCTAssertFalse(meter.add(dx: 4, dy: 3, at: start))
        XCTAssertFalse(meter.add(dx: 6, dy: 8, at: start.addingTimeInterval(2)), "a nudge now and then never adds up")
        XCTAssertTrue(meter.add(dx: 6, dy: 0, at: start.addingTimeInterval(2.1)))
    }
}

final class QuickCommandTests: XCTestCase {
    func testWholeSentencesOnly() {
        XCTAssertEqual(QuickCommand.parse("Scroll down."), .scroll("down", 5))
        XCTAssertEqual(QuickCommand.parse("Hey Buddy, next tab please"), .key("ctrl+Tab", "Next tab"))
        XCTAssertEqual(QuickCommand.parse("Turn it down"), .volume(.down))
        XCTAssertEqual(QuickCommand.parse("Pause the music"), .media(.pause))
        XCTAssertEqual(QuickCommand.parse("Left half"), .place(.leftHalf))
        XCTAssertEqual(QuickCommand.parse("Stop!"), .stop)
        XCTAssertNil(QuickCommand.parse("Scroll down to the part about pricing"), "that needs eyes")
        XCTAssertNil(QuickCommand.parse("How do I undo?"))
        XCTAssertNil(QuickCommand.parse(""))
    }

    func testOpeningAndTyping() {
        XCTAssertEqual(QuickCommand.parse("Open Safari."), .open("safari"))
        XCTAssertEqual(QuickCommand.parse("Open the Notes app"), .open("notes"))
        XCTAssertNil(QuickCommand.parse("Open the report that Sam sent me yesterday"))
        XCTAssertEqual(QuickCommand.parse("Type Hello, Sam"), .type("Hello, Sam"), "as it was said, capitals and all")
        XCTAssertNil(QuickCommand.parse("Type"))
    }

    func testEveryKeyCommandIsARealKey() {
        for said in ["next tab", "previous tab", "new tab", "close tab", "go back", "go forward", "reload", "zoom in", "zoom out", "undo", "redo",
                     "copy", "paste", "select all", "save", "new window", "go to the top", "page down", "page up"] {
            guard case .key(let keys, _)? = QuickCommand.parse(said) else { return XCTFail(said) }
            XCTAssertNotNil(ComputerInput.keyPress(keys), keys)
        }
    }

    func testFindsAppsByTheNameYouSay() {
        let apps = ["Safari", "Google Chrome", "Notes", "System Settings", "Visual Studio Code"]
        XCTAssertEqual(AppFinder.match("safari", in: apps), "Safari")
        XCTAssertEqual(AppFinder.match("Chrome", in: apps), "Google Chrome")
        XCTAssertEqual(AppFinder.match("VS Code", in: apps), "Visual Studio Code")
        XCTAssertEqual(AppFinder.match("settings", in: apps), "System Settings")
        XCTAssertNil(AppFinder.match("saf", in: apps))
        XCTAssertNil(AppFinder.match("github.com", in: apps))
    }

    func testKnowsWhenYouHaveFinished() {
        XCTAssertLessThan(HandsFree.pause(after: "Scroll down"), HandsFree.pause(after: "What is this chart"))
        XCTAssertGreaterThan(HandsFree.pause(after: "Open Notes and"), HandsFree.pause(after: "What is this chart"))
        XCTAssertEqual(HandsFree.pause(after: "Open Notes"), HandsFree.pause(after: "What is this chart"), "there may be more to come")
    }
}

final class ScreenMarkTests: XCTestCase {
    private let display = ComputerInput.Geometry(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1500, height: 1000), pixelSize: CGSize(width: 3000, height: 2000))

    func testReadsTheTool() {
        let mark = ScreenMark.parse(["kind": "circle", "points": [200, 100, 400, 300], "label": " Export ", "color": "blue"], place: display.screenPoint)
        XCTAssertEqual(mark?.rect, CGRect(x: 100, y: 850, width: 100, height: 100), "half the pixels, measured from the bottom")
        XCTAssertEqual(mark?.label, "Export")
        XCTAssertEqual(mark?.tint, .blue)
        XCTAssertNil(ScreenMark.parse(["kind": "circle", "points": [1, 2]], place: display.screenPoint))
        XCTAssertNil(ScreenMark.parse(["kind": "text", "points": [1, 2]], place: display.screenPoint), "words without words")
        XCTAssertNil(ScreenMark.parse(["kind": "spiral", "points": [1, 2, 3, 4]], place: display.screenPoint))
    }

    func testTakesTagsOutOfAnAnswer() {
        let answer = """
        These two do most of the work.
        [DRAW:circle:200,100,400,300:Export:blue]
        [DRAW:box:el:7:Totals]
        [DRAW:arrow:0,0,200,200]
        [DRAW:text:600,600:Start here]
        [DRAW:box:el:99:Missing]
        """
        let frame = CGRect(x: 10, y: 20, width: 30, height: 40)
        let found = ScreenMark.extract(from: answer, element: { $0 == 7 ? frame : nil }, place: display.screenPoint)
        XCTAssertEqual(found.text, "These two do most of the work.")
        XCTAssertEqual(found.marks.map(\.kind), [.circle, .box, .arrow, .text])
        XCTAssertEqual(found.marks[1].rect, frame)
        XCTAssertEqual(found.marks[0].tint, .blue)
        XCTAssertEqual(found.marks[3].label, "Start here")
    }

    @MainActor func testTagsNeverShowWhileTheyArrive() {
        XCTAssertEqual(BuddyController.visibleText("Here.\n[DRAW:circle:1,2"), "Here.")
        XCTAssertEqual(BuddyController.visibleText("Here.\n[DR"), "Here.")
        XCTAssertEqual(BuddyController.visibleText("Here.\n[POINT:1,2:Save]"), "Here.")
        XCTAssertEqual(BuddyController.visibleText("[SKIP]"), "")
        XCTAssertEqual(BuddyController.visibleText("Use [Shift] here."), "Use [Shift] here.")
    }

    func testLabelsStayOnScreenAndApart() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        let size = CGSize(width: 80, height: 26)
        let spots = ScreenMark.placeLabels([
            (CGRect(x: 10, y: 10, width: 60, height: 20), size),
            (CGRect(x: 90, y: 10, width: 60, height: 20), size),
            (CGRect(x: 330, y: 270, width: 60, height: 20), size),
            (CGRect(x: 200, y: 100, width: 60, height: 20), .zero),
        ], in: bounds)
        XCTAssertEqual(spots[3], .zero)
        for (index, spot) in spots.prefix(3).enumerated() {
            XCTAssertTrue(bounds.contains(spot), "\(spot)")
            for other in spots.prefix(3).dropFirst(index + 1) { XCTAssertFalse(spot.intersects(other), "\(spot) covers \(other)") }
        }
    }
}

/// A job from start to finish, with the answers Claude would send written down here.
@MainActor
final class ComputerSessionTests: XCTestCase {
    /// Answers each request with the next reply, and keeps what was sent.
    private final class Stub: URLProtocol {
        static var replies: [[String: Any]] = []
        static var sent: [[String: Any]] = []

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            var data = Data()
            if let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 65_536)
                while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
                stream.close()
            }
            Self.sent.append((try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:])
            let reply = Self.replies.isEmpty ? ["stop_reason": "end_turn", "content": []] : Self.replies.removeFirst()
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: reply))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    private func job(_ replies: [[String: Any]]) -> ComputerSession {
        Stub.replies = replies
        Stub.sent = []
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        let screen = ComputerInput.Geometry(displayID: CGMainDisplayID(), frame: CGRect(x: 0, y: 0, width: 800, height: 600), pixelSize: CGSize(width: 800, height: 600))
        let job = ComputerSession(apiKey: "test", model: "test", geometry: screen, urlSession: URLSession(configuration: config))
        job.camera = { ["type": "text", "text": "a picture"] }
        return job
    }

    /// `wait` for no time: a computer action that touches nothing.
    private func wait(_ id: String) -> [String: Any] {
        ["type": "tool_use", "id": id, "name": "wait", "toolset_name": "computer", "input": ["duration": 0]]
    }
    private func own(_ id: String, _ name: String, _ input: [String: Any]) -> [String: Any] {
        ["type": "tool_use", "id": id, "name": name, "input": input]
    }
    private func calls(_ blocks: [String: Any]...) -> [String: Any] { ["stop_reason": "tool_use", "content": blocks] }
    private func says(_ text: String) -> [String: Any] { ["stop_reason": "end_turn", "content": [["type": "text", "text": text]]] }

    /// The blocks of the last message Claude was sent in request `index`.
    private func lastMessage(_ index: Int) -> [[String: Any]] {
        ((Stub.sent[index]["messages"] as? [[String: Any]])?.last?["content"] as? [[String: Any]]) ?? []
    }
    private func text(_ block: [String: Any]) -> String {
        (block["text"] as? String) ?? ((block["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
    }

    func testAnswersEveryCallAndMarksItForCaching() async throws {
        let job = job([calls(wait("a"), own("b", "clear_drawings", [:])), says("All done.")])
        let said = try await job.run("Tidy up")
        XCTAssertEqual(said, "All done.")
        let results = lastMessage(1)
        XCTAssertEqual(results.map { $0["tool_use_id"] as? String }, ["a", "b"])
        XCTAssertEqual(results[0]["toolset_name"] as? String, "computer", "without it the result is rejected")
        XCTAssertNil(results[1]["toolset_name"])
        XCTAssertEqual(text(results[0]), "OK")
        XCTAssertNil(results[0]["cache_control"])
        XCTAssertNotNil(results[1]["cache_control"], "the newest result")
        XCTAssertNotNil((Stub.sent[1]["system"] as? [[String: Any]])?.first?["cache_control"])
    }

    func testUsingTheMacSkipsTheRestOfTheStep() async throws {
        let job = job([calls(wait("a"), wait("b")), says("Done.")])
        var turns = 0
        // Free at the start, taken before the first action.
        job.waitForTurn = { turns += 1; return turns == 2 }
        _ = try await job.run("Work")
        let results = lastMessage(1)
        XCTAssertEqual(results.count, 2)
        for result in results {
            XCTAssertEqual(text(result), ComputerSession.Skip.used.rawValue)
            XCTAssertEqual(result["is_error"] as? Bool, true)
        }
        XCTAssertEqual(turns, 2, "nothing more is tried in that step")
    }

    func testTalkingChangesThePlan() async throws {
        let job = job([calls(wait("a"), wait("b")), says("Done.")])
        var turns = 0
        job.waitForTurn = {
            turns += 1
            if turns == 3 { job.tell("Use blue instead") }
            return turns == 3
        }
        _ = try await job.run("Paint it red")
        let results = lastMessage(1)
        XCTAssertEqual(text(results[0]), "OK")
        XCTAssertEqual(text(results[1]), ComputerSession.Skip.told.rawValue)
        XCTAssertEqual(text(results[2]), "Use blue instead", "after the results, where Claude reads it next")
    }

    func testMoreToSayAsItFinishes() async throws {
        let job = job([says("Done."), says("Blue it is.")])
        job.tell("And make it blue")
        let said = try await job.run("Paint it")
        XCTAssertEqual(said, "Blue it is.")
        XCTAssertEqual(text(lastMessage(1)[0]), "And make it blue")
    }

    func testAnUnknownToolStopsTheStep() async throws {
        let job = job([calls(own("a", "launch_rocket", [:]), wait("b")), says("Sorry.")])
        _ = try await job.run("Go")
        let results = lastMessage(1)
        XCTAssertEqual(results[0]["is_error"] as? Bool, true)
        XCTAssertEqual(text(results[1]), ComputerSession.Skip.failed.rawValue)
    }

    func testWaitsForYourAnswer() async throws {
        let job = job([calls(own("a", "ask_first", ["question": "Send it to Sam?"])), says("I left it as a draft.")])
        var asked: [String] = []
        job.review = { asked.append($0); return false }
        _ = try await job.run("Write to Sam")
        XCTAssertEqual(asked, ["Send it to Sam?"])
        XCTAssertEqual(text(lastMessage(1)[0]), "They said no. Don't do it.")
    }

    func testOnlyOpensWebPages() async throws {
        let job = job([calls(own("a", "open", ["url": "file:///etc/passwd"])), says("No.")])
        _ = try await job.run("Open it")
        XCTAssertEqual(lastMessage(1)[0]["is_error"] as? Bool, true)
    }

    func testInstructionsReachClaude() async throws {
        let job = job([says("Done.")])
        job.instructions = "Use Apple Mail for email."
        _ = try await job.run("Write to Sam")
        let system = (Stub.sent[0]["system"] as? [[String: Any]])?.first?["text"] as? String
        XCTAssertTrue(system?.contains("Use Apple Mail for email.") ?? false)
    }

    func testToolNamesAndLayouts() {
        let names = ComputerSession.tools.compactMap { $0["name"] as? String }
        XCTAssertEqual(names, ["open", "place_window", "draw", "clear_drawings", "ask_first"])
        XCTAssertTrue(JSONSerialization.isValidJSONObject(ComputerSession.tools))
        XCTAssertTrue(WindowSnapper.Layout.allCases.map(\.name).contains("left_half"))
        XCTAssertEqual(Set(WindowSnapper.Layout.allCases.map(\.name)).count, WindowSnapper.Layout.allCases.count)
    }
}
