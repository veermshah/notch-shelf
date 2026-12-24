import AVFoundation
import CoreAudio
import Speech

/// The microphone for "Buddy, …" without holding any keys. Sound is only measured until somebody talks; then
/// Apple's recognizer turns that stretch into words on this Mac. Nothing is recorded to disk, and what is done
/// with the words is up to the caller.
final class RoomListener: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// One stretch of talking: a number for it, the words so far, and whether that is all of them.
    var onHeard: (@MainActor (Int, String, Bool) -> Void)?
    /// The microphone couldn't be used, in words to show.
    var onFailure: (@MainActor (String) -> Void)?

    private let work = DispatchQueue(label: "com.goldennotch.room", qos: .utility)
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))

    // Only touched on `work`.
    private var session: AVCaptureSession?
    private var gate = VoiceGate()
    private var isDeaf = false
    private var request: SFSpeechAudioBufferRecognitionRequest?
    /// The last moment before the voice was noticed, so the first word is whole.
    private var recent: [AVAudioPCMBuffer] = []
    private static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    // Only touched on the main thread.
    private var wanted = false
    private var number = 0
    private var words = ""
    /// Kept from before the recognizer started over, and its last result.
    private var before = ""
    private var last = ""
    private var isDone = true
    private var task: SFSpeechRecognitionTask?
    private var hints: [String] = []
    private var observers: [NSObjectProtocol] = []
    private var inputListener: AudioObjectPropertyListenerBlock?
    /// Failures since the microphones last changed: each waits longer than the one before.
    private var failures = 0

    // MARK: On and off

    /// False when this Mac can't recognize speech by itself.
    @MainActor func start(hints: [String]) -> Bool {
        guard !wanted else { return true }
        guard let recognizer, recognizer.supportsOnDeviceRecognition else { return false }
        wanted = true
        failures = 0
        self.hints = hints
        let center = NotificationCenter.default
        // Headphones come and go; pick the microphone again when they do.
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard (note.object as? AVCaptureDevice)?.hasMediaType(.audio) ?? true else { return }
                MainActor.assumeIsolated { self?.microphonesChanged() }
            })
        }
        observers.append(center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: nil, queue: .main) { [weak self] note in
            // The mirror's camera has a session of its own.
            guard let self, let broken = note.object as? AVCaptureSession else { return }
            self.work.async {
                guard broken === self.session else { return }
                self.shut()
                DispatchQueue.main.async { MainActor.assumeIsolated { self.tryAgainLater() } }
            }
        })
        // And another one can be chosen in System Settings.
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.microphonesChanged() } }
        }
        var address = Self.usualInput
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        inputListener = listener
        work.async { self.open() }
        return true
    }

    private static let usualInput = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    @MainActor func stop() {
        guard wanted else { return }
        wanted = false
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        if let inputListener {
            var address = Self.usualInput
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, inputListener)
        }
        inputListener = nil
        restart?.cancel()
        forget()
        work.async { self.shut() }
    }

    private var restart: DispatchWorkItem?
    @MainActor private func microphonesChanged() {
        failures = 0
        reopen(after: 1)
    }

    /// After 2 seconds, then 4, 8… and at most once a minute.
    @MainActor private func tryAgainLater() {
        failures += 1
        reopen(after: min(pow(2, Double(failures)), 60))
    }

    @MainActor private func reopen(after seconds: TimeInterval) {
        restart?.cancel()
        let again = DispatchWorkItem { [weak self] in
            guard let self, self.wanted else { return }
            self.work.async {
                // Still the right microphone: leave it running.
                if let session = self.session, session.isRunning,
                   let current = (session.inputs.first as? AVCaptureDeviceInput)?.device.uniqueID, current == Self.microphone()?.uniqueID { return }
                self.shut()
                self.open()
            }
        }
        restart = again
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: again)
    }

    private func fail(_ reason: String) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.onFailure?(reason)
                self.tryAgainLater()
            }
        }
    }

    /// While Buddy talks, or you use the talk keys: the microphone stays on but nothing is listened to.
    @MainActor func setDeaf(_ deaf: Bool) {
        if deaf { forget() }
        work.async {
            guard self.isDeaf != deaf else { return }
            self.isDeaf = deaf
            self.gate.close()
            self.recent = []
            self.request?.endAudio()
            self.request = nil
        }
    }

    /// How long a silence ends what is being said.
    @MainActor func setPatience(_ seconds: TimeInterval) {
        work.async { self.gate.patience = seconds }
    }

    private func open() {
        guard session == nil else { return }
        guard let device = Self.microphone(), let input = try? AVCaptureDeviceInput(device: device) else {
            fail("Buddy can't find a microphone to listen with.")
            return
        }
        let session = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        // One plain format whatever the microphone is, and little of it.
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        output.setSampleBufferDelegate(self, queue: work)
        guard session.canAddInput(input), session.canAddOutput(output) else {
            fail("Buddy can't use the microphone right now.")
            return
        }
        session.addInput(input)
        session.addOutput(output)
        gate = VoiceGate()
        recent = []
        session.startRunning()
        guard session.isRunning else {
            fail("Buddy can't use the microphone right now.")
            return
        }
        self.session = session
        Log.info("buddy", "Listening for its name")
    }

    private func shut() {
        guard let session else { return }
        session.stopRunning()
        self.session = nil
        request?.endAudio()
        request = nil
        recent = []
        Log.info("buddy", "Not listening for its name")
    }

    /// The microphone macOS is set to, but never one in Bluetooth headphones while the Mac has its own: using
    /// it drops their music to telephone quality.
    private static func microphone() -> AVCaptureDevice? {
        let usual = AVCaptureDevice.default(for: .audio)
        let wireless = [Int32(bitPattern: kAudioDeviceTransportTypeBluetooth), Int32(bitPattern: kAudioDeviceTransportTypeBluetoothLE)]
        guard let usual, wireless.contains(usual.transportType) else { return usual }
        let builtIn = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInMicrophone], mediaType: .audio, position: .unspecified).devices
            .first { $0.transportType == Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn) }
        return builtIn ?? usual
    }

    // MARK: Sound

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !isDeaf, session != nil, let buffer = Self.copy(sample), buffer.frameLength > 0 else { return }
        let seconds = Double(buffer.frameLength) / Self.format.sampleRate
        let event = gate.hear(Self.level(of: buffer), for: seconds)
        if let request {
            request.append(buffer)
        } else {
            recent.append(buffer)
            while recent.count > 1, recent.reduce(0, { $0 + Double($1.frameLength) }) > Self.format.sampleRate { recent.removeFirst() }
        }
        switch event {
        case .began?:
            let fresh = SFSpeechAudioBufferRecognitionRequest()
            fresh.requiresOnDeviceRecognition = true
            fresh.shouldReportPartialResults = true
            fresh.taskHint = .dictation
            fresh.addsPunctuation = true
            recent.forEach(fresh.append)
            recent = []
            request = fresh
            DispatchQueue.main.async { MainActor.assumeIsolated { self.recognize(fresh) } }
        case .ended?:
            request?.endAudio()
            request = nil
            DispatchQueue.main.async { MainActor.assumeIsolated { self.expectEnd() } }
        case nil:
            break
        }
    }

    private static func copy(_ sample: CMSampleBuffer) -> AVAudioPCMBuffer? {
        let count = CMSampleBufferGetNumSamples(sample)
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(count), into: buffer.mutableAudioBufferList) == noErr else { return nil }
        return buffer
    }

    /// Loudness, 0 to 1.
    static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.int16ChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) {
            let value = Float(samples[index]) / 32_768
            sum += value * value
        }
        return (sum / Float(buffer.frameLength)).squareRoot()
    }

    // MARK: Words

    @MainActor private func recognize(_ request: SFSpeechAudioBufferRecognitionRequest) {
        guard wanted, let recognizer else { return }
        // Somebody started again before the last words were in.
        finish()
        request.contextualStrings = hints
        number += 1
        words = ""
        before = ""
        last = ""
        isDone = false
        let mine = number
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.number == mine, !self.isDone else { return }
                    if let result {
                        let new = result.bestTranscription.formattedString
                        (self.before, self.words) = WakeWord.join(before: self.before, last: self.last, new: new)
                        self.last = new
                        guard result.isFinal else {
                            self.onHeard?(mine, self.words, false)
                            return
                        }
                        self.finish()
                        // Done while there is still talking: what follows is a new stretch.
                        self.work.async {
                            guard self.request === request else { return }
                            self.request = nil
                            self.gate.close()
                        }
                    } else if error != nil {
                        self.finish()
                    }
                }
            }
        }
    }

    /// The last words normally follow at once; if they don't, what is there has to do.
    @MainActor private func expectEnd() {
        let mine = number
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            MainActor.assumeIsolated { if self.number == mine { self.finish() } }
        }
    }

    @MainActor private func finish() {
        guard !isDone else { return }
        isDone = true
        task?.cancel()
        task = nil
        onHeard?(number, words, true)
        words = ""
    }

    /// Drops what is being said without passing it on.
    @MainActor private func forget() {
        isDone = true
        task?.cancel()
        task = nil
        words = ""
    }
}
