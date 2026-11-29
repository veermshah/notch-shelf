import AppKit
import AVFoundation
import Carbon.HIToolbox

/// Buddy: ask Claude about what's on your screen, by voice (push-to-talk) or by typing.
/// Inspired by Clicky (github.com/farzaa/clicky, MIT); written from scratch for Brimstash.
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
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var turns: [Turn] = []
    @Published private(set) var transcript = ""
    @Published private(set) var notice: String?
    @Published private(set) var isCapturingScreen = false
    @Published private(set) var hasAPIKey = false

    /// Asks the notch to open on the Buddy tab.
    var onShowPanel: (() -> Void)?
    /// Called when an answer finishes, so the notch can stay open long enough to read it.
    var onAnswered: (() -> Void)?

    var isBusy: Bool { phase != .idle }

    static let pushToTalkHotKeyID: UInt32 = 1

    private let speech = SpeechInput()
    private let hold = ModifierHold()
    private let synthesizer = AVSpeechSynthesizer()
    private let overlay = PointerOverlay()
    private let session: URLSession
    private var task: Task<Void, Never>?
    private var lastExchange = Date.distantPast
    private var waitingForFinalTranscript = false

    private struct CaptureTarget {
        let displayID: CGDirectDisplayID
        let frame: CGRect
        let pixelSize: CGSize
    }

    override init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 90
        session = URLSession(configuration: config)
        super.init()
        hasAPIKey = Keychain.exists(account: Keychain.apiKeyAccount)
        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyPressed(_:)), name: HotKeyCenter.pressed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyReleased(_:)), name: HotKeyCenter.released, object: nil)
        hold.onBegin = { [weak self] in self?.startListening() }
        hold.onEnd = { [weak self] in
            guard let self, self.phase == .listening else { return }
            self.finishListening()
        }
        hold.onCancel = { [weak self] in
            guard let self, self.phase == .listening else { return }
            self.cancel()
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
        } else {
            hold.stop()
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
        guard hasAPIKey else {
            notice = "Add your Claude API key in Settings first."
            onShowPanel?()
            return
        }
        guard SpeechInput.hasPermissions else {
            notice = "Allow the microphone and speech recognition when macOS asks, then try again."
            onShowPanel?()
            SpeechInput.requestPermissions { _ in }
            return
        }
        cancel()
        do {
            try speech.start { [weak self] text, isFinal in
                Task { @MainActor in
                    self?.speechUpdate(text: text, isFinal: isFinal)
                }
            }
            transcript = ""
            notice = nil
            phase = .listening
        } catch {
            notice = error.localizedDescription
            onShowPanel?()
        }
    }

    func finishListening() {
        guard phase == .listening, !waitingForFinalTranscript else { return }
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
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        transcript = ""
        guard !text.isEmpty else {
            phase = .idle
            notice = "Didn't catch that. Hold Control and Option while you talk."
            return
        }
        phase = .idle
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
        task?.cancel()
        task = nil
        if waitingForFinalTranscript {
            waitingForFinalTranscript = false
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(completeListening), object: nil)
        }
        speech.stop()
        transcript = ""
        isCapturingScreen = false
        synthesizer.stopSpeaking(at: .immediate)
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
            hasAPIKey = false
            notice = "Add your Claude API key in Settings first."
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

        let target = (Prefs.buddyIncludeScreen && attachedImage == nil) ? captureTarget() : nil
        let model = Prefs.buddyModel
        if attachedImage != nil { onShowPanel?() }
        task = Task { [weak self] in
            await self?.run(question: text, history: history, apiKey: apiKey, model: model, target: target, attachedImage: attachedImage)
        }
    }

    private func run(question: String, history: [[String: Any]], apiKey: String, model: String, target: CaptureTarget?, attachedImage: Data?) async {
        var imageData: Data? = attachedImage
        if #available(macOS 14.0, *) {
            if let target, attachedImage == nil {
                isCapturingScreen = true
                if let image = try? await ScreenCapture.capture(displayID: target.displayID, size: target.pixelSize) {
                    imageData = ScreenCapture.jpegData(image)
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
        let system = Self.systemPrompt(imageSize: usedTarget?.pixelSize, circled: attachedImage != nil)

        do {
            let request = try ClaudeAPI.makeRequest(apiKey: apiKey, model: model, system: system, messages: messages)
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
            for try await line in bytes.lines {
                if Task.isCancelled { return }
                switch ClaudeAPI.parse(line: line) {
                case .text(let delta)?:
                    full += delta
                    setLastAnswer(Self.visibleText(full))
                case .stop(let reason)?:
                    stopReason = reason
                case .error(let message)?:
                    throw BuddyError.api(message)
                case nil:
                    break
                }
            }
            finish(full: full, stopReason: stopReason, target: usedTarget)
        } catch {
            guard !Task.isCancelled else { return }
            if let last = turns.last, !last.isUser, last.text.isEmpty { turns.removeLast() }
            if let buddyError = error as? BuddyError, case .api(let message) = buddyError {
                notice = message
            } else {
                notice = "Couldn't reach Claude: \(error.localizedDescription)"
            }
            phase = .idle
            onShowPanel?()
        }
    }

    private func finish(full: String, stopReason: String?, target: CaptureTarget?) {
        lastExchange = Date()
        isCapturingScreen = false
        if stopReason == "refusal" {
            setLastAnswer("Claude declined to help with that one.")
            phase = .idle
            onAnswered?()
            return
        }
        let parsed = Self.extractPoint(from: full)
        setLastAnswer(parsed.text.isEmpty ? "(No answer)" : parsed.text)
        phase = .idle
        onAnswered?()

        if let point = parsed.point, let target {
            let x = target.frame.minX + point.x * target.frame.width / target.pixelSize.width
            let y = target.frame.maxY - point.y * target.frame.height / target.pixelSize.height
            let clamped = CGPoint(
                x: min(max(x, target.frame.minX + 4), target.frame.maxX - 4),
                y: min(max(y, target.frame.minY + 4), target.frame.maxY - 4)
            )
            overlay.show(at: clamped, label: point.label, screenFrame: target.frame, from: NSEvent.mouseLocation)
        }
        if Prefs.buddySpeak, !parsed.text.isEmpty {
            speak(parsed.text)
        }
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

    private func captureTarget() -> CaptureTarget? {
        guard #available(macOS 14.0, *) else { return nil }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            notice = "To let Claude see your screen, allow Screen Recording for Brimstash in System Settings. Asking without the screen for now."
            return nil
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        let frame = screen.frame
        let scale = min(1, 1568 / max(frame.width, frame.height))
        return CaptureTarget(
            displayID: CGDirectDisplayID(number.uint32Value),
            frame: frame,
            pixelSize: CGSize(width: (frame.width * scale).rounded(), height: (frame.height * scale).rounded())
        )
    }

    // MARK: Speech output (on-device)

    private func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" }
        if let best = voices.max(by: { $0.quality.rawValue < $1.quality.rawValue }) {
            utterance.voice = best
        }
        synthesizer.speak(utterance)
    }

    // MARK: Prompt and parsing

    private static func systemPrompt(imageSize: CGSize?, circled: Bool = false) -> String {
        var prompt = """
        You are Buddy, a friendly helper that lives in the MacBook notch of the person you're talking to. \
        They ask you questions by voice or by typing while they work on their Mac. \
        Answer conversationally and briefly, in one to four short sentences, because your reply may be read aloud. \
        Don't use markdown, bullet lists or headings unless they ask for code or a list. \
        If you're unsure what they mean, say what you'd guess and ask one short question.
        """
        if circled {
            prompt += "\n\nThey circled part of their screen, and that area is attached as an image. Explain what it is and anything useful about it. Don't use any POINT tag."
        } else if let imageSize {
            prompt += """


            A screenshot of the display under their pointer is attached. It is \(Int(imageSize.width)) by \(Int(imageSize.height)) pixels, \
            with the origin at the top left. Use it to give specific, visual directions. \
            If pointing at one thing on screen would help (a button, a menu, a field), end your reply with exactly one tag on its own line: \
            [POINT:x,y:label] where x and y are pixel coordinates in the screenshot and label is two to four words. \
            Only point at something you can actually see in the screenshot.
            """
        } else {
            prompt += "\n\nNo screenshot is attached this time, so don't claim to see their screen and don't use any POINT tag."
        }
        return prompt
    }

    /// Hides a POINT tag while it is still streaming in.
    private static func visibleText(_ text: String) -> String {
        guard let range = text.range(of: "[POINT") else { return text }
        return String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractPoint(from text: String) -> (text: String, point: (x: Double, y: Double, label: String)?) {
        let pattern = #"\[POINT:\s*(\d+(?:\.\d+)?)\s*,\s*(\d+(?:\.\d+)?)\s*(?::\s*([^\]]*))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return (text, nil) }
        let ns = text as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        let cleaned = regex.stringByReplacingMatches(in: text, range: fullRange, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = regex.matches(in: text, range: fullRange).last,
              let x = Double(ns.substring(with: match.range(at: 1))),
              let y = Double(ns.substring(with: match.range(at: 2))) else {
            return (cleaned, nil)
        }
        let labelRange = match.range(at: 3)
        let label = labelRange.location != NSNotFound ? ns.substring(with: labelRange).trimmingCharacters(in: .whitespaces) : ""
        return (cleaned, (x, y, label))
    }
}

enum BuddyError: Error {
    case api(String)
}

// MARK: Sample data for rendered screenshots

extension BuddyController {
    func preview(turns sample: [Turn]) {
        turns = sample
        hasAPIKey = true
        phase = .idle
        notice = nil
    }
}
