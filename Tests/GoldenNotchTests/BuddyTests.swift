import AVFoundation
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
        XCTAssertGreaterThan(HandsFree.pause(after: "Open Notes"), HandsFree.pause(after: "Make the title blue and center it"), "there may be more to come")
        XCTAssertGreaterThan(HandsFree.pause(after: "Make the title blue and center it"), HandsFree.pause(after: "What does this chart tell me?"), "a question that is complete")
        XCTAssertGreaterThan(HandsFree.pause(after: "What is this?"), HandsFree.pause(after: "What does this chart tell me?"), "a short one may go on")
        // A breath in the middle of a sentence is shorter than this.
        for heard in ["Make the title blue", "What does this chart tell me?", "Open Notes"] { XCTAssertGreaterThanOrEqual(HandsFree.pause(after: heard), 0.75) }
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
        XCTAssertEqual(WakeWord.join(before: "", last: "Buddy open Notes", new: "").words, "Buddy open Notes", "an empty last result takes nothing back")
        XCTAssertEqual(WakeWord.join(before: "Buddy open the", last: "Notes app", new: "").words, "Buddy open the Notes app")
    }

    func testAlwaysOnWaitsForYouToTurnItOn() {
        XCTAssertFalse(Prefs.buddyAlwaysOn)
    }
}

final class CutInTests: XCTestCase {
    private let buddy = CutIn(saying: """
    Open System Settings, then click Displays. Drag the brightness slider to the right until the screen looks comfortable. \
    You can also turn on True Tone, which adjusts the colors to the light in your room during the day.
    """)

    func testBuddyNeverInterruptsItself() {
        // The first two are what Apple's recognizer really made of it; the others have words it could mishear.
        for heard in [
            "Open system settings, then click display drag the brightness slider to the right until the screen looks comfortable. You can also turn on true tone, which.",
            "Open system settings and click display drive the brightness slider to the right until the screen works",
            "Open system settings then click this place", "drag this brightness lighter to the write until", "screen looks", "settings",
            "You can also turn on truth own which adjusts", "to the light and your room", "",
        ] {
            XCTAssertNil(buddy.cut(in: heard), heard)
        }
    }

    func testItsNameOrStopIsEnough() {
        for heard in ["Buddy", "Open system settings then click Buddy wait", "hey buddy hold on"] {
            XCTAssertEqual(buddy.cut(in: heard), .wait(named: true), heard)
        }
        for heard in ["wait", "Hold on", "um one second", "then click displays wait"] {
            XCTAssertEqual(buddy.cut(in: heard), .wait(named: false), heard)
        }
        XCTAssertEqual(buddy.cut(in: "Buddy, stop!"), .quiet("stop", named: true))
        XCTAssertEqual(buddy.cut(in: "okay stop talking please"), .quiet("stop", named: false))
        XCTAssertEqual(buddy.cut(in: "That's enough."), .quiet("thats enough", named: false))
    }

    func testSoIsSayingSomethingElse() {
        XCTAssertEqual(buddy.cut(in: "Wait. I meant the other screen, the one on the left."), .request("Wait. I meant the other screen, the one on the left.", named: false))
        XCTAssertEqual(buddy.cut(in: "until the screen looks no that's not what I asked"), .request("no that's not what I asked", named: false), "without Buddy's own words before it")
        XCTAssertEqual(buddy.cut(in: "drag the brightness slider buddy use the other screen"), .request("use the other screen", named: true))
        XCTAssertEqual(buddy.cut(in: "Open settings no, I meant the other screen the one on the left"), .request("no, I meant the other screen the one on the left", named: false),
                       "the whole sentence, though Buddy says \"the screen\" too")
        XCTAssertNil(buddy.cut(in: "mhm yeah"), "agreeing isn't cutting in")
        XCTAssertNil(buddy.cut(in: "what about mine"), "so few could be Buddy's, misheard")
    }

    func testStopCanBeOneOfItsOwnWords() {
        let export = CutIn(saying: "Set the font weight to bold at the top, then press Stop and wait for the export.")
        for heard in ["set the font wait to bold at the stop", "press stop and wait for", "stop", "wait"] {
            XCTAssertNil(export.cut(in: heard), heard)
        }
        XCTAssertEqual(export.cut(in: "Buddy stop"), .quiet("stop", named: true))
        XCTAssertEqual(export.cut(in: "Buddy, wait"), .wait(named: true))
    }

    func testStopWorksWhenBuddySaysSomethingLikeIt() {
        let tabs = CutIn(saying: "Click the Wi-Fi tab at the top of the window, then turn it off the same way. The body of the text stays.")
        for heard in ["stop", "Stop talking", "at the top of the window stop"] {
            XCTAssertEqual(tabs.cut(in: heard), .quiet("stop", named: false), heard)
        }
        XCTAssertEqual(tabs.cut(in: "wait"), .wait(named: false))
        XCTAssertEqual(tabs.cut(in: "that's enough"), .quiet("thats enough", named: false))
        XCTAssertEqual(tabs.cut(in: "Buddy, stop"), .quiet("stop", named: true))
        XCTAssertNil(tabs.cut(in: "at the stop of the window"), "\"top\", misheard")
        XCTAssertNil(tabs.cut(in: "the buddy of the text"), "\"body\", misheard")
    }

    func testItsOwnQuestionIsNeverAYes() {
        let asking = CutIn(saying: "I wrote \"See you at 6\" in the body. Send it?")
        XCTAssertNil(asking.cut(in: "I wrote see you at 6 in the buddy send it"), "\"body\" taken for its name")
        let other = CutIn(saying: "Shall I send it?")
        XCTAssertEqual(other.cut(in: "buddy send it"), .wait(named: true), "nothing here that Buddy didn't say itself")
    }

    // MARK: Taking Buddy's voice out of the microphone

    /// Something like speech: bursts of noise at changing pitch, about three a second.
    private func babble(seconds: Double, seed: UInt64) -> [Float] {
        var state = seed, last: Float = 0
        var sound: [Float] = []
        for index in 0..<Int(seconds * EchoCanceller.rate) {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            let time = Double(index) / EchoCanceller.rate
            let burst = Float(max(0, sin(time * 19 + Double(seed % 7))))
            let color = Float(0.55 + 0.35 * sin(time * 2.3 + Double(seed % 5)))
            let noise = Float(state % 2001) / 1000 - 1
            last = color * last + (1 - color) * noise
            sound.append(last * burst * 0.5)
        }
        return sound
    }

    /// As it arrives at the microphone: 30 ms late, then a few reflections.
    private func echo(of sound: [Float], loudness: Float) -> [Float] {
        let bounces: [(late: Int, share: Float)] = [(480, 1), (560, 0.35), (790, -0.22), (1_340, 0.12), (2_100, 0.06)]
        var heard = [Float](repeating: 0, count: sound.count)
        for bounce in bounces {
            for index in bounce.late..<sound.count { heard[index] += sound[index - bounce.late] * bounce.share * loudness }
        }
        return heard
    }

    private func loudness(_ sound: some Collection<Float>) -> Float {
        var sum: Float = 0
        for value in sound { sum += value * value }
        return 10 * log10(sum / Float(max(1, sound.count)) + 1e-12)
    }

    private func clean(_ canceller: EchoCanceller, playing: [Float], heard: [Float]) -> [Float] {
        let size = EchoCanceller.block
        return stride(from: 0, to: heard.count - size + 1, by: size).flatMap { canceller.remove(Array(playing[$0..<$0 + size]), from: Array(heard[$0..<$0 + size])) }
    }

    func testBuddysVoiceIsTakenOut() {
        let canceller = EchoCanceller()
        let buddy = babble(seconds: 2, seed: 11), heard = echo(of: buddy, loudness: 0.8)
        let left = clean(canceller, playing: buddy, heard: heard)
        XCTAssertLessThan(loudness(left[24_000...]) - loudness(heard[24_000...]), -20, "a hundredth of it is left after a second and a half")

        // It remembers the room for the next answer.
        canceller.rest()
        let next = babble(seconds: 0.5, seed: 29), heardNext = echo(of: next, loudness: 0.8)
        XCTAssertLessThan(loudness(clean(canceller, playing: next, heard: heardNext)) - loudness(heardNext), -15)
    }

    func testYouAreNot() {
        let canceller = EchoCanceller()
        let buddy = babble(seconds: 2.4, seed: 11), echo = echo(of: buddy, loudness: 0.8), you = babble(seconds: 0.8, seed: 5).map { $0 * 0.25 }
        let start = 24_000
        var heard = echo
        for index in you.indices { heard[start + index] += you[index] }
        let left = clean(canceller, playing: buddy, heard: heard)
        let wrong = you.indices.map { left[start + $0] - you[$0] }
        XCTAssertLessThan(loudness(you) - loudness(echo[start..<start + you.count]), -9, "Buddy is much louder at the microphone")
        XCTAssertGreaterThan(loudness(you) - loudness(wrong), 6, "and you are much louder once it's taken out")
    }

    /// Only you open the way to the recognizer, not what is left of Buddy.
    func testKnowsYouFromWhatIsLeftOfBuddy() {
        let canceller = EchoCanceller(), size = EchoCanceller.block
        let buddy = babble(seconds: 3, seed: 11), you = babble(seconds: 0.8, seed: 5).map { $0 * 0.25 }, start = 32_000
        var heard = echo(of: buddy, loudness: 0.8).map { tanh($0 * 1.5) / 1.5 }
        for index in you.indices { heard[start + index] += you[index] }
        var leftover = Leftover(), gate = VoiceGate(), began: [Double] = []
        for index in stride(from: 0, to: heard.count - size + 1, by: size) {
            let playing = Array(buddy[index..<index + size]), before = Array(heard[index..<index + size]), after = canceller.remove(playing, from: before)
            let (loudness, allowed) = leftover.measure(playing: playing, before: before, after: after)
            if gate.hear(loudness, for: Double(size) / EchoCanceller.rate, allowed: allowed) == .began { began.append(Double(index) / EchoCanceller.rate) }
        }
        XCTAssertEqual(began.count, 1, "\(began)")
        XCTAssertEqual(began.first ?? 0, 2.2, accuracy: 0.3)
    }

    func testSilenceStaysAsItIs() {
        let canceller = EchoCanceller(), you = babble(seconds: 0.2, seed: 5)
        let left = clean(canceller, playing: [Float](repeating: 0, count: you.count), heard: you)
        XCTAssertEqual(zip(left, you).map { abs($0 - $1) }.max() ?? 1, 0, accuracy: 1e-6)
    }

    func testKnowsWhatWasPlayingWhen() {
        let sound = PlayedSound()
        let id = sound.begin([1, 2, 3, 4, 5, 6, 7, 8], at: 100)
        let tick = 1 / PlayedSound.rate
        XCTAssertEqual(sound.samples(from: 100 - 2 * tick, count: 4), [0, 0, 1, 2])
        XCTAssertEqual(sound.samples(from: 100 + 6 * tick, count: 4), [7, 8, 0, 0])
        sound.correct(id, start: 100 + tick)
        XCTAssertEqual(sound.samples(from: 100, count: 3), [0, 1, 2])
        sound.end(id, at: 100 + 4 * tick)
        XCTAssertEqual(sound.samples(from: 100, count: 6), [0, 1, 2, 3, 0, 0], "you cut in")
        XCTAssertEqual(sound.samples(from: 500, count: 2), [0, 0])
        XCTAssertEqual(sound.samples(from: 1, count: 2), [0, 0])
    }

    func testTheLightFollowsTheVoice() {
        var light = VoiceLight()
        for _ in 0..<4 { _ = light.follow(1, for: 1.0 / 30) }
        XCTAssertGreaterThan(light.brightness, 0.9, "up with the word")
        _ = light.follow(0, for: 1.0 / 30)
        XCTAssertGreaterThan(light.brightness, 0.6, "down gently")
        for _ in 0..<30 { _ = light.follow(0, for: 1.0 / 30) }
        XCTAssertLessThan(light.brightness, 0.01)
        XCTAssertEqual(VoiceLight.loudness(decibels: -160), 0)
        XCTAssertEqual(VoiceLight.loudness(decibels: 0), 1)

        let start = Date()
        let long = WordSwell(began: start, letters: 11), short = WordSwell(began: start, letters: 2)
        XCTAssertGreaterThan(long.loudness(at: start.addingTimeInterval(0.2)), 0.9)
        XCTAssertLessThan(short.loudness(at: start.addingTimeInterval(0.08)), 0.7)
        XCTAssertEqual(short.loudness(at: start.addingTimeInterval(0.4)), 0, "between words")
    }

    /// Passes on what the voice reports, and keeps how bright each word made the light.
    private final class Listener: NSObject, AVSpeechSynthesizerDelegate {
        let follower = WordFollower()
        var words: [Float] = []
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance) {
            follower.speechSynthesizer(synthesizer, willSpeakRangeOfSpeechString: range, utterance: utterance)
            words.append([0.06, 0.12, 0.2, 0.3].map { follower.loudness(at: Date().addingTimeInterval($0)) }.max() ?? 0)
        }
    }

    /// The Mac's voice really says a sentence, on the build machine only.
    func testTheMacsVoiceTellsItsWords() throws {
        guard ProcessInfo.processInfo.environment["GOLDENNOTCH_E2E"] == "1" else { throw XCTSkip("speaks out loud") }
        let voice = AVSpeechSynthesizer(), listener = Listener()
        voice.delegate = listener
        voice.speak(BuddyVoice.utterance("Drag the brightness slider to the right."))
        let end = Date().addingTimeInterval(8)
        while Date() < end, listener.words.isEmpty || voice.isSpeaking { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertGreaterThanOrEqual(listener.words.count, 6, "seven words")
        XCTAssertGreaterThan(listener.words.min() ?? 0, 0.3, "each one lights up")
        XCTAssertGreaterThan(listener.words.max() ?? 0, 0.8, "\"brightness\" more than \"to\"")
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
