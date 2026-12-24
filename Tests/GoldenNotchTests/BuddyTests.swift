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
        for yes in ["Yes", "yeah, send it", "Go ahead.", "OK", "do it", "Yes please"] { XCTAssertEqual(ActionGuard.answer(yes), true, yes) }
        for no in ["No", "don’t", "Stop!", "no, wait", "Yes, but don't send it", "please stop", "OK wait", "okay, cancel", "yeah, no", "sure, but not yet"] {
            XCTAssertEqual(ActionGuard.answer(no), false, no)
        }
        for more in ["make it say fifteen minutes instead", "yes but change the time", "no, make it seven", "please", ""] {
            XCTAssertNil(ActionGuard.answer(more), more)
        }
    }

    func testAnOverheardOkayIsNotAYes() {
        XCTAssertNil(ActionGuard.answer("okay", overheard: true))
        XCTAssertNil(ActionGuard.answer("sure, fine", overheard: true))
        XCTAssertEqual(ActionGuard.answer("yes", overheard: true), true)
        XCTAssertEqual(ActionGuard.answer("okay, send it", overheard: true), true)
        XCTAssertEqual(ActionGuard.answer("no", overheard: true), false)
    }

    func testFindsTheButtonAroundWhatWasHit() {
        let words = ActionGuard.Target(role: "AXStaticText", label: "Send")
        let group = ActionGuard.Target(role: "AXGroup", label: "")
        XCTAssertEqual(ActionGuard.pressed(in: [words, .init(role: "AXButton", label: "")]), .init(role: "AXButton", label: "Send"), "named by the words in it")
        XCTAssertEqual(ActionGuard.pressed(in: [.init(role: "AXImage", label: "arrow"), group, .init(role: "AXButton", label: "Send now")])?.label, "Send now")
        XCTAssertEqual(ActionGuard.question(clicking: ActionGuard.pressed(in: [words, group]))?.verb, "send", "a web page's button that is only words")
        XCTAssertNil(ActionGuard.question(clicking: ActionGuard.pressed(in: [.init(role: "AXTextArea", label: "Send a message"), group])))
        XCTAssertEqual(ActionGuard.question(droppingOn: .init(role: "AXDockItem", label: "Trash"))?.verb, "delete")
        XCTAssertNil(ActionGuard.question(droppingOn: .init(role: "AXDockItem", label: "Downloads")))
    }

    func testBuddysOwnKeysAreNotShortcuts() {
        XCTAssertTrue(ModifierHold.isBuddys(0.21, own: 0.2))
        XCTAssertFalse(ModifierHold.isBuddys(0.05, own: 0.2), "a newer key is yours")
    }

    func testTypingStopsAtOnce() async {
        let done = await ComputerInput.type("this never reaches the screen", interrupted: { true })
        XCTAssertFalse(done)
    }

    @MainActor func testOneYesCoversTheClickItWasAbout() {
        let send = ActionGuard.Question(verb: "send", text: "Click “Send”?", cue: "send")
        let buy = ActionGuard.Question(verb: "pay", text: "Click “Buy Now”?", cue: "buy")
        XCTAssertTrue(ComputerSession.covers("Send \"See you at 6\" to Sam?", send))
        XCTAssertTrue(ComputerSession.covers("Buy the ticket for $20?", buy))
        XCTAssertFalse(ComputerSession.covers("Open the draft?", send), "a yes to something else")
        XCTAssertFalse(ComputerSession.covers("Send \"I'll call you after I pay\" to Sam?", buy), "words in the message itself")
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

final class AlwaysOnTests: XCTestCase {
    func testAnswersToItsName() {
        XCTAssertEqual(WakeWord.request(in: "Buddy, open Notes"), "open Notes")
        XCTAssertEqual(WakeWord.request(in: "Hey Buddy what's on my screen?"), "what's on my screen?")
        XCTAssertEqual(WakeWord.request(in: "Um, okay buddy. Type Hello, Sam"), "Type Hello, Sam", "in the words it was said in")
        XCTAssertEqual(WakeWord.request(in: "Buddy"), "", "only the name")
        XCTAssertEqual(WakeWord.request(in: "Hey, Buddy!"), "")
        XCTAssertEqual(WakeWord.request(in: "I'll be there at six. Buddy, set a timer."), "set a timer.")
        XCTAssertEqual(WakeWord.request(in: "he went home hey buddy scroll down"), "scroll down")
    }

    func testOtherTalkIsNotForIt() {
        XCTAssertNil(WakeWord.request(in: "My buddy Sam is coming over"))
        XCTAssertNil(WakeWord.request(in: "Can you open the window please"))
        XCTAssertNil(WakeWord.request(in: "Buddy's here"))
        XCTAssertNil(WakeWord.request(in: "They were study buddies"))
        XCTAssertNil(WakeWord.request(in: ""))
    }

    /// Feeds the gate `level` for a while; what it said and after how long.
    private func feed(_ gate: inout VoiceGate, _ level: Float, for seconds: TimeInterval) -> [(VoiceGate.Event, TimeInterval)] {
        var events: [(VoiceGate.Event, TimeInterval)] = []
        var time: TimeInterval = 0
        while time < seconds {
            time += 0.05
            if let event = gate.hear(level, for: 0.05) { events.append((event, time)) }
        }
        return events
    }

    func testNoticesTalking() {
        var gate = VoiceGate()
        XCTAssertTrue(feed(&gate, 0.0008, for: 10).isEmpty, "a quiet room")
        let start = feed(&gate, 0.04, for: 2)
        XCTAssertEqual(start.map(\.0), [.began])
        XCTAssertLessThan(start.first?.1 ?? 9, 0.2)
        XCTAssertTrue(feed(&gate, 0.0008, for: 0.6).isEmpty, "a breath")
        XCTAssertTrue(feed(&gate, 0.04, for: 1).isEmpty, "still the same sentence")
        let end = feed(&gate, 0.0008, for: 3)
        XCTAssertEqual(end.map(\.0), [.ended])
        XCTAssertEqual(end.first?.1 ?? 0, 1.3, accuracy: 0.11)
        XCTAssertTrue(gate.hear(0.04, for: 0.05) == nil, "one click of a key isn't a voice")
    }

    func testAFanIsNotAVoice() {
        var gate = VoiceGate()
        _ = feed(&gate, 0.012, for: 90)
        XCTAssertFalse(gate.isOpen)
        XCTAssertTrue(feed(&gate, 0.012, for: 30).isEmpty, "it got used to it")
        XCTAssertEqual(feed(&gate, 0.09, for: 1).map(\.0), [.began], "and still hears you over it")
    }

    func testNobodyTalksForever() {
        var gate = VoiceGate()
        _ = feed(&gate, 0.0008, for: 5)
        let events = feed(&gate, 0.05, for: 31)
        XCTAssertEqual(events.map(\.0).prefix(2), [.began, .ended])
    }

    /// What becomes of finished words, and of words still coming, in a situation.
    private func judge(_ words: String, _ now: RoomTalk.Situation = .init()) -> [RoomTalk.Verdict] {
        [RoomTalk.judge(words, isFinal: true, now), RoomTalk.judge(words, isFinal: false, now)]
    }

    func testOnlyItsNameGetsThrough() {
        XCTAssertEqual(judge("I told her we'd be late"), [.drop, .drop])
        XCTAssertEqual(judge("stop it"), [.drop, .drop], "there is nothing to stop")
        XCTAssertEqual(judge("Buddy, open Notes"), [.request("open Notes", named: true), .hearing("open Notes")])
        XCTAssertEqual(judge("Buddy"), [.called, .hearing("")])
    }

    func testAfterAnAnswerTheNameCanBeLeftOut() {
        let open = RoomTalk.Situation(isOpen: true)
        XCTAssertEqual(judge("and in blue", open), [.request("and in blue", named: false), .hearing("and in blue")])
        XCTAssertEqual(judge("", open), [.drop, .drop])
    }

    func testTalkInTheRoomCannotDisturbItsWork() {
        // Also when the talking began while the name could still be left out.
        for now in [RoomTalk.Situation(isWorking: true), .init(isOpen: true, isWorking: true)] {
            XCTAssertEqual(judge("I told her we'd be late", now), [.drop, .drop])
            XCTAssertEqual(judge("Stop!", now).first, .request("Stop!", named: false))
            XCTAssertEqual(judge("Buddy, use the blue one", now).first, .request("use the blue one", named: true))
        }
    }

    func testAQuestionTakesOnlyAClearAnswer() {
        let asked = RoomTalk.Situation(isOpen: true, isAsking: true)
        XCTAssertEqual(judge("Yes, send it", asked), [.request("Yes, send it", named: false), .drop], "nothing is shown until it's clear")
        XCTAssertEqual(judge("no", asked).first, .request("no", named: false))
        XCTAssertEqual(judge("okay", asked).first, .drop, "said to somebody else all the time")
        XCTAssertEqual(judge("I told her we'd be late", asked), [.drop, .drop], "neither a no nor something for Claude")
        XCTAssertEqual(judge("yes", .init(isOpen: false, isAsking: true)).first, .drop, "long after it asked")
        XCTAssertEqual(judge("stop", .init(isOpen: false, isAsking: true)).first, .request("stop", named: false))
        XCTAssertEqual(judge("Buddy, yes", .init(isAsking: true)).first, .request("yes", named: true))
    }

    func testTheNameCanBeLeftOutOnlyForAWhile() {
        let start = Date()
        func later(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
        var talk = RoomConversation()
        talk.heard(1, isWorking: false, at: start)
        XCTAssertFalse(talk.isOpen, "nobody has called it")
        talk.stayOpen(from: start)
        talk.heard(1, isWorking: false, at: later(1))
        XCTAssertFalse(talk.isOpen, "talk that began before the answer")
        talk.heard(2, isWorking: false, at: later(7))
        XCTAssertTrue(talk.isOpen)
        talk.heard(2, isWorking: false, at: later(12))
        XCTAssertTrue(talk.isOpen, "it began in time")
        talk.heard(3, isWorking: false, at: later(13))
        XCTAssertFalse(talk.isOpen)
        XCTAssertTrue(talk.isOver(at: later(13)))
    }

    /// "Hey buddy, how was school?" "It was fine." The reply comes while Claude still works out that this isn't for it.
    func testAReplyToSomebodyElseIsNotAFollowUp() {
        let start = Date()
        var talk = RoomConversation()
        talk.heard(1, isWorking: false, at: start)
        talk.asked()
        talk.stayOpen(from: start) // As it does for as long as it thinks.
        talk.heard(2, isWorking: true, at: start.addingTimeInterval(1))
        XCTAssertFalse(talk.isOpen)
        talk.end() // Claude: not for me.
        talk.heard(2, isWorking: false, at: start.addingTimeInterval(3))
        talk.heard(3, isWorking: false, at: start.addingTimeInterval(4))
        XCTAssertFalse(talk.isOpen, "nor is anything after it")

        talk.stayOpen(from: start)
        talk.heard(4, isWorking: false, at: start.addingTimeInterval(1))
        XCTAssertTrue(talk.isOpen)
        talk.asked() // Typed in the meantime.
        talk.heard(4, isWorking: false, at: start.addingTimeInterval(5))
        XCTAssertFalse(talk.isOpen, "old talk doesn't answer a new answer")
    }

    func testTheNameAloneOpensTheWayDuringAJob() {
        let start = Date()
        var talk = RoomConversation()
        talk.stayOpen(from: start)
        talk.heard(1, isWorking: true, at: start)
        XCTAssertFalse(talk.isTheRequest)
        talk.call(at: start)
        talk.heard(2, isWorking: true, at: start.addingTimeInterval(2))
        XCTAssertTrue(talk.isOpen && talk.isTheRequest, "\"Buddy.\" \"Use the blue one.\"")
        talk.asked()
        talk.heard(3, isWorking: true, at: start.addingTimeInterval(4))
        XCTAssertFalse(talk.isOpen || talk.isTheRequest, "once")
    }

    func testKeepsTheNameWhenTheRecognizerStartsOver() {
        let paused = WakeWord.join(before: "", last: "Buddy open the", new: "Notes")
        XCTAssertEqual(paused.words, "Buddy open the Notes")
        XCTAssertEqual(WakeWord.join(before: paused.before, last: "Notes", new: "Notes app").words, "Buddy open the Notes app")
        XCTAssertEqual(WakeWord.join(before: "", last: "Buddy he's", new: "But he's coming home").words, "But he's coming home", "it only changed its mind")
        XCTAssertEqual(WakeWord.join(before: "", last: "buddy open the notes app", new: "Buddy, open").words, "Buddy, open")
        XCTAssertEqual(WakeWord.join(before: "", last: "", new: "Buddy").words, "Buddy")
    }

    func testAlwaysOnWaitsForYouToTurnItOn() {
        XCTAssertFalse(Prefs.buddyAlwaysOn)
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

    private let sending = ActionGuard.Question(verb: "send", text: "Click “Send”?", cue: "send")

    func testOneYesCoversOneClick() async throws {
        let job = job([calls(own("a", "ask_first", ["question": "Send it to Sam?"])), calls(wait("b"), wait("c")), says("Sent.")])
        var asked: [String] = []
        job.inspector = { _, _ in self.sending }
        job.review = { asked.append($0); return true }
        _ = try await job.run("Write to Sam")
        XCTAssertEqual(asked, ["Send it to Sam?", "Click “Send”?"], "the second one is asked about again")
        XCTAssertEqual(lastMessage(2).map(text), ["OK", "OK"])
    }

    func testAYesIsSpentAfterTheNextReply() async throws {
        let job = job([calls(own("a", "ask_first", ["question": "Send it to Sam?"])), calls(wait("b")), calls(wait("c")), says("Sent.")])
        var asked: [String] = []
        var step = 0
        // Nothing to ask about in the first reply after the yes; the send comes one later.
        job.inspector = { _, _ in step += 1; return step == 1 ? nil : self.sending }
        job.review = { asked.append($0); return true }
        _ = try await job.run("Write to Sam")
        XCTAssertEqual(asked, ["Send it to Sam?", "Click “Send”?"])
    }

    func testChangingThePlanTakesTheYesBack() async throws {
        let job = job([calls(own("a", "ask_first", ["question": "Send it to Sam?"])), calls(wait("b")), says("Sent.")])
        var asked: [String] = []
        job.inspector = { _, _ in self.sending }
        job.review = { question in
            asked.append(question)
            return true
        }
        var turns = 0
        job.waitForTurn = {
            turns += 1
            if turns == 3 { job.tell("Make it seven instead") }
            return false
        }
        _ = try await job.run("Write to Sam")
        XCTAssertEqual(asked, ["Send it to Sam?"])
        XCTAssertEqual(text(lastMessage(2)[0]), ComputerSession.Skip.told.rawValue, "not sent on the old yes")
    }

    func testAYesIsForWhatYouSaw() async throws {
        let job = job([calls(wait("a"), wait("b")), says("Looking again.")])
        var looks = 0
        // Between the question and the yes, something else moved under the pointer.
        job.inspector = { _, _ in looks += 1; return looks == 1 ? self.sending : nil }
        job.review = { _ in true }
        _ = try await job.run("Send it")
        XCTAssertEqual(lastMessage(1).map(text), [ComputerSession.Skip.used.rawValue, ComputerSession.Skip.used.rawValue])
    }

    func testACutOffReplyIsAnswered() async throws {
        let job = job([["stop_reason": "max_tokens", "content": [wait("a")]], says("Done.")])
        _ = try await job.run("Go")
        XCTAssertEqual(text(lastMessage(1)[0]), ComputerSession.Skip.cut.rawValue)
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
