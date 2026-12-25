import AVFoundation
import Foundation

/// Buddy's natural sounding voice, the kind Clicky uses: ElevenLabs text to speech with your own
/// ElevenLabs API key (kept in your Keychain). Off unless you add a key and pick it in Settings.
/// Only the words Buddy says out loud are sent to ElevenLabs. If a request fails, Buddy falls back
/// to the Mac voice for that answer.
@MainActor
final class ElevenLabsVoice: NSObject {
    static let shared = ElevenLabsVoice()
    static let keyAccount = "elevenlabs-api-key"
    /// Flash is ElevenLabs' fastest and cheapest model, so answers start talking quickly.
    static let model = "eleven_flash_v2_5"

    struct Voice: Identifiable, Hashable {
        let id: String
        let name: String
        let detail: String
    }

    private var player: VoicePlayer?
    private var queue: [String] = []
    private var task: Task<Void, Never>?
    private var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    /// Called when a request fails, with the text to say with the Mac voice instead.
    var onFailure: ((String, String) -> Void)?

    static var isOn: Bool { Prefs.buddyVoiceEngine == "elevenlabs" && Keychain.exists(account: keyAccount) }
    var isSpeaking: Bool { player?.isPlaying == true || task != nil || !queue.isEmpty }

    /// How loud it is right now, for the light around the notch; nil while nothing plays.
    var loudness: Float? { player?.loudness }

    func speak(_ text: String) {
        let clean = BuddyVoice.spoken(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        queue.append(clean)
        playNextIfIdle()
    }

    func stop() {
        queue.removeAll()
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
    }

    private func playNextIfIdle() {
        guard task == nil, player?.isPlaying != true, !queue.isEmpty else { return }
        let text = queue.removeFirst()
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let audio = try await self.fetchAudio(text, voice: Prefs.elevenLabsVoice)
                try Task.checkCancellation()
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("buddy-\(UUID().uuidString).mp3")
                defer { try? FileManager.default.removeItem(at: file) }
                try audio.write(to: file)
                let player = try VoicePlayer(file: file)
                player.onFinish = { [weak self] in
                    self?.player = nil
                    self?.playNextIfIdle()
                }
                self.player = player
                self.task = nil
                player.play()
            } catch {
                // Told to stop, or to say something else.
                if Task.isCancelled { return }
                self.task = nil
                self.onFailure?(text, error.localizedDescription)
                self.playNextIfIdle()
            }
        }
    }

    // MARK: API

    enum VoiceError: LocalizedError {
        case noKey, http(Int, String)
        var errorDescription: String? {
            switch self {
            case .noKey: return "No ElevenLabs key saved."
            case let .http(code, message):
                if code == 401 { return "ElevenLabs didn't accept the key." }
                if code == 402 || message.contains("quota") { return "Your ElevenLabs credits for this month are used up." }
                return "ElevenLabs answered with error \(code)."
            }
        }
    }

    private func key() throws -> String {
        guard let key = Keychain.read(account: Self.keyAccount) else { throw VoiceError.noKey }
        return key
    }

    func fetchAudio(_ text: String, voice: String) async throws -> Data {
        let voiceID = voice.isEmpty ? Self.defaultVoiceID : voice
        guard let url = URL(string: "https://api.elevenlabs.io/v1/text-to-speech/\(voiceID)?output_format=mp3_44100_128") else {
            throw VoiceError.http(0, "")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(try key(), forHTTPHeaderField: "xi-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("audio/mpeg", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["text": text, "model_id": Self.model])
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw VoiceError.http(code, String(data: data, encoding: .utf8) ?? "") }
        return data
    }

    /// The voices on your ElevenLabs account, including its ready-made ones.
    func voices() async throws -> [Voice] {
        guard let url = URL(string: "https://api.elevenlabs.io/v1/voices") else { return [] }
        var request = URLRequest(url: url)
        request.setValue(try key(), forHTTPHeaderField: "xi-api-key")
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw VoiceError.http(code, String(data: data, encoding: .utf8) ?? "") }
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let list = root?["voices"] as? [[String: Any]] ?? []
        return list.compactMap { item in
            guard let id = item["voice_id"] as? String, let name = item["name"] as? String else { return nil }
            let labels = item["labels"] as? [String: Any] ?? [:]
            let detail = [labels["accent"], labels["description"] ?? labels["descriptive"], labels["gender"]]
                .compactMap { $0 as? String }.filter { !$0.isEmpty }.joined(separator: ", ")
            return Voice(id: id, name: name, detail: detail)
        }
    }

    /// "Sarah", one of ElevenLabs' ready-made voices, until you pick another.
    static let defaultVoiceID = "EXAVITQu4vr4xnSDxMaL"
}
