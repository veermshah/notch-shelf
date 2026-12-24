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
    private var isDone = true
    private var task: SFSpeechRecognitionTask?
    private var hints: [String] = []
    private var observers: [NSObjectProtocol] = []

    // MARK: On and off

    @MainActor func start(hints: [String]) {
        guard !wanted else { return }
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            onFailure?("On-device speech recognition isn't available on this Mac, so Buddy can't listen for its name.")
            return
        }
        wanted = true
        self.hints = hints
        let center = NotificationCenter.default
        // Headphones come and go; pick the microphone again when they do.
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification, AVCaptureSession.runtimeErrorNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                if let device = note.object as? AVCaptureDevice, !device.hasMediaType(.audio) { return }
                MainActor.assumeIsolated { self?.restartSoon() }
            })
        }
        work.async { self.open() }
    }

    @MainActor func stop() {
        guard wanted else { return }
        wanted = false
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        forget()
        work.async { self.shut() }
    }

    private var restart: DispatchWorkItem?
    @MainActor private func restartSoon() {
        restart?.cancel()
        let again = DispatchWorkItem { [weak self] in
            guard let self, self.wanted else { return }
            self.work.async {
                self.shut()
                self.open()
            }
        }
        restart = again
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: again)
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
            DispatchQueue.main.async { MainActor.assumeIsolated { self.onFailure?("Buddy can't find a microphone to listen with.") } }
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
        guard session.canAddInput(input), session.canAddOutput(output) else { return }
        session.addInput(input)
        session.addOutput(output)
        gate = VoiceGate()
        recent = []
        session.startRunning()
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
        isDone = false
        let mine = number
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.number == mine, !self.isDone else { return }
                    if let result {
                        self.words = result.bestTranscription.formattedString
                        if result.isFinal { self.finish() } else { self.onHeard?(mine, self.words, false) }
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
