import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine

/// Buddy: ask Claude about what's on your screen, by voice (push-to-talk) or by typing.
/// Inspired by Clicky (github.com/farzaa/clicky, MIT); written from scratch for GoldenNotch.
///
/// Off by default. When you ask something, and only then, it sends to Anthropic:
/// your question as text, a screenshot of the display under your pointer (if that option is on),
/// and the last few questions and answers of the current chat. Voice is transcribed on this Mac.
@MainActor
final class BuddyController: NSObject, ObservableObject {
    enum Phase: Equatable {
        case idle
        case listening
        case thinking
        case answering
    }

    struct Turn: Identifiable, Equatable {
        let id = UUID()
        let isUser: Bool
        var text: String
        var usedScreen = false
        /// The app the question was about, shown under the question.
        var appName: String?
        var bundleID: String?
        var appVersion: String?
        /// On an answer: its steps were saved to the app's guide.
        var savedAsRecipe = false
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var turns: [Turn] = []
    @Published private(set) var transcript = ""
    @Published private(set) var notice: String?
    @Published private(set) var isCapturingScreen = false
    /// True while Buddy reads the front window's controls and menus (layer 2, opt-in).
    @Published private(set) var isReadingWindow = false
    /// A walkthrough in progress: Buddy shows one step at a time and moves on when you click it.
    @Published private(set) var walkthrough: Walkthrough?

    struct Walkthrough: Equatable {
        var steps: [Step]
        var index: Int
        var current: Step { steps[index] }

        struct Step: Equatable {
            let text: String
            let label: String
            /// AppKit screen coordinates.
            let point: CGPoint
            let screenFrame: CGRect
            /// The control's own outline on screen, when Claude named one from the window's list.
            var frame: CGRect?
        }
    }
    @Published private(set) var hasAPIKey = false

    /// Something Buddy won't do without your yes: a message to send, a file to delete.
    @Published private(set) var review: String?
    private var answerReview: ((Bool) -> Void)?
    /// You're using the Mac, so Buddy is waiting its turn.
    @Published private(set) var isWaitingForYou = false
    /// Buddy listens all the time and answers when you stop talking, until you turn it off.
    @Published private(set) var handsFree = false
    /// The microphone is on for Buddy.
    @Published private(set) var isHearing = false
    /// Buddy waits for its name, all day. Nothing is sent until it hears it.
    @Published private(set) var isOnCall = false

    /// Music and volume, for the things Buddy does at once without Claude.
    var onMedia: ((QuickCommand.Media) -> Void)?
    var onVolume: ((QuickCommand.Volume) -> Void)?

    /// Asks the notch to open on the Buddy tab.
    var onShowPanel: (() -> Void)?
    /// Called when an answer finishes, so the notch can stay open long enough to read it.
    var onAnswered: (() -> Void)?

    var isBusy: Bool { phase != .idle }

    /// Talking, working on an answer, or walking you through steps: what Escape stops.
    var canBeStopped: Bool {
        isSpeaking || phase == .thinking || phase == .answering || walkthrough != nil || controlling || DrawingBoard.shared.isShowing
    }

    private var isSpeaking: Bool { synthesizer.isSpeaking || MacVoice.shared.isSpeaking || ElevenLabsVoice.shared.isSpeaking || KokoroVoice.shared.isSpeaking }

    /// Escape: stops the voice, any answer still coming and the pointer on screen.
    func stopForEscape() {
        cancel()
        // The next thing you say is a new request, not an answer to what was just stopped.
        controlSession = nil
        overlay.hide()
        DrawingBoard.shared.clear()
        // Whatever is said next isn't a follow-up.
        conversation.end()
    }

    /// Control-Option-B turns hands-free on and off.
    static let handsFreeHotKeyID: UInt32 = 1

    private let speech = SpeechInput()
    private let hold = ModifierHold()
    /// Command and Option work as talk keys too: both pairs sit under the same two fingers.
    private let commandHold = ModifierHold(keys: [.maskCommand, .maskAlternate])
    private let synthesizer = AVSpeechSynthesizer()
    private let wordFollower = WordFollower()
    private let overlay = PointerOverlay()
    private var walkMonitors: [Any] = []
    private let session: URLSession
    private var task: Task<Void, Never>?
    private var lastExchange = Date.distantPast
    private var waitingForFinalTranscript = false

    private typealias CaptureTarget = ComputerInput.Geometry

    /// Buddy is using the mouse and keyboard for you right now.
    @Published private(set) var controlling = false
    private var controlSession: ComputerSession?
    private let takeover = Takeover()

    override init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 90
        session = URLSession(configuration: config)
        super.init()
        synthesizer.delegate = wordFollower
        over.onHeard = { [weak self] number, words, isFinal in self?.overHeard(number, words, isFinal: isFinal) }
        hasAPIKey = Keychain.exists(account: Keychain.apiKeyAccount)
        AppContext.startTracking()
        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyPressed(_:)), name: HotKeyCenter.pressed, object: nil)
        for keys in [hold, commandHold] {
            keys.onBegin = { [weak self] in self?.startListening() }
            keys.onEnd = { [weak self] in
                guard let self, self.phase == .listening else { return }
                self.finishListening()
            }
            keys.onCancel = { [weak self] in
                guard let self, self.phase == .listening else { return }
                // A shortcut, not a question: a job that is running carries on.
                if self.controlling { self.dropListening() } else { self.cancel() }
            }
        }
        takeover.onUse = { [weak self] in
            guard let self, self.controlling, self.review == nil, !self.isWaitingForYou else { return }
            self.isWaitingForYou = true
            self.setLastAnswer("Paused while you use the Mac")
        }
        updateHotKey()
    }

    // MARK: Settings

    /// Watches for Control and Option held together, only while Buddy is turned on.
    func updateHotKey() {
        if Prefs.buddyEnabled {
            hold.start()
            commandHold.start()
            HotKeyCenter.shared.register(id: Self.handsFreeHotKeyID, keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(controlKey | optionKey))
            if !SnapshotMode.isActive { AppFinder.warmUp() }
        } else {
            HotKeyCenter.shared.unregister(id: Self.handsFreeHotKeyID)
            endHandsFree()
            hold.stop()
            commandHold.stop()
            cancel()
        }
        updateOnCall()
    }

    func refreshKeyState() {
        hasAPIKey = Keychain.exists(account: Keychain.apiKeyAccount)
        if hasAPIKey { notice = nil }
        updateOnCall()
    }

    // MARK: Always on

    private let room = RoomListener()
    /// Locked or asleep: nobody is talking to Buddy, so the microphone is off.
    private var isAway = false
    private var isWatchingAway = false
    /// Until then you can go on without saying the name again.
    private var conversation = RoomConversation()
    private var followTimer: Timer?

    /// Starts or stops waiting for the name, to match the setting, the key, the permissions and whether you're there.
    func updateOnCall() {
        let wanted = Prefs.buddyEnabled && Prefs.buddyAlwaysOn && hasAPIKey && !SnapshotMode.isActive
        if wanted { watchForAway() }
        guard wanted, !isAway, SpeechInput.hasPermissions else {
            guard isOnCall else { return }
            isOnCall = false
            room.stop()
            stopListeningOver()
            followTimer?.invalidate()
            followTimer = nil
            if phase == .listening, !isHearing {
                transcript = ""
                settle()
            }
            return
        }
        guard !isOnCall else { return }
        room.onHeard = { [weak self] number, words, isFinal in self?.roomHeard(number, words, isFinal: isFinal) }
        room.onFailure = { [weak self] reason in self?.sayOnce(reason) }
        guard room.start(hints: SpeechInput.hints(frontApp: nil)) else {
            sayOnce("On-device speech recognition isn't available on this Mac, so Buddy can't listen for its name.")
            return
        }
        isOnCall = true
        refreshEars()
    }

    private var said: Set<String> = []
    /// It tries again by itself, so telling you every time would only be noise.
    private func sayOnce(_ reason: String) {
        guard said.insert(reason).inserted else { return }
        Log.warn("buddy", reason)
        showNotice(reason)
    }

    /// The switch in Settings and the menu: asks for the microphone the first time.
    func setAlwaysOn(_ on: Bool) {
        said = []
        UserDefaults.standard.set(on, forKey: Prefs.Extra.buddyAlwaysOn)
        if on, !SpeechInput.hasPermissions {
            if SpeechInput.wasDenied {
                showNotice("Buddy can't hear you: turn on GoldenNotch under System Settings, Privacy & Security, Microphone and Speech Recognition.")
            } else {
                SpeechInput.requestPermissions { _ in Task { @MainActor [weak self] in self?.updateOnCall() } }
            }
        }
        updateOnCall()
    }

    private func watchForAway() {
        guard !isWatchingAway else { return }
        isWatchingAway = true
        let lock = DistributedNotificationCenter.default()
        lock.addObserver(self, selector: #selector(leftTheMac), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        lock.addObserver(self, selector: #selector(cameBack), name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
        let mac = NSWorkspace.shared.notificationCenter
        mac.addObserver(self, selector: #selector(leftTheMac), name: NSWorkspace.willSleepNotification, object: nil)
        // An open microphone keeps the Mac from going to sleep by itself, so a dark screen has to be enough.
        mac.addObserver(self, selector: #selector(leftTheMac), name: NSWorkspace.screensDidSleepNotification, object: nil)
        // Somebody else's turn on this Mac.
        mac.addObserver(self, selector: #selector(leftTheMac), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        mac.addObserver(self, selector: #selector(wokeUp), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        mac.addObserver(self, selector: #selector(wokeUp), name: NSWorkspace.didWakeNotification, object: nil)
        mac.addObserver(self, selector: #selector(wokeUp), name: NSWorkspace.screensDidWakeNotification, object: nil)
    }

    @objc private func leftTheMac() {
        isAway = true
        updateOnCall()
    }

    @objc private func cameBack() {
        isAway = false
        updateOnCall()
    }

    /// With a password the screen is still locked, and the unlock that follows says so.
    @objc private func wokeUp() {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let isLocked = (session?["CGSSessionScreenIsLocked"] as? Bool) ?? false
        let isInFront = (session?["kCGSSessionOnConsoleKey"] as? Bool) ?? true
        isAway = isLocked || !isInFront
        updateOnCall()
    }

    /// Words from the room. They go no further unless they were meant for Buddy.
    private func roomHeard(_ number: Int, _ words: String, isFinal: Bool) {
        guard isOnCall, !isHearing, !handsFree, isFinal || !words.isEmpty else { return }
        // Looked at anew each time: you may have typed something since this talking began.
        let isWorking = review == nil && (controlling || phase == .thinking || phase == .answering)
        conversation.heard(number, isWorking: isWorking)
        let now = RoomTalk.Situation(isOpen: conversation.isOpen, isWorking: isWorking && !conversation.isTheRequest, isAsking: review != nil)
        switch RoomTalk.judge(words, isFinal: isFinal, now) {
        case .drop:
            // It may have looked like the name for a moment.
            letGo()
        case .hearing(let request):
            warmUp()
            if request != transcript { lastWordsAt = Date() }
            room.setPatience(request.isEmpty ? 1 : HandsFree.pause(after: request))
            transcript = request
            if phase == .idle || controlling { phase = .listening }
            follow()
        case .called:
            warmUp()
            // It's listening now, for as long as it takes to say what you want.
            letGo()
            conversation.call()
            if phase == .idle || controlling { phase = .listening }
            follow()
        case .request(let request, let named):
            letGo()
            finishedTalking = lastWordsAt
            Log.info("buddy", named ? "Called by name" : "Heard more, without the name")
            ask(request, overheard: !named, called: true)
        }
    }

    /// Forgets what was being heard in the room.
    private func letGo() {
        guard !isHearing else { return }
        if !transcript.isEmpty { transcript = "" }
        room.setPatience(VoiceGate().patience)
        settle()
    }

    /// Done listening to the room for now.
    private func settle() {
        if phase == .listening, !isHearing { phase = controlling ? .answering : .idle }
    }

    /// The microphone stays on, but Buddy doesn't listen to itself or while you hold the talk keys.
    private func refreshEars() {
        guard isOnCall else { return }
        let deaf = isHearing || handsFree || isSpeaking || isListeningOver || Date().timeIntervalSince(spokeAt) < 0.5
        // Something has to notice when Buddy has finished talking.
        if deaf, !isHearing, !handsFree { follow() }
        guard deaf != isDeaf else { return }
        isDeaf = deaf
        room.setDeaf(deaf)
        // Whatever was being said is dropped, so nothing may wait for the rest of it.
        if deaf, !isHearing, phase == .listening {
            transcript = ""
            settle()
        }
    }
    private var isDeaf = false
    /// When the words last changed.
    private var lastWordsAt = Date()

    /// Keeps an eye on a conversation: when Buddy has finished talking, and when it's over. Nothing runs in between.
    private func follow() {
        guard isOnCall, followTimer == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.followTick() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        followTimer = timer
    }

    private func followTick() {
        if isSpeaking { spokeAt = Date() }
        if isSpeaking || ((phase == .thinking || phase == .answering) && !controlling) {
            conversation.stayOpen()
        }
        refreshEars()
        // Called, and then nothing.
        if phase == .listening, !isHearing, transcript.isEmpty, conversation.isOver() { settle() }
        guard phase == .idle, !isDeaf, conversation.isOver() else { return }
        followTimer?.invalidate()
        followTimer = nil
    }

    // MARK: Cutting in

    /// How loud Buddy's voice is, 0 to 1, many times a second while it talks; nil once it has finished.
    let voiceLevel = PassthroughSubject<Float?, Never>()
    private var voiceTimer: Timer?
    private var light = VoiceLight()
    private var isAudible = false

    /// Listens while Buddy talks, in always-on and hands-free. (With the talk keys, holding them stops Buddy.)
    private let over = RoomListener(.overBuddy)
    private var isListeningOver = false
    /// What Buddy has been saying, to tell its words from yours.
    private var saying = ""
    private var rule = CutIn(saying: "")
    /// You cut in, so the rest of this answer isn't read aloud.
    private var isHushed = false
    /// The stretch of talking in which you did, and one in which you may have.
    private var cutStretch: Int?
    private var unsure: (stretch: Int, since: Date)?

    /// Buddy starts talking, or goes on.
    private func followVoice(_ text: String) {
        spokeAt = Date()
        if voiceTimer == nil { saying = "" }
        saying += " " + BuddyVoice.spoken(text)
        rule = CutIn(saying: saying)
        if (isOnCall || handsFree) && !isListeningOver && SpeechInput.hasPermissions {
            cutStretch = nil
            unsure = nil
            isListeningOver = over.start(hints: SpeechInput.hints(frontApp: nil) + ["wait", "stop", "hold on"])
        }
        VoicePlayer.isRemembered = isListeningOver
        guard voiceTimer == nil else { return }
        light = VoiceLight()
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.voiceTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        voiceTimer = timer
    }

    private func voiceTick() {
        if isSpeaking {
            spokeAt = Date()
            let loudness = KokoroVoice.shared.loudness ?? ElevenLabsVoice.shared.loudness ?? MacVoice.shared.loudness
                ?? (synthesizer.isSpeaking ? wordFollower.loudness : nil)
            // The voice may still be being made: no light before the first sound.
            if loudness != nil {
                if !isAudible, let done = finishedTalking {
                    Log.info("buddy", String(format: "Heard %.1f s after you finished talking", Date().timeIntervalSince(done)))
                    finishedTalking = nil
                }
                isAudible = true
            }
            if isAudible { voiceLevel.send(light.follow(loudness ?? 0, for: 1 / 30)) }
            // "Stop", and nothing since that says otherwise.
            if let unsure, cutStretch != unsure.stretch, Date().timeIntervalSince(unsure.since) > 0.3 { cutIn(at: unsure.stretch) }
            return
        }
        let silence = Date().timeIntervalSince(spokeAt)
        guard silence > 0.35 else { return }
        if isAudible {
            isAudible = false
            voiceLevel.send(nil)
        }
        // You're in the middle of what you cut in with. Otherwise the usual microphone takes over again.
        if isListeningOver, cutStretch != nil || unsure != nil, over.isHearing, silence < 30 { return }
        stopListeningOver()
        voiceTimer?.invalidate()
        voiceTimer = nil
    }

    private func stopListeningOver() {
        guard isListeningOver else { return }
        isListeningOver = false
        VoicePlayer.isRemembered = false
        over.stop()
        // What was being heard won't be finished.
        if phase == .listening, !isHearing {
            transcript = ""
            settle()
        }
        refreshEars()
    }

    /// Somebody is talking over Buddy: silence, at once.
    private func cutIn(at stretch: Int) {
        Log.info("buddy", "You cut in")
        cutStretch = stretch
        isHushed = true
        quiet()
    }

    /// Words heard while Buddy talks, perhaps Buddy's own.
    private func overHeard(_ number: Int, _ words: String, isFinal: Bool) {
        guard isListeningOver, !isHearing else { return }
        let cut = rule.cut(in: words)
        if cut == nil || unsure?.stretch != number { unsure = nil }
        if let cut, cutStretch != number {
            if !cut.isNamed, unsure == nil {
                // Buddy hasn't made a sound yet: talk in the room, as if it were still thinking.
                if !isAudible, case .quiet = cut {} else if !isAudible { return }
                // The name is clear at once. Anything else has to last: until the next result, or for a moment.
                if !isFinal {
                    unsure = (number, Date())
                    return
                }
            }
            cutIn(at: number)
        }
        guard cutStretch == number else { return }
        guard isFinal else {
            if case .request(let request, _)? = cut, review == nil {
                over.setPatience(HandsFree.pause(after: request))
                transcript = request
                if phase == .idle || controlling { phase = .listening }
                follow()
            }
            return
        }
        letGo()
        stopListeningOver()
        // In the middle of a job, or while Buddy waits for a yes, talk without the name may only silence it.
        let isStrict = !handsFree && (controlling || review != nil)
        switch cut {
        case .quiet(let said, let named)?:
            if named || !isStrict || QuickCommand.parse(said) == .stop { stopForEscape() }
        case .wait(let named)?:
            guard named || !isStrict else { return }
            // Listening, for as long as it takes to say what you want.
            conversation.call()
            if !handsFree, phase == .idle || controlling { phase = .listening }
            follow()
        case .request(let request, let named)?:
            // Never a yes while Buddy is still asking: it could be its own "send it?", misheard. Say it again now that it's quiet.
            if review != nil, ActionGuard.answer(request) == true {
                conversation.stayOpen()
                follow()
                return
            }
            let now = RoomTalk.Situation(isOpen: true, isWorking: controlling && !handsFree, isAsking: review != nil)
            guard case .request(let text, _) = RoomTalk.judge(named ? "Buddy, \(request)" : request, isFinal: true, now) else { return }
            ask(text, overheard: !named, called: true)
        case nil:
            break
        }
    }

    // MARK: Voice

    @objc private func hotKeyPressed(_ note: Notification) {
        guard (note.userInfo?["id"] as? UInt32) == Self.handsFreeHotKeyID else { return }
        toggleHandsFree()
    }

    func toggleListening() {
        if isHearing {
            finishListening()
        } else {
            startListening()
        }
    }

    func startListening() {
        guard Prefs.buddyEnabled else { return }
        hasAPIKey = Keychain.exists(account: Keychain.apiKeyAccount)
        guard hasAPIKey else {
            Log.warn("buddy", "Not listening: no API key")
            notice = "Add your Claude API key in Settings, Buddy, first."
            onShowPanel?()
            return
        }
        guard SpeechInput.hasPermissions else {
            if SpeechInput.wasDenied {
                Log.warn("buddy", "Not listening: microphone or speech recognition is turned off for GoldenNotch")
                notice = "Buddy can't hear you: turn on GoldenNotch under System Settings, Privacy & Security, Microphone and Speech Recognition, then try again."
            } else {
                Log.info("buddy", "Asking for microphone and speech recognition")
                notice = "Allow the microphone and speech recognition when macOS asks, then try again."
                SpeechInput.requestPermissions { _ in }
            }
            onShowPanel?()
            return
        }
        if controlling || review != nil {
            // You have something to add: it waits, or keeps going hands-free, but doesn't stop.
            // What you said a moment ago may still be on its way; it goes first.
            if waitingForFinalTranscript { completeListening() }
            quiet()
            speech.stop()
        } else if handsFree {
            // Only the microphone again: steps or an error on screen stay.
            dropListening()
        } else {
            cancel()
        }
        stopListeningOver()
        if isOnCall {
            // One recognizer at a time.
            isDeaf = true
            room.setDeaf(true)
            letGo()
        }
        do {
            try? FileManager.default.removeItem(at: Self.recordingURL)
            let hints = SpeechInput.hints(frontApp: NSWorkspace.shared.frontmostApplication?.localizedName)
            try speech.start(hints: hints, recordTo: handsFree ? nil : Self.recordingURL) { [weak self] text, isFinal in
                Task { @MainActor in
                    self?.speechUpdate(text: text, isFinal: isFinal)
                }
            }
            transcript = ""
            if !handsFree { notice = nil }
            isHearing = true
            heardAt = Date()
            // Hands-free there is nothing to show until you say something, and the music can stay up.
            if !handsFree {
                phase = .listening
                ListeningQuiet.lower()
            }
            refreshEars()
            if !handsFree { warmUp() }
            Log.info("buddy", handsFree ? "Listening, hands-free" : "Listening")
            // A hold that never ends (a missed key release) must not leave the microphone open.
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(listeningTimedOut), object: nil)
            if !handsFree { perform(#selector(listeningTimedOut), with: nil, afterDelay: 60) }
        } catch {
            Log.error("buddy", "Couldn't start listening: \(error.localizedDescription)")
            notice = "Buddy couldn't start listening: \(error.localizedDescription)"
            endHandsFree()
            refreshEars()
            onShowPanel?()
        }
    }

    // MARK: Hands-free

    private var handsFreeTimer: Timer?
    /// When you last said something, or the microphone last came on.
    private var heardAt = Date()
    private var talkedAt = Date()
    private var spokeAt = Date.distantPast

    func toggleHandsFree() {
        if handsFree {
            endHandsFree()
            return
        }
        guard Prefs.buddyEnabled else { return }
        quiet()
        notice = nil
        handsFree = true
        talkedAt = Date()
        startListening()
        // No key or no microphone: `startListening` has said why.
        guard isHearing else {
            handsFree = false
            return
        }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.handsFreeTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        handsFreeTimer = timer
        Log.info("buddy", "Hands-free on")
    }

    func endHandsFree() {
        guard handsFree else { return }
        handsFree = false
        handsFreeTimer?.invalidate()
        handsFreeTimer = nil
        if isHearing { dropListening() }
        if !isOnCall { stopListeningOver() }
        refreshEars()
        Log.info("buddy", "Hands-free off")
    }

    private func handsFreeTick() {
        guard handsFree else { return }
        if isSpeaking { spokeAt = Date() }
        // Three quiet minutes count from the end of whatever Buddy was doing.
        if isSpeaking || controlling || phase == .thinking || phase == .answering { talkedAt = Date() }
        if isHearing {
            guard !waitingForFinalTranscript else { return }
            if !transcript.isEmpty {
                if Date().timeIntervalSince(heardAt) >= HandsFree.pause(after: transcript) { finishListening() }
            } else if Date().timeIntervalSince(talkedAt) > HandsFree.givesUpAfter {
                endHandsFree()
                QuickTools.note("Hands-free off", symbol: "mic.slash", detail: "Nothing said for a while. ⌃⌥B turns it back on.")
            }
            return
        }
        // Not while Buddy is talking, or in the echo of it: it would hear itself.
        guard Date().timeIntervalSince(spokeAt) > 0.5, !isListeningOver, phase == .idle || controlling else { return }
        startListening()
        // The microphone went away or was turned off: say so once, not five times a second.
        if !isHearing { endHandsFree() }
    }

    /// Turns the microphone off without asking anything.
    private func dropListening() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(listeningTimedOut), object: nil)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(completeListening), object: nil)
        waitingForFinalTranscript = false
        speech.stop()
        ListeningQuiet.restore()
        transcript = ""
        isHearing = false
        refreshEars()
        if phase == .listening { phase = controlling ? .answering : .idle }
    }

    /// Stops any voice, and nothing else.
    private func quiet() {
        synthesizer.stopSpeaking(at: .immediate)
        MacVoice.shared.stop()
        ElevenLabsVoice.shared.stop()
        KokoroVoice.shared.stop()
    }

    @objc private func listeningTimedOut() {
        guard phase == .listening else { return }
        Log.warn("buddy", "Still listening after 60 s; finishing")
        finishListening()
    }

    /// What you last said to Buddy, as a sound file: replaced each time, in the temporary folder.
    static var recordingURL: URL { FileManager.default.temporaryDirectory.appendingPathComponent("goldennotch-buddy-heard.wav") }

    func finishListening() {
        guard isHearing, !waitingForFinalTranscript else { return }
        // The Mac comes back up as soon as you stop talking, not after the recognizer finishes.
        ListeningQuiet.restore()
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(listeningTimedOut), object: nil)
        Log.info("buddy", "Stopped listening, \(transcript.count) characters heard so far")
        speech.finish()
        finishedTalking = heardAt
        waitingForFinalTranscript = true
        // Give the recognizer a moment to finalize the last words: longer if you were still saying them.
        let isSettled = Date().timeIntervalSince(heardAt) > 0.7
        perform(#selector(completeListening), with: nil, afterDelay: isSettled ? 0.35 : 1.2)
    }

    private func speechUpdate(text: String?, isFinal: Bool) {
        guard isHearing else { return }
        if let text, !text.isEmpty, text != transcript {
            transcript = text
            heardAt = Date()
            talkedAt = heardAt
            if handsFree, phase == .idle || controlling { phase = .listening }
        }
        guard isFinal else { return }
        if waitingForFinalTranscript {
            completeListening()
        } else if handsFree {
            // The recognizer ends a long quiet stretch by itself; the timer starts it again.
            if transcript.isEmpty { dropListening() } else { finishListening() }
        }
    }

    @objc private func completeListening() {
        guard waitingForFinalTranscript else { return }
        waitingForFinalTranscript = false
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(completeListening), object: nil)
        speech.stop()
        ListeningQuiet.restore()
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        transcript = ""
        isHearing = false
        refreshEars()
        guard !text.isEmpty else {
            phase = controlling ? .answering : .idle
            guard !handsFree, !controlling else { return }
            Log.warn("buddy", "Heard nothing")
            notice = "Didn't hear anything. Keep Control and Option (or Command and Option) held while you talk, and check the microphone under System Settings, Sound, Input."
            onShowPanel?()
            return
        }
        phase = controlling ? .answering : .idle
        Log.info("buddy", "Asking a spoken question (\(text.count) characters)")
        ask(text, overheard: handsFree)
    }

    // MARK: Asking

    func newChat() {
        cancel()
        turns.removeAll()
        notice = nil
        overlay.hide()
        DrawingBoard.shared.clear()
    }

    func cancel() {
        endWalkthrough()
        task?.cancel()
        task = nil
        stopListeningOver()
        dropListening()
        if controlling {
            Log.info("buddy", "Control stopped")
            setLastAnswer("Stopped")
        }
        endControl()
        finishReview(false)
        isCapturingScreen = false
        isReadingWindow = false
        quiet()
        if let last = turns.last, !last.isUser, last.text.isEmpty {
            turns.removeLast()
        }
        phase = .idle
    }

    /// Shows a short message in the Buddy tab.
    func showNotice(_ message: String) {
        notice = message
        onShowPanel?()
    }

    /// Asks a question. With `attachedImage` (a JPEG, for example an area you circled), that picture is sent
    /// instead of a screenshot of the whole display.
    /// `overheard`: it was heard hands-free, so it may not have been meant for Buddy. `called`: it came after
    /// the name, which people also use for each other.
    func ask(_ question: String, attachedImage: Data? = nil, overheard: Bool = false, called: Bool = false) {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, Prefs.buddyEnabled else { return }
        conversation.asked()
        follow()
        if attachedImage == nil {
            if review != nil || controlling { return tell(text, overheard: overheard) }
            // "Save", as the answer to "Save it or discard it?", isn't Command-S.
            let isAnswer = controlSession.map { $0.awaitingReply && Date().timeIntervalSince($0.lastActivity) < 180 } ?? false
            if let command = QuickCommand.parse(text), !isAnswer || command == .stop, doAtOnce(command, said: text) { return }
        }
        guard let apiKey = Keychain.read(account: Keychain.apiKeyAccount) else {
            hasAPIKey = Keychain.exists(account: Keychain.apiKeyAccount)
            Log.warn("buddy", hasAPIKey ? "The API key is saved but the Keychain wouldn't hand it over" : "No API key")
            notice = hasAPIKey
                ? "Your Claude API key is saved, but macOS didn't let GoldenNotch read it. Try again and choose Always Allow, or paste the key again in Settings, Buddy."
                : "Add your Claude API key in Settings, Buddy, first."
            onShowPanel?()
            return
        }
        cancel()

        // Start fresh if the last exchange was a while ago.
        if Date().timeIntervalSince(lastExchange) > 15 * 60 { turns.removeAll() }
        let history = historyMessages()
        turns.append(Turn(isUser: true, text: text))
        phase = .thinking
        notice = nil

        // It asked "shall I send it?" a moment ago: this is the answer.
        if Prefs.buddyControl, attachedImage == nil, let waiting = controlSession, waiting.awaitingReply,
           Date().timeIntervalSince(waiting.lastActivity) < 180 {
            // An "okay" to somebody else in the room is no answer.
            if overheard, ActionGuard.answer(text) == true, ActionGuard.answer(text, overheard: true) == nil {
                turns.removeLast()
                phase = .idle
                return
            }
            turns.append(Turn(isUser: false, text: ""))
            phase = .answering
            let heard = overheard ? ComputerSession.overheard(text) : text
            task = Task { [weak self] in await self?.control(waiting, text: heard, isReply: true) }
            return
        }
        controlSession = nil
        DrawingBoard.shared.clear()

        let target = (Prefs.buddyIncludeScreen && attachedImage == nil) ? captureTarget(sharp: true) : nil
        let app = Prefs.buddyAppContext ? AppContext.current(includeTitle: Prefs.buddyWindowTitle) : nil
        if let index = turns.indices.last {
            turns[index].appName = app?.name
            turns[index].bundleID = app?.bundleID
            turns[index].appVersion = app?.version
        }
        // Reading the window is opt-in, needs Accessibility and never touches apps on the ignore list.
        var readTarget: (pid: pid_t, name: String)?
        if Prefs.buddyReadWindow, attachedImage == nil, AXIsProcessTrusted(), let front = AppContext.frontApp(),
           !(front.bundleIdentifier.map { Prefs.clipboardIgnoredApps.contains($0) } ?? false) {
            readTarget = (front.processIdentifier, front.localizedName ?? "this app")
        }
        let model = ClaudeAPI.resolve(Prefs.buddyModel, question: text)
        Log.info("buddy", "Model: \(model)\(Prefs.buddyModel == ClaudeAPI.autoModel ? " (picked automatically)" : "")")
        if attachedImage != nil { onShowPanel?() }
        task = Task { [weak self] in
            await self?.run(question: text, history: history, apiKey: apiKey, model: model, target: target,
                            attachedImage: attachedImage, app: app, readTarget: readTarget, overheard: overheard || called)
        }
    }

    // MARK: Without Claude

    /// Does a simple command right away. False when it has to go to Claude after all.
    private func doAtOnce(_ command: QuickCommand, said: String) -> Bool {
        switch command {
        case .stop, .clearDrawings:
            stopForEscape()
            return true
        case .stopListening:
            // Without either there is nothing to stop, so it was a question.
            return stopListening(said: said)
        default: break
        }
        guard Prefs.buddyQuickCommands, !command.usesInput || (Prefs.buddyControl && AXIsProcessTrusted()) else { return false }
        if case .open(let name) = command, AppFinder.url(for: name) == nil { return false }
        cancel()
        Log.info("buddy", "Done without Claude")
        Task { [weak self] in
            // Typed in the notch: the app in front needs the keyboard back first.
            if command.usesInput { await self?.handBackKeyboard() }
            let done = await self?.perform(command) ?? ""
            QuickTools.note(done, symbol: "sparkles", detail: nil)
            // "Scroll down." "Again."
            self?.conversation.stayOpen()
            self?.follow()
        }
        return true
    }

    /// "Stop listening" ends hands-free and turns always-on off. "That's all" only ends the conversation: with
    /// always-on, Buddy waits for its name again. False when neither was on.
    private func stopListening(said: String) -> Bool {
        guard handsFree || isOnCall else { return false }
        endHandsFree()
        conversation.end()
        if Prefs.buddyAlwaysOn, QuickCommand.plain(said).contains("stop listening") {
            setAlwaysOn(false)
            QuickTools.note("Not listening", symbol: "mic.slash", detail: "Turn it back on in the menu bar menu or in Settings, Buddy.")
        }
        return true
    }

    private func perform(_ command: QuickCommand) async -> String {
        switch command {
        case .open(let name):
            return await AppFinder.open(name) ?? "Couldn't open \(name)"
        case .type(let words):
            await ComputerInput.type(words)
            return "Typed"
        case .scroll(let direction, let amount):
            ComputerInput.scroll(direction: direction, amount: amount)
            return direction == "up" ? "Up" : direction == "down" ? "Down" : direction == "left" ? "Left" : "Right"
        case .key(let keys, let said):
            guard let key = ComputerInput.keyPress(keys) else { return said }
            await ComputerInput.press(code: key.code, flags: key.flags)
            return said
        case .place(let layout):
            guard let app = AppContext.frontApp(), WindowSnapper.place(layout, app: app) else { return "That window can't be moved" }
            return layout.title
        case .media(let action):
            onMedia?(action)
            switch action {
            case .play: return "Playing"
            case .pause: return "Paused"
            case .next: return "Next"
            case .previous: return "Previous"
            }
        case .volume(let change):
            onVolume?(change)
            return change == .mute ? "Muted" : "Volume"
        case .stop, .stopListening, .clearDrawings:
            return ""
        }
    }

    /// Closes the notch if it has the keyboard, and waits until it has let go.
    private func handBackKeyboard() async {
        guard ClipboardPaster.panelHasKeyboard else { return }
        NotificationCenter.default.post(name: .buddyNeedsKeyboard, object: nil)
        for _ in 0..<20 where ClipboardPaster.panelHasKeyboard { try? await Task.sleep(nanoseconds: 50_000_000) }
        try? await Task.sleep(nanoseconds: 80_000_000)
    }

    private func run(question: String, history: [[String: Any]], apiKey: String, model: String, target: CaptureTarget?,
                     attachedImage: Data?, app: AppContext?, readTarget: (pid: pid_t, name: String)?, overheard: Bool) async {
        // The picture of the screen is taken while the rest is being gathered.
        async let picture = attachedImage == nil ? takePicture(of: target) : nil
        var snapshot: WindowReader.Snapshot?
        if let readTarget {
            isReadingWindow = true
            snapshot = await Task.detached(priority: .userInitiated) {
                WindowReader.read(pid: readTarget.pid, appName: readTarget.name)
            }.value
            isReadingWindow = false
        }
        guard !Task.isCancelled else { return }
        // The app's guide, built on first use. Never for apps on the ignore list.
        var guide: String?
        if Prefs.buddyGuides, let app, let bundleID = app.bundleID, !Prefs.clipboardIgnoredApps.contains(bundleID) {
            let menus = snapshot?.menus ?? []
            guide = await Task.detached(priority: .userInitiated) {
                AppGuides.guide(bundleID: bundleID, appName: app.name, version: app.version, appURL: app.appURL, menus: menus)
            }.value
        }
        var imageData: Data? = attachedImage
        if let shot = await picture { imageData = shot }
        guard !Task.isCancelled else { return }

        var content: [[String: Any]] = []
        if let imageData {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": "image/jpeg", "data": imageData.base64EncodedString()],
            ])
            if let index = turns.lastIndex(where: { $0.isUser }) { turns[index].usedScreen = true }
        }
        content.append(["type": "text", "text": question])
        let messages = history + [["role": "user", "content": content]]
        let usedTarget = (imageData != nil && attachedImage == nil) ? target : nil
        var system = Self.systemPrompt(imageSize: usedTarget?.pixelSize, circled: attachedImage != nil, app: app, window: snapshot)
        if let usedTarget {
            let spot = usedTarget.pixel(CGEvent(source: nil)?.location ?? .zero, primaryHeight: ComputerInput.primaryHeight)
            system += "\n\nTheir pointer is at \(Int(spot.x)), \(Int(spot.y)) in the screenshot. When they say \"this\" or \"here\", they usually mean what is under or next to the pointer. Read the screenshot closely, small text included, before you answer, and name the exact things you see."
        }
        let instructions = Prefs.buddyInstructions
        if !instructions.isEmpty { system += "\n\nTheir standing instructions for you, written by them in Settings:\n\(instructions)" }
        if overheard { system += "\n\n" + HandsFree.instructions }
        // Offered only when you turned it on and macOS lets GoldenNotch send input.
        let canControl = Prefs.buddyControl && attachedImage == nil && AXIsProcessTrusted()
        if canControl {
            system += "\n\nIf they ask you to do something on their Mac for them, call use_computer and say nothing else. If they ask a question or how to do something, answer as usual."
        } else if let missing = Self.controlBlocker(enabled: Prefs.buddyControl, circled: attachedImage != nil, accessibility: AXIsProcessTrusted()) {
            // Without this, Claude guesses which permission is missing and often names the wrong one.
            system += "\n\nYou cannot use their mouse and keyboard right now. If they ask you to do something for them, say exactly this reason and nothing about any other permission: \(missing)"
            Log.info("buddy", "Control not offered: \(missing)")
        }
        system += imageData != nil
            ? "\n\nScreen Recording is allowed and a screenshot is attached. Never tell them to allow Screen Recording."
            : "\n\nNo screenshot is attached to this question."

        do {
            let guideContext = guide.map {
                "Guide to this app, kept on their Mac by GoldenNotch: its menus, its bundled help, and recipes (steps that worked for them before). Use it when it fits; it may be out of date, and the screen wins when they disagree.\n\n" + $0
            }
            let request = try ClaudeAPI.makeRequest(
                apiKey: apiKey, model: model, system: system, cachedContext: guideContext, messages: messages,
                effort: imageData != nil ? "medium" : "low", tools: canControl ? [ClaudeAPI.useComputerTool] : []
            )
            let began = Date()
            spokenEarly = ""
            var earlyCount = 0
            let (bytes, response) = try await session.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status != 200 {
                var body = ""
                for try await line in bytes.lines {
                    body += line
                    if body.count > 8000 { break }
                }
                throw BuddyError.api(ClaudeAPI.errorMessage(status: status, body: body))
            }

            turns.append(Turn(isUser: false, text: ""))
            phase = .answering
            var full = ""
            var stopReason: String?
            var wantsControl = false
            var sent = 0, cached = 0, written = 0
            defer { Log.info("buddy", "Tokens: \(sent) sent (\(cached) from cache), \(written) written, \(model)") }
            for try await line in bytes.lines {
                if Task.isCancelled { return }
                if let used = ClaudeAPI.usage(line: line) {
                    sent = max(sent, used.sent)
                    cached = max(cached, used.cached)
                    written = max(written, used.written)
                }
                switch ClaudeAPI.parse(line: line) {
                case .text(let delta)?:
                    if full.isEmpty { Log.info("buddy", String(format: "First words after %.1f s", Date().timeIntervalSince(began))) }
                    full += delta
                    setLastAnswer(Self.visibleText(full))
                    // Start reading the first finished sentences aloud while the rest is still arriving.
                    if Prefs.buddySpeak, !isHearing, let piece = Self.readyToSpeak(Self.textBeforeTags(full), after: earlyCount) {
                        if spokenEarly.isEmpty { Log.info("buddy", String(format: "Started speaking after %.1f s", Date().timeIntervalSince(began))) }
                        let goesOn = !spokenEarly.isEmpty
                        earlyCount += piece.consumed
                        spokenEarly += (spokenEarly.isEmpty ? "" : " ") + piece.text
                        speak(piece.text, goesOn: goesOn)
                    }
                case .stop(let reason)?:
                    stopReason = reason
                case .toolUse(let name)?:
                    if name == "use_computer" { wantsControl = true }
                case .error(let message)?:
                    throw BuddyError.api(message)
                case nil:
                    break
                }
            }
            if wantsControl, full.isEmpty, captureTarget(sharp: false) == nil {
                full = "I can't see your screen yet, so I can't do that for you."
            }
            if wantsControl, canControl, let geometry = captureTarget(sharp: false) {
                let job = ComputerSession(apiKey: apiKey, model: ClaudeAPI.controlModel(Prefs.buddyModel), geometry: geometry, urlSession: session)
                controlSession = job
                await control(job, text: question, isReply: false)
                return
            }
            Log.info("buddy", String(format: "Whole answer took %.1f s", Date().timeIntervalSince(began)))
            finish(full: full, stopReason: stopReason, target: usedTarget, snapshot: snapshot)
        } catch {
            guard !Task.isCancelled else { return }
            if let last = turns.last, !last.isUser, last.text.isEmpty { turns.removeLast() }
            if let buddyError = error as? BuddyError, case .api(let message) = buddyError {
                notice = message.contains("anthropic-workspace-id")
                    ? "Your API key covers a whole organization, so Claude needs to know which workspace to use. Paste your Workspace ID in Settings, Buddy."
                    : message
            } else {
                notice = "Couldn't reach Claude: \(error.localizedDescription)"
            }
            Log.error("buddy", "Question failed: \(notice ?? "")")
            phase = .idle
            onShowPanel?()
        }
    }

    /// The display as a JPEG, or nil when it isn't to be seen, or can't be.
    private func takePicture(of target: CaptureTarget?) async -> Data? {
        guard #available(macOS 14.0, *), let target else { return nil }
        isCapturingScreen = true
        defer { isCapturingScreen = false }
        do {
            let image = try await ScreenCapture.capture(displayID: target.displayID, size: target.pixelSize)
            let data = await Task.detached(priority: .userInitiated) { ScreenCapture.jpegData(image, quality: 0.8) }.value
            Log.info("buddy", "Screenshot attached, \(Int(target.pixelSize.width)) by \(Int(target.pixelSize.height)), \((data?.count ?? 0) / 1024) KB")
            return data
        } catch {
            Log.warn("buddy", "Couldn't capture the screen: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: Being quick

    /// When you finished talking, to tell in the log how long the answer took to be heard.
    private var finishedTalking: Date?
    private var warmedUp = Date.distantPast

    /// Opens the connection to Claude while you're still talking, so the question doesn't have to wait for it.
    /// Nothing is said over it: no key, no words.
    private func warmUp() {
        guard hasAPIKey, Date().timeIntervalSince(warmedUp) > 40, let url = URL(string: "https://api.anthropic.com/") else { return }
        warmedUp = Date()
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 10
        session.dataTask(with: request).resume()
    }

    /// Why Buddy can't use the mouse and keyboard, as a sentence for Claude to pass on, or nil when it can.
    static func controlBlocker(enabled: Bool, circled: Bool, accessibility: Bool) -> String? {
        if !enabled { return "\"Let Buddy use the mouse and keyboard\" is turned off in GoldenNotch's Settings, Buddy." }
        if !accessibility { return "GoldenNotch needs Accessibility access: System Settings, Privacy & Security, Accessibility, turn on GoldenNotch (if it is already on, turn it off and on again), then quit and reopen GoldenNotch." }
        if circled { return "A circled area can only be explained, not acted on. Ask again without circling." }
        return nil
    }

    /// Runs a "do it for me" job and reports what happened.
    private func control(_ job: ComputerSession, text: String, isReply: Bool) async {
        controlling = true
        takeover.start()
        Log.info("buddy", isReply ? "Control: carrying on after your answer" : "Control: started")
        job.instructions = Prefs.buddyInstructions
        job.onStatus = { [weak self] status in
            guard let self, !self.isWaitingForYou, self.review == nil else { return }
            self.setLastAnswer(status)
        }
        job.waitForTurn = { [weak self] in try await self?.waitForTurn() ?? false }
        job.isInterrupted = { [weak self] in self?.isYours ?? true }
        job.review = { [weak self] question in await self?.ask(first: question) ?? false }
        // Asked by typing in the notch: the keyboard goes back to the app in front.
        await handBackKeyboard()
        do {
            let said = isReply ? try await job.reply(text) : try await job.run(text)
            guard !Task.isCancelled else { return }
            endControl()
            lastExchange = Date()
            setLastAnswer(said)
            // You may be in the middle of saying something.
            if !isHearing || handsFree { phase = .idle }
            Log.info("buddy", "Control: finished (\(said.count) characters). Tokens: \(job.tokensSent) sent, \(job.tokensWritten) written over \(job.requests) requests, \(job.model)")
            onAnswered?()
            if Prefs.buddySpeak, transcript.isEmpty, phase == .idle, handsFree || !isHearing { speak(said) }
        } catch {
            endControl()
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            if let last = turns.last, !last.isUser { turns.removeLast() }
            if case ComputerSession.Failure.api(let message) = error {
                notice = message
            } else {
                notice = "Couldn't reach Claude: \(error.localizedDescription)"
            }
            Log.error("buddy", "Control failed: \(notice ?? "")")
            // Still holding the keys: what you're saying becomes the next question.
            if !isHearing || handsFree { phase = .idle }
            onShowPanel?()
        }
    }

    private func endControl() {
        controlling = false
        isWaitingForYou = false
        takeover.stop()
        GhostCursor.shared.hide()
    }

    // MARK: While it works

    /// The Mac is yours: you're using it, typing in the notch, or holding the keys to talk.
    private var isYours: Bool {
        Date().timeIntervalSince(takeover.lastUse) < Takeover.rest || ClipboardPaster.panelIsTyping || (phase == .listening && !handsFree)
    }

    /// Waits until you've let go of the Mac. True when you used it, so what Buddy saw is out of date.
    private func waitForTurn() async throws -> Bool {
        var used = isWaitingForYou
        while isYours {
            used = true
            isWaitingForYou = true
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        // A click in the notch left it with the keyboard, and what Buddy types would end up there.
        await handBackKeyboard()
        isWaitingForYou = false
        try Task.checkCancellation()
        return used
    }

    /// Something said or typed while Buddy works: an answer to its question, "stop", or a change of plan.
    private func tell(_ text: String, overheard: Bool) {
        switch QuickCommand.parse(text) {
        case .stop?:
            stopForEscape()
            return
        case .stopListening? where handsFree || isOnCall:
            _ = stopListening(said: text)
            return
        case .clearDrawings?:
            DrawingBoard.shared.clear()
            return
        default: break
        }
        if review != nil, let yes = ActionGuard.answer(text, overheard: overheard) {
            finishReview(yes)
            return
        }
        // Not a yes, so it's a no to the question, with the reason.
        finishReview(false)
        guard let controlSession else { return }
        Log.info("buddy", "Control: told something new (\(text.count) characters)")
        turns.append(Turn(isUser: true, text: text))
        turns.append(Turn(isUser: false, text: "Got it"))
        phase = .answering
        controlSession.tell(text, overheard: overheard)
        NotificationCenter.default.post(name: .buddyNeedsKeyboard, object: nil)
    }

    /// Shows a question with Allow and Don't in the notch, and waits.
    private func ask(first question: String) async -> Bool {
        finishReview(false)
        let yes = await withCheckedContinuation { (waiting: CheckedContinuation<Bool, Never>) in
            answerReview = { waiting.resume(returning: $0) }
            review = question
            setLastAnswer(question)
            onShowPanel?()
            // A yes right after it's asked needs no name.
            conversation.stayOpen()
            follow()
            if Prefs.buddySpeak, !isHearing || handsFree { speak(question) }
        }
        guard yes, !Task.isCancelled else { return false }
        await handBackKeyboard()
        // The click on Allow isn't you taking over, and the notch needs a moment to get out of the way.
        try? await Task.sleep(nanoseconds: 500_000_000)
        takeover.forget()
        isWaitingForYou = false
        // Escape in that moment still counts.
        return !Task.isCancelled
    }

    func finishReview(_ yes: Bool) {
        guard let answer = answerReview else { return }
        answerReview = nil
        review = nil
        quiet()
        NotificationCenter.default.post(name: .buddyNeedsKeyboard, object: nil)
        answer(yes)
    }

    private func finish(full: String, stopReason: String?, target: CaptureTarget?, snapshot: WindowReader.Snapshot?) {
        lastExchange = Date()
        isCapturingScreen = false
        isReadingWindow = false
        Log.info("buddy", "Answer finished (\(full.count) characters, stop reason \(stopReason ?? "none"))")
        if stopReason == "refusal" {
            setLastAnswer("Claude declined to help with that one.")
            phase = .idle
            onAnswered?()
            return
        }
        // Overheard, and not meant for Buddy: as if nothing was said.
        if full.trimmingCharacters(in: .whitespacesAndNewlines) == HandsFree.notForMe {
            turns.removeLast(min(2, turns.count))
            phase = .idle
            // It wasn't talk for Buddy, so what follows isn't either.
            conversation.end()
            return
        }
        let drawn = ScreenMark.extract(from: full, element: { snapshot?.element($0)?.frame }, place: { target?.screenPoint($0) ?? $0 })
        if target != nil || snapshot != nil { DrawingBoard.shared.add(drawn.marks) }
        let parsed = Self.extractPoints(from: drawn.text)
        setLastAnswer(parsed.text.isEmpty ? "(No answer)" : parsed.text)
        phase = .idle
        onAnswered?()

        let steps: [Walkthrough.Step] = parsed.points.compactMap { resolve($0, target: target, snapshot: snapshot) }
        if steps.count > 1 {
            startWalkthrough(steps)
            if Prefs.buddySpeak, let intro = parsed.intro {
                let rest = Self.notYetSpoken(intro, spoken: spokenEarly)
                if !rest.isEmpty { speak(rest, goesOn: !spokenEarly.isEmpty) }
            }
            if Prefs.buddySpeak, !Self.notYetSpoken(steps[0].text, spoken: spokenEarly).isEmpty { speak(steps[0].text, goesOn: !spokenEarly.isEmpty) }
            return
        }
        if let step = steps.first {
            overlay.show(at: step.point, label: step.label, screenFrame: step.screenFrame, from: NSEvent.mouseLocation, around: step.frame)
        }
        if Prefs.buddySpeak {
            let rest = Self.notYetSpoken(parsed.text, spoken: spokenEarly)
            if !rest.isEmpty { speak(rest, goesOn: !spokenEarly.isEmpty) }
        }
    }

    /// What has already been read aloud while the answer was still arriving.
    private var spokenEarly = ""

    /// The answer up to the first pointing tag; only this part is read aloud early.
    static func textBeforeTags(_ text: String) -> String {
        guard let bracket = text.firstIndex(of: "[") else { return text }
        return String(text[..<bracket])
    }

    /// Whole sentences that have arrived since `after` characters: the text to say now and how many
    /// characters it uses up. Nothing until there's a sentence's worth, so "Sure." waits for more.
    static func readyToSpeak(_ text: String, after: Int) -> (text: String, consumed: Int)? {
        let fresh = Array(text.dropFirst(after))
        guard fresh.count > 1 else { return nil }
        var end: Int?
        for index in stride(from: fresh.count - 2, through: 0, by: -1)
        where ".!?".contains(fresh[index]) && fresh[index + 1].isWhitespace && !(index > 0 && fresh[index - 1].isNumber) {
            end = index
            break
        }
        guard let end else { return nil }
        let piece = String(fresh[...end]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard piece.count >= 25 else { return nil }
        return (piece, end + 1)
    }

    /// The part of `text` still to say, given what was already said (compared word by word).
    static func notYetSpoken(_ text: String, spoken: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        let said = spoken.split(whereSeparator: \.isWhitespace)
        if said.isEmpty { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if words.count >= said.count, Array(words.prefix(said.count)) == said { return words.dropFirst(said.count).joined(separator: " ") }
        if said.joined(separator: " ").contains(words.joined(separator: " ")) { return "" }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Turns a POINT tag into a spot on screen: an element's real frame when Claude named one from
    /// the Accessibility list, otherwise screenshot pixels scaled to the display.
    private func resolve(_ point: Point, target: CaptureTarget?, snapshot: WindowReader.Snapshot?) -> Walkthrough.Step? {
        switch point.target {
        case .element(let id):
            guard let element = snapshot?.element(id) else { return nil }
            let center = CGPoint(x: element.frame.midX, y: element.frame.midY)
            guard let screen = NSScreen.screens.first(where: { NSMouseInRect(center, $0.frame, false) }) else { return nil }
            return .init(text: point.text, label: point.label.isEmpty ? element.label : point.label, point: center, screenFrame: screen.frame, frame: element.frame)
        case .pixel(let px, let py):
            guard let target else { return nil }
            let x = target.frame.minX + px * target.frame.width / target.pixelSize.width
            let y = target.frame.maxY - py * target.frame.height / target.pixelSize.height
            let clamped = CGPoint(
                x: min(max(x, target.frame.minX + 4), target.frame.maxX - 4),
                y: min(max(y, target.frame.minY + 4), target.frame.maxY - 4)
            )
            return .init(text: point.text, label: point.label, point: clamped, screenFrame: target.frame)
        }
    }

    // MARK: Walkthroughs (layer 4)

    private func startWalkthrough(_ steps: [Walkthrough.Step]) {
        endWalkthrough()
        walkthrough = Walkthrough(steps: steps, index: 0)
        showCurrentStep(from: NSEvent.mouseLocation)
        // A click near the target moves on. A global mouse monitor needs no permission.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            let location = NSEvent.mouseLocation
            Task { @MainActor in self?.clicked(at: location) }
        }) { walkMonitors.append(monitor) }
        // Escape stops it. Seen globally only with Accessibility, and always while GoldenNotch is in front.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape) else { return }
            Task { @MainActor in self?.endWalkthrough() }
        }) { walkMonitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape), self?.walkthrough != nil else { return event }
            self?.endWalkthrough()
            return nil
        }) { walkMonitors.append(monitor) }
    }

    private func showCurrentStep(from start: CGPoint) {
        guard let walk = walkthrough else { return }
        let step = walk.current
        let label = "\(walk.index + 1)/\(walk.steps.count) " + (step.label.isEmpty ? "Here" : step.label)
        overlay.show(at: step.point, label: label, screenFrame: step.screenFrame, from: start, around: step.frame, persistent: true)
    }

    private func clicked(at location: CGPoint) {
        guard let walk = walkthrough else { return }
        let target = walk.current.point
        if hypot(location.x - target.x, location.y - target.y) <= 48 {
            nextStep()
        }
    }

    /// Moves to the next step, or finishes after the last one.
    func nextStep() {
        guard var walk = walkthrough else { return }
        let from = walk.current.point
        guard walk.index + 1 < walk.steps.count else {
            endWalkthrough()
            return
        }
        walk.index += 1
        walkthrough = walk
        // Give the app a moment to open the menu or sheet the last click started.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.walkthrough?.index == walk.index else { return }
            self.showCurrentStep(from: from)
            if Prefs.buddySpeak { self.speak(walk.current.text) }
        }
    }

    /// True for a finished answer to a question about an app, while guides are on.
    func canSaveRecipe(_ turn: Turn) -> Bool {
        guard Prefs.buddyGuides, !turn.isUser, !turn.text.isEmpty, phase == .idle,
              let index = turns.firstIndex(where: { $0.id == turn.id }), index > 0 else { return false }
        return turns[index - 1].isUser && turns[index - 1].bundleID != nil
    }

    /// "This worked": saves the question and its answer as a recipe in that app's guide.
    func markWorked(_ answerID: UUID) {
        guard let index = turns.firstIndex(where: { $0.id == answerID }), !turns[index].isUser, index > 0 else { return }
        let question = turns[index - 1]
        guard question.isUser, let bundleID = question.bundleID else { return }
        let answer = turns[index].text
        let name = question.appName ?? bundleID
        let version = question.appVersion
        turns[index].savedAsRecipe = true
        Task.detached(priority: .utility) {
            AppGuides.addRecipe(bundleID: bundleID, appName: name, version: version, question: question.text, answer: answer)
        }
    }

    func endWalkthrough() {
        for monitor in walkMonitors { NSEvent.removeMonitor(monitor) }
        walkMonitors.removeAll()
        if walkthrough != nil { overlay.hide() }
        walkthrough = nil
    }

    private func setLastAnswer(_ text: String) {
        guard let index = turns.indices.last, !turns[index].isUser else { return }
        turns[index].text = text
    }

    private func historyMessages() -> [[String: Any]] {
        var result: [[String: Any]] = []
        var index = 0
        while index + 1 < turns.count {
            let user = turns[index]
            let answer = turns[index + 1]
            if user.isUser, !answer.isUser, !answer.text.isEmpty {
                result.append(["role": "user", "content": user.text])
                result.append(["role": "assistant", "content": answer.text])
                index += 2
            } else {
                index += 1
            }
        }
        return Array(result.suffix(12))
    }

    /// `sharp` sends as much detail as Claude takes (for reading small text); otherwise about one pixel
    /// per point, which is plenty for clicking and costs less over many screenshots.
    private func captureTarget(sharp: Bool = false) -> CaptureTarget? {
        guard #available(macOS 14.0, *) else { return nil }
        guard ScreenAccess.allowed() else {
            notice = "Asking without the screen. To let Claude see it, \(ScreenAccess.howToAllow)."
            return nil
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        let frame = screen.frame
        var pixelSize: CGSize
        if sharp {
            let native = screen.backingScaleFactor
            let fitted = ComputerInput.fittedSize(width: Int(frame.width * native), height: Int(frame.height * native))
            pixelSize = CGSize(width: fitted.width, height: fitted.height)
        } else {
            let scale = min(1, 1568 / max(frame.width, frame.height))
            pixelSize = CGSize(width: (frame.width * scale).rounded(), height: (frame.height * scale).rounded())
        }
        return CaptureTarget(displayID: CGDirectDisplayID(number.uint32Value), frame: frame, pixelSize: pixelSize)
    }

    // MARK: Speech output (on-device)

    /// `goesOn`: more of an answer that is already being read, so not after you cut in.
    private func speak(_ text: String, goesOn: Bool = false) {
        if goesOn, isHushed { return }
        isHushed = false
        // The usual microphones are off while Buddy talks: they would take its words for yours. `over` listens instead.
        if handsFree {
            if isHearing { dropListening() }
            spokeAt = Date()
        }
        if isOnCall {
            spokeAt = Date()
            refreshEars()
            follow()
        }
        followVoice(text)
        if KokoroVoice.isOn {
            let voice = KokoroVoice.shared
            voice.onFailure = { [weak self] said, reason in
                self?.notice = "Kokoro's voice didn't work (\(reason)) so the Mac voice is reading it."
                self?.synthesizer.speak(BuddyVoice.utterance(said))
            }
            voice.speak(text)
            return
        }
        if ElevenLabsVoice.isOn {
            let voice = ElevenLabsVoice.shared
            voice.onFailure = { [weak self] said, reason in
                self?.notice = "ElevenLabs voice didn't work (\(reason)) so the Mac voice is reading it."
                self?.synthesizer.speak(BuddyVoice.utterance(said))
            }
            voice.speak(text)
            return
        }
        // Never two voices at once, whatever was turned on or off in the middle of an answer.
        if MacVoice.shared.isSpeaking || (isListeningOver && !synthesizer.isSpeaking) {
            let voice = MacVoice.shared
            voice.onFailure = { [weak self] said in
                Log.warn("buddy", "The Mac's voice gave no sound to play; reading it the plain way")
                self?.synthesizer.speak(BuddyVoice.utterance(said))
            }
            voice.speak(text)
            return
        }
        synthesizer.speak(BuddyVoice.utterance(text))
    }

    // MARK: Prompt and parsing

    static func systemPrompt(imageSize: CGSize?, circled: Bool = false, app: AppContext? = nil, window: WindowReader.Snapshot? = nil) -> String {
        var prompt = """
        You are Buddy, a friendly helper that lives in the MacBook notch of the person you're talking to. \
        They ask you questions by voice or by typing while they work on their Mac. \
        Answer conversationally and briefly, in one to four short sentences, because your reply may be read aloud. \
        Don't use markdown, bullet lists or headings unless they ask for code or a list. \
        If you're unsure what they mean, say what you'd guess and ask one short question.
        """
        if let app {
            prompt += "\n\n" + app.promptText
        }
        if let window, !window.promptText.isEmpty {
            prompt += "\n\n" + window.promptText
        }
        let elements = !(window?.elements.isEmpty ?? true)
        if circled {
            prompt += "\n\nThey circled part of their screen, and that area is attached as an image. Explain what it is and anything useful about it. Don't use any POINT tag."
        } else if imageSize != nil || elements {
            if let imageSize {
                prompt += """


                A screenshot of the display under their pointer is attached. It is \(Int(imageSize.width)) by \(Int(imageSize.height)) pixels, \
                with the origin at the top left. Use it to give specific, visual directions.
                """
            }
            prompt += "\n\nIf pointing at one thing on screen would help (a button, a menu, a field), end your reply with exactly one tag on its own line. "
            if elements {
                prompt += "To point at a control from the list above, write [POINT:el:ID:label] with its id; that is the most accurate. "
            }
            if imageSize != nil {
                prompt += "For anything else you can see in the screenshot, write [POINT:x,y:label] with pixel coordinates. "
            }
            prompt += """
            The label is two to four words. Only point at something that is actually on screen now. \
            If the task takes several clicks, you may instead give up to five steps in order: each step is one short sentence \
            on its own line, followed by its own POINT tag on the next line. GoldenNotch shows one step at a time and moves on when they click it. \
            A step can point at a menu bar item; for the command inside the menu, say its path in words, since the menu isn't open yet.

            To show several things at once (label the buttons, compare two parts, explain a chart or a layout), draw on their screen instead: \
            end your reply with one tag per line, up to \(ScreenMark.most). [DRAW:circle:left,top,right,bottom:label] rings the thing with those edges, \
            [DRAW:box:left,top,right,bottom:label] frames it, [DRAW:arrow:x,y,x,y:label] points from the first spot to the second, and \
            [DRAW:text:x,y:words] writes a few words. Numbers are screenshot pixels. For a control from the list, circle and box also take its id: \
            [DRAW:circle:el:ID:label]. A last part sets the color: yellow, blue, green, red or white, like [DRAW:box:10,20,300,60:Totals:blue]. \
            Use either POINT tags or DRAW tags in a reply, not both.
            """
        } else {
            prompt += "\n\nNo screenshot is attached this time, so don't claim to see their screen and don't use any POINT tag."
        }
        return prompt
    }

    /// Hides tags, also while one is still streaming in.
    static func visibleText(_ text: String) -> String {
        // Drop finished tags, then anything after a tag that's still streaming in.
        var visible = text.replacingOccurrences(of: #"\[(?:POINT|DRAW|SKIP)[^\]]*\]"#, with: "", options: .regularExpression)
        if let range = visible.range(of: #"\[(?:P(?:O|$)|D(?:R|$)|S(?:K|$))"#, options: .regularExpression) ?? (visible.hasSuffix("[") ? visible.range(of: "[", options: .backwards) : nil) {
            visible = String(visible[..<range.lowerBound])
        }
        return visible.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct Point {
        enum Target: Equatable {
            case pixel(Double, Double)
            case element(Int)
        }
        let target: Target
        let label: String
        /// The sentence just before the tag, used as the step's text in a walkthrough.
        let text: String
    }

    /// Finds every POINT tag, in order. `[POINT:x,y:label]` is screenshot pixels;
    /// `[POINT:el:42:label]` is element 42 from the Accessibility list.
    static func extractPoints(from text: String) -> (text: String, intro: String?, points: [Point]) {
        let pattern = #"\[POINT:\s*(?:el\s*:\s*(\d+)|(\d+(?:\.\d+)?)\s*,\s*(\d+(?:\.\d+)?))\s*(?::\s*([^\]]*))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return (text, nil, []) }
        let ns = text as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        let cleaned = regex.stringByReplacingMatches(in: text, range: fullRange, withTemplate: "")
            .replacingOccurrences(of: "\n\n\n", with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        func group(_ match: NSTextCheckingResult, _ index: Int) -> String? {
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : ns.substring(with: range)
        }
        var points: [Point] = []
        var intro: String?
        var cursor = 0
        for match in regex.matches(in: text, range: fullRange) {
            let before = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            cursor = match.range.location + match.range.length
            // The step is the last line before the tag; anything earlier in the first chunk is the intro.
            let lines = before.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if points.isEmpty, lines.count > 1 { intro = lines.dropLast().joined(separator: " ") }
            let stepText = lines.last ?? ""
            let label = group(match, 4)?.trimmingCharacters(in: .whitespaces) ?? ""
            if let id = group(match, 1).flatMap(Int.init) {
                points.append(Point(target: .element(id), label: label, text: stepText))
            } else if let x = group(match, 2).flatMap(Double.init), let y = group(match, 3).flatMap(Double.init) {
                points.append(Point(target: .pixel(x, y), label: label, text: stepText))
            }
        }
        return (cleaned, intro, Array(points.prefix(6)))
    }
}

enum BuddyError: Error {
    case api(String)
}

// MARK: Sample data for rendered screenshots

extension BuddyController {
    func preview(turns sample: [Turn], walkthroughStep: Int? = nil, review question: String? = nil, hearing words: String? = nil) {
        turns = sample
        review = question
        if let walkthroughStep {
            let frame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1512, height: 982)
            walkthrough = Walkthrough(steps: [
                .init(text: "Open the File menu.", label: "File", point: CGPoint(x: 120, y: frame.maxY - 12), screenFrame: frame),
                .init(text: "Choose Export To, then PDF.", label: "Export To", point: CGPoint(x: 160, y: frame.maxY - 200), screenFrame: frame),
                .init(text: "Click Next, then Export.", label: "Next", point: CGPoint(x: 700, y: 300), screenFrame: frame),
            ], index: walkthroughStep)
        }
        hasAPIKey = true
        phase = words == nil ? .idle : .listening
        transcript = words ?? ""
        notice = nil
    }
}
