import AppKit
import AVFoundation
import Carbon.HIToolbox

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

    /// Asks the notch to open on the Buddy tab.
    var onShowPanel: (() -> Void)?
    /// Called when an answer finishes, so the notch can stay open long enough to read it.
    var onAnswered: (() -> Void)?

    var isBusy: Bool { phase != .idle }

    /// Talking, working on an answer, or walking you through steps: what Escape stops.
    var canBeStopped: Bool {
        synthesizer.isSpeaking || ElevenLabsVoice.shared.isSpeaking || KokoroVoice.shared.isSpeaking || phase == .thinking || phase == .answering || walkthrough != nil || controlling
    }

    /// Escape: stops the voice, any answer still coming and the pointer on screen.
    func stopForEscape() {
        cancel()
        overlay.hide()
    }

    static let pushToTalkHotKeyID: UInt32 = 1

    private let speech = SpeechInput()
    private let hold = ModifierHold()
    /// Command and Option work as talk keys too: both pairs sit under the same two fingers.
    private let commandHold = ModifierHold(keys: [.maskCommand, .maskAlternate])
    private let synthesizer = AVSpeechSynthesizer()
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

    override init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 90
        session = URLSession(configuration: config)
        super.init()
        hasAPIKey = Keychain.exists(account: Keychain.apiKeyAccount)
        AppContext.startTracking()
        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyPressed(_:)), name: HotKeyCenter.pressed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyReleased(_:)), name: HotKeyCenter.released, object: nil)
        for keys in [hold, commandHold] {
            keys.onBegin = { [weak self] in self?.startListening() }
            keys.onEnd = { [weak self] in
                guard let self, self.phase == .listening else { return }
                self.finishListening()
            }
            keys.onCancel = { [weak self] in
                guard let self, self.phase == .listening else { return }
                self.cancel()
            }
        }
        updateHotKey()
    }

    // MARK: Settings

    /// Watches for Control and Option held together, only while Buddy is turned on.
    func updateHotKey() {
        // Earlier versions used Control-Option-Space; make sure that one is gone.
        HotKeyCenter.shared.unregister(id: Self.pushToTalkHotKeyID)
        if Prefs.buddyEnabled {
            hold.start()
            commandHold.start()
        } else {
            hold.stop()
            commandHold.stop()
            cancel()
        }
    }

    func refreshKeyState() {
        hasAPIKey = Keychain.exists(account: Keychain.apiKeyAccount)
        if hasAPIKey { notice = nil }
    }

    // MARK: Voice

    @objc private func hotKeyPressed(_ note: Notification) {
        guard (note.userInfo?["id"] as? UInt32) == Self.pushToTalkHotKeyID else { return }
        startListening()
    }

    @objc private func hotKeyReleased(_ note: Notification) {
        guard (note.userInfo?["id"] as? UInt32) == Self.pushToTalkHotKeyID else { return }
        finishListening()
    }

    func toggleListening() {
        if phase == .listening {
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
        cancel()
        do {
            try? FileManager.default.removeItem(at: Self.recordingURL)
            let hints = SpeechInput.hints(frontApp: NSWorkspace.shared.frontmostApplication?.localizedName)
            try speech.start(hints: hints, recordTo: Self.recordingURL) { [weak self] text, isFinal in
                Task { @MainActor in
                    self?.speechUpdate(text: text, isFinal: isFinal)
                }
            }
            transcript = ""
            notice = nil
            phase = .listening
            ListeningQuiet.lower()
            Log.info("buddy", "Listening")
            // A hold that never ends (a missed key release) must not leave the microphone open.
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(listeningTimedOut), object: nil)
            perform(#selector(listeningTimedOut), with: nil, afterDelay: 60)
        } catch {
            Log.error("buddy", "Couldn't start listening: \(error.localizedDescription)")
            notice = "Buddy couldn't start listening: \(error.localizedDescription)"
            onShowPanel?()
        }
    }

    @objc private func listeningTimedOut() {
        guard phase == .listening else { return }
        Log.warn("buddy", "Still listening after 60 s; finishing")
        finishListening()
    }

    /// What you last said to Buddy, as a sound file: replaced each time, in the temporary folder.
    static var recordingURL: URL { FileManager.default.temporaryDirectory.appendingPathComponent("goldennotch-buddy-heard.wav") }

    func finishListening() {
        guard phase == .listening, !waitingForFinalTranscript else { return }
        // The Mac comes back up as soon as you stop talking, not after the recognizer finishes.
        ListeningQuiet.restore()
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(listeningTimedOut), object: nil)
        Log.info("buddy", "Stopped listening, \(transcript.count) characters heard so far")
        speech.finish()
        waitingForFinalTranscript = true
        // Give the recognizer a moment to finalize the last words.
        perform(#selector(completeListening), with: nil, afterDelay: 1.2)
    }

    private func speechUpdate(text: String?, isFinal: Bool) {
        if let text, !text.isEmpty { transcript = text }
        if isFinal && waitingForFinalTranscript { completeListening() }
    }

    @objc private func completeListening() {
        guard waitingForFinalTranscript else { return }
        waitingForFinalTranscript = false
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(completeListening), object: nil)
        speech.stop()
        ListeningQuiet.restore()
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        transcript = ""
        guard !text.isEmpty else {
            phase = .idle
            Log.warn("buddy", "Heard nothing")
            notice = "Didn't hear anything. Keep Control and Option (or Command and Option) held while you talk, and check the microphone under System Settings, Sound, Input."
            onShowPanel?()
            return
        }
        phase = .idle
        Log.info("buddy", "Asking a spoken question (\(text.count) characters)")
        ask(text)
    }

    // MARK: Asking

    func newChat() {
        cancel()
        turns.removeAll()
        notice = nil
        overlay.hide()
    }

    func cancel() {
        endWalkthrough()
        task?.cancel()
        task = nil
        if waitingForFinalTranscript {
            waitingForFinalTranscript = false
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(completeListening), object: nil)
        }
        speech.stop()
        ListeningQuiet.restore()
        transcript = ""
        if controlling { Log.info("buddy", "Control stopped") }
        controlling = false
        GhostCursor.shared.hide()
        isCapturingScreen = false
        isReadingWindow = false
        synthesizer.stopSpeaking(at: .immediate)
        ElevenLabsVoice.shared.stop()
        KokoroVoice.shared.stop()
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
    func ask(_ question: String, attachedImage: Data? = nil) {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, Prefs.buddyEnabled else { return }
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
            turns.append(Turn(isUser: false, text: ""))
            phase = .answering
            task = Task { [weak self] in await self?.control(waiting, text: text, isReply: true) }
            return
        }
        controlSession = nil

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
                            attachedImage: attachedImage, app: app, readTarget: readTarget)
        }
    }

    private func run(question: String, history: [[String: Any]], apiKey: String, model: String, target: CaptureTarget?,
                     attachedImage: Data?, app: AppContext?, readTarget: (pid: pid_t, name: String)?) async {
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
        if #available(macOS 14.0, *) {
            if let target, attachedImage == nil {
                isCapturingScreen = true
                do {
                    let image = try await ScreenCapture.capture(displayID: target.displayID, size: target.pixelSize)
                    imageData = ScreenCapture.jpegData(image, quality: 0.8)
                    Log.info("buddy", "Screenshot attached, \(Int(target.pixelSize.width)) by \(Int(target.pixelSize.height)), \((imageData?.count ?? 0) / 1024) KB")
                } catch {
                    Log.warn("buddy", "Couldn't capture the screen: \(error.localizedDescription)")
                }
                isCapturingScreen = false
            }
        }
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
                    if Prefs.buddySpeak, let piece = Self.readyToSpeak(Self.textBeforeTags(full), after: earlyCount) {
                        if spokenEarly.isEmpty { Log.info("buddy", String(format: "Started speaking after %.1f s", Date().timeIntervalSince(began))) }
                        earlyCount += piece.consumed
                        spokenEarly += (spokenEarly.isEmpty ? "" : " ") + piece.text
                        speak(piece.text)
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
        Log.info("buddy", isReply ? "Control: carrying on after your answer" : "Control: started")
        job.onStatus = { [weak self] status in self?.setLastAnswer(status) }
        do {
            let said = isReply ? try await job.reply(text) : try await job.run(text)
            guard !Task.isCancelled else { return }
            controlling = false
            GhostCursor.shared.hide()
            lastExchange = Date()
            setLastAnswer(said)
            phase = .idle
            Log.info("buddy", "Control: finished (\(said.count) characters). Tokens: \(job.tokensSent) sent, \(job.tokensWritten) written over \(job.requests) requests, \(job.model)")
            onAnswered?()
            if Prefs.buddySpeak { speak(said) }
        } catch {
            controlling = false
            GhostCursor.shared.hide()
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            if let last = turns.last, !last.isUser { turns.removeLast() }
            if case ComputerSession.Failure.api(let message) = error {
                notice = message
            } else {
                notice = "Couldn't reach Claude: \(error.localizedDescription)"
            }
            Log.error("buddy", "Control failed: \(notice ?? "")")
            phase = .idle
            onShowPanel?()
        }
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
        let parsed = Self.extractPoints(from: full)
        setLastAnswer(parsed.text.isEmpty ? "(No answer)" : parsed.text)
        phase = .idle
        onAnswered?()

        let steps: [Walkthrough.Step] = parsed.points.compactMap { resolve($0, target: target, snapshot: snapshot) }
        if steps.count > 1 {
            startWalkthrough(steps)
            if Prefs.buddySpeak, let intro = parsed.intro {
                let rest = Self.notYetSpoken(intro, spoken: spokenEarly)
                if !rest.isEmpty { speak(rest) }
            }
            if Prefs.buddySpeak, !Self.notYetSpoken(steps[0].text, spoken: spokenEarly).isEmpty { speak(steps[0].text) }
            return
        }
        if let step = steps.first {
            overlay.show(at: step.point, label: step.label, screenFrame: step.screenFrame, from: NSEvent.mouseLocation, around: step.frame)
        }
        if Prefs.buddySpeak {
            let rest = Self.notYetSpoken(parsed.text, spoken: spokenEarly)
            if !rest.isEmpty { speak(rest) }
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

    private func speak(_ text: String) {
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
            """
        } else {
            prompt += "\n\nNo screenshot is attached this time, so don't claim to see their screen and don't use any POINT tag."
        }
        return prompt
    }

    /// Hides a POINT tag while it is still streaming in.
    private static func visibleText(_ text: String) -> String {
        // Drop finished tags, then anything after a tag that's still streaming in.
        var visible = text.replacingOccurrences(of: #"\[POINT:[^\]]*\]"#, with: "", options: .regularExpression)
        if let range = visible.range(of: "[POINT") ?? visible.range(of: "[PO") ?? (visible.hasSuffix("[") ? visible.range(of: "[", options: .backwards) : nil) {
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
    func preview(turns sample: [Turn], walkthroughStep: Int? = nil) {
        turns = sample
        if let walkthroughStep {
            let frame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1512, height: 982)
            walkthrough = Walkthrough(steps: [
                .init(text: "Open the File menu.", label: "File", point: CGPoint(x: 120, y: frame.maxY - 12), screenFrame: frame),
                .init(text: "Choose Export To, then PDF.", label: "Export To", point: CGPoint(x: 160, y: frame.maxY - 200), screenFrame: frame),
                .init(text: "Click Next, then Export.", label: "Next", point: CGPoint(x: 700, y: 300), screenFrame: frame),
            ], index: walkthroughStep)
        }
        hasAPIKey = true
        phase = .idle
        notice = nil
    }
}
