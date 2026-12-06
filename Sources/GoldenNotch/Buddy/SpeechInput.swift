import AVFoundation
import Speech

/// Push-to-talk transcription with Apple's on-device speech recognizer.
/// requiresOnDeviceRecognition is on, so your voice never leaves the Mac; only the text is sent to Claude.
final class SpeechInput {
    enum SpeechError: LocalizedError {
        case unavailable
        case onDeviceUnavailable

        var errorDescription: String? {
            switch self {
            case .unavailable:
                return "Speech recognition isn't available right now."
            case .onDeviceUnavailable:
                return "On-device speech recognition isn't available on this Mac, so voice is off. You can still type."
            }
        }
    }

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false

    static var hasPermissions: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized
            && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    /// You (or a policy) said no, so macOS won't ask again: it has to be turned on in System Settings.
    static var wasDenied: Bool {
        let speech = SFSpeechRecognizer.authorizationStatus()
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        return speech == .denied || speech == .restricted || mic == .denied || mic == .restricted
    }

    static func requestPermissions(_ completion: @escaping @Sendable (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                completion(false)
                return
            }
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                completion(granted)
            }
        }
    }

    /// Starts listening. `onUpdate` gets the transcript so far (nil on error) and whether it is final.
    func start(onUpdate: @escaping @Sendable (String?, Bool) -> Void) throws {
        stop()
        guard let recognizer, recognizer.isAvailable else { throw SpeechError.unavailable }
        guard recognizer.supportsOnDeviceRecognition else { throw SpeechError.onDeviceUnavailable }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        tapInstalled = true
        engine.prepare()
        try engine.start()
        self.request = request

        task = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                onUpdate(result.bestTranscription.formattedString, result.isFinal)
            } else if error != nil {
                onUpdate(nil, true)
            }
        }
    }

    /// Stops the microphone and lets the recognizer finish the last words.
    func finish() {
        stopEngine()
        request?.endAudio()
    }

    /// Stops everything immediately.
    func stop() {
        stopEngine()
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
    }

    private func stopEngine() {
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
    }
}
