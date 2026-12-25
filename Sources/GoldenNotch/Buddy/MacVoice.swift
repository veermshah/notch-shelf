import AVFoundation

/// The Mac's own voice, made into sound first and then played like the other voices, a sentence at a time. Used while
/// somebody may talk over Buddy: only sound the app plays itself can be taken out of the microphone exactly.
@MainActor
final class MacVoice {
    static let shared = MacVoice()

    /// The voice gave no sound, with the text that wasn't said.
    var onFailure: ((String) -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private var waiting: [String] = []
    private var ready: [URL] = []
    private var making: Recording?
    private var player: VoicePlayer?
    private var generation = 0
    /// What the voice gave no sound for: said the plain way, once the rest has been heard.
    private var unsaid: String?

    var isSpeaking: Bool { player?.isPlaying == true || making != nil || !waiting.isEmpty || !ready.isEmpty || unsaid != nil }
    var loudness: Float? { player?.loudness }

    func speak(_ text: String) {
        waiting.append(contentsOf: KokoroVoice.sentences(BuddyVoice.spoken(text)))
        makeNext()
    }

    func stop() {
        generation += 1
        unsaid = nil
        waiting.removeAll()
        if making != nil { synthesizer.stopSpeaking(at: .immediate) }
        making = nil
        player?.stop()
        player = nil
        ready.forEach { try? FileManager.default.removeItem(at: $0) }
        ready.removeAll()
    }

    private func makeNext() {
        guard making == nil, !waiting.isEmpty else { return }
        let text = waiting.removeFirst(), mine = generation
        let recording = Recording(file: FileManager.default.temporaryDirectory.appendingPathComponent("buddy-\(UUID().uuidString).wav"))
        making = recording
        recording.onEnd = { [weak self] file in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.generation == mine, self.making === recording else {
                        if let file { try? FileManager.default.removeItem(at: file) }
                        return
                    }
                    self.making = nil
                    guard let file else {
                        self.unsaid = ([text] + self.waiting).joined(separator: " ")
                        self.waiting.removeAll()
                        if self.player == nil { self.playNext() }
                        return
                    }
                    self.ready.append(file)
                    self.playNext()
                    self.makeNext()
                }
            }
        }
        synthesizer.write(BuddyVoice.utterance(text)) { recording.add($0) }
        recording.watch()
    }

    private func playNext() {
        guard player == nil else { return }
        guard !ready.isEmpty else {
            if let unsaid {
                self.unsaid = nil
                onFailure?(unsaid)
            }
            return
        }
        let file = ready.removeFirst()
        defer { try? FileManager.default.removeItem(at: file) }
        guard let next = try? VoicePlayer(file: file) else { return playNext() }
        next.onFinish = { [weak self] in
            self?.player = nil
            self?.playNext()
        }
        player = next
        next.play()
    }

    /// Sound arriving in pieces, on whatever thread the voice uses.
    private final class Recording: @unchecked Sendable {
        /// The finished file, or nil when no sound came.
        var onEnd: ((URL?) -> Void)?
        private let url: URL
        private let lock = NSLock()
        private var file: AVAudioFile?
        private var hasSound = false
        private var isOver = false
        private var latest = Date()

        init(file: URL) { url = file }

        func add(_ buffer: AVAudioBuffer) {
            lock.lock()
            latest = Date()
            guard !isOver, let sound = buffer as? AVAudioPCMBuffer, sound.frameLength > 0 else {
                lock.unlock()
                // An empty piece is how it says that was all.
                end()
                return
            }
            if file == nil {
                file = try? AVAudioFile(forWriting: url, settings: sound.format.settings, commonFormat: sound.format.commonFormat, interleaved: sound.format.isInterleaved)
            }
            if let file, (try? file.write(from: sound)) != nil { hasSound = true }
            lock.unlock()
        }

        /// Not every voice may say when it's done, or give anything at all.
        func watch() {
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { [self] in
                lock.lock()
                let isLate = Date().timeIntervalSince(latest) > (hasSound ? 1.5 : 4), over = isOver
                lock.unlock()
                if over { return }
                if isLate { end() } else { watch() }
            }
        }

        private func end() {
            lock.lock()
            guard !isOver else { return lock.unlock() }
            isOver = true
            file = nil
            let result = hasSound ? url : nil, tell = onEnd
            onEnd = nil
            lock.unlock()
            tell?(result)
        }
    }
}
