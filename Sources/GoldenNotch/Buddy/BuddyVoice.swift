import AppKit
import AVFoundation
import SwiftUI

/// Picks the voice Buddy speaks with. Uses only voices installed on this Mac, so nothing leaves it.
/// Automatic picks the best English voice: Premium, then Enhanced, then the plain ones. It never picks
/// the novelty voices (Zarvox, Bubbles, ...), the old MacinTalk ones or the Eloquence ones (Eddy, Flo, ...),
/// which are the robotic sounding ones.
enum BuddyVoice {
    /// Ranked best first.
    static func choices() -> [AVSpeechSynthesisVoice] {
        let region = Locale.current.region?.identifier ?? "US"
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && !isRobotic($0) }
            .sorted { a, b in
                if a.quality.rawValue != b.quality.rawValue { return a.quality.rawValue > b.quality.rawValue }
                // With only the basic voices installed, Samantha is the most natural one.
                if a.quality == .default, (a.name == "Samantha") != (b.name == "Samantha") { return a.name == "Samantha" }
                let ra = regionRank(a, home: region), rb = regionRank(b, home: region)
                if ra != rb { return ra < rb }
                let na = nameRank(a), nb = nameRank(b)
                if na != nb { return na < nb }
                return a.name < b.name
            }
    }

    /// The voice to use now: the one picked in Settings if it's still installed, otherwise the best one.
    static func current() -> AVSpeechSynthesisVoice? {
        let picked = Prefs.buddyVoice
        if !picked.isEmpty, let voice = AVSpeechSynthesisVoice(identifier: picked) { return voice }
        return choices().first
    }

    /// True when at least one Enhanced or Premium English voice is installed.
    static var hasGoodVoice: Bool {
        choices().contains { $0.quality != .default }
    }

    static func label(_ voice: AVSpeechSynthesisVoice) -> String {
        var parts: [String] = [voice.name]
        let regionCode = voice.language.split(separator: "-").last.map(String.init) ?? ""
        if regionCode != (Locale.current.region?.identifier ?? "US"),
           let region = Locale(identifier: "en").localizedString(forRegionCode: regionCode) {
            parts[0] += ", \(region)"
        }
        switch voice.quality {
        case .premium: parts.append("Premium")
        case .enhanced: parts.append("Enhanced")
        default: break
        }
        return parts.count > 1 ? "\(parts[0]) (\(parts[1]))" : parts[0]
    }

    /// Makes an utterance that sounds natural: the chosen voice, and no markdown symbols read aloud.
    static func utterance(_ text: String) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: spoken(text))
        utterance.voice = current()
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.preUtteranceDelay = 0.05
        return utterance
    }

    static func spoken(_ text: String) -> String {
        var out = text
        // Links read aloud are noise; say "link" instead.
        out = out.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        out = out.replacingOccurrences(of: #"https?://\S+"#, with: "link", options: .regularExpression)
        for symbol in ["**", "__", "`", "#", "*", "→", "•"] {
            out = out.replacingOccurrences(of: symbol, with: symbol == "→" ? " then " : "")
        }
        return out
    }

    // MARK: Sample

    private static let sampleSynth = AVSpeechSynthesizer()

    static func playSample(_ identifier: String) {
        sampleSynth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: "Hi, I'm Buddy. Hold Control and Option and ask me anything about your screen.")
        utterance.voice = identifier.isEmpty ? choices().first : AVSpeechSynthesisVoice(identifier: identifier)
        sampleSynth.speak(utterance)
    }

    static func openSpokenContentSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent",
            "x-apple.systempreferences:com.apple.preference.universalaccess?TextToSpeech",
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }

    // MARK: Ranking

    /// The Novelty, MacinTalk and Eloquence voices, by name, in case a macOS version labels them differently.
    private static let roboticNames: Set<String> = [
        "Albert", "Bad News", "Bahh", "Bells", "Boing", "Bubbles", "Cellos", "Good News", "Jester", "Organ",
        "Superstar", "Trinoids", "Whisper", "Wobble", "Zarvox", "Deranged", "Hysterical", "Pipe Organ",
        "Fred", "Junior", "Kathy", "Ralph", "Princess", "Agnes", "Bruce", "Vicki", "Victoria",
        "Eddy", "Flo", "Grandma", "Grandpa", "Reed", "Rocko", "Sandy", "Shelley",
    ]

    private static func isRobotic(_ voice: AVSpeechSynthesisVoice) -> Bool {
        if voice.quality == .default, roboticNames.contains(voice.name) { return true }
        if #available(macOS 14.0, *), voice.voiceTraits.contains(.isNoveltyVoice) { return true }
        let id = voice.identifier
        if id.contains("com.apple.eloquence.") { return true }
        // Old MacinTalk voices (Fred, Kathy, Ralph, Junior and the novelty ones). Alex is the exception.
        if id.contains("com.apple.speech.synthesis.voice."), voice.quality == .default { return true }
        return false
    }

    private static func regionRank(_ voice: AVSpeechSynthesisVoice, home: String) -> Int {
        if voice.language == "en-\(home)" { return 0 }
        if voice.language == "en-US" { return 1 }
        return 2
    }

    private static let preferredNames = ["Zoe", "Ava", "Evan", "Nathan", "Noelle", "Joelle", "Samantha", "Allison", "Tom", "Susan", "Serena", "Daniel", "Karen", "Moira", "Tessa", "Alex"]

    private static func nameRank(_ voice: AVSpeechSynthesisVoice) -> Int {
        preferredNames.firstIndex { voice.name.hasPrefix($0) } ?? preferredNames.count
    }
}

/// The Voice row in Settings: picker, Play Sample, and a hint when only basic voices are installed.
struct BuddyVoiceSettings: View {
    @AppStorage(Prefs.Key.buddyVoice) private var voiceID = ""
    @AppStorage(Prefs.Key.buddyVoiceEngine) private var engine = "mac"
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var hasGoodVoice = true

    var body: some View {
        Picker("Voice engine", selection: $engine) {
            Text("Mac voice (free, stays on this Mac)").tag("mac")
            if KokoroVoice.runsOnThisMac {
                Text("Kokoro (natural, free, stays on this Mac)").tag("kokoro")
            }
            Text("ElevenLabs (natural, like Clicky)").tag("elevenlabs")
        }
        if engine == "elevenlabs" {
            ElevenLabsSettings()
        } else if engine == "kokoro", KokoroVoice.runsOnThisMac {
            KokoroSettings()
        } else {
            macVoice
        }
    }

    @ViewBuilder
    private var macVoice: some View {
        HStack {
            Picker("Voice", selection: $voiceID) {
                Text("Automatic (best installed)").tag("")
                ForEach(voices, id: \.identifier) { voice in
                    Text(BuddyVoice.label(voice)).tag(voice.identifier)
                }
            }
            Button {
                BuddyVoice.playSample(voiceID)
            } label: {
                Image(systemName: "play.fill")
            }
            .help("Play a sample")
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in reload() }

        if !hasGoodVoice {
            Label("Your Mac only has basic voices. For a much nicer one, download a Premium voice like Zoe or Ava in System Settings, Accessibility, Spoken Content, System Voice, Manage Voices. It's free and stays on your Mac.", systemImage: "waveform")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        HStack {
            Button("Get Better Voices…", action: BuddyVoice.openSpokenContentSettings)
            Button("Refresh List", action: reload)
            Spacer()
        }
    }

    private func reload() {
        voices = BuddyVoice.choices()
        hasGoodVoice = voices.contains { $0.quality != .default }
        if !voiceID.isEmpty, !voices.contains(where: { $0.identifier == voiceID }) { voiceID = "" }
    }
}


/// Your ElevenLabs key and voice, for Buddy's natural sounding voice.
struct ElevenLabsSettings: View {
    @AppStorage(Prefs.Key.elevenLabsVoice) private var voiceID = ""
    @State private var hasKey = Keychain.exists(account: ElevenLabsVoice.keyAccount)
    @State private var draft = ""
    @State private var voices: [ElevenLabsVoice.Voice] = []
    @State private var message: String?
    @State private var playing = false

    var body: some View {
        if hasKey {
            HStack {
                Label("ElevenLabs key saved in your Keychain", systemImage: "key.fill")
                Spacer()
                Button("Remove Key") {
                    Keychain.delete(account: ElevenLabsVoice.keyAccount)
                    hasKey = false
                    voices = []
                    message = nil
                }
            }
            HStack {
                Picker("ElevenLabs voice", selection: $voiceID) {
                    Text("Sarah (default)").tag("")
                    ForEach(voices) { voice in
                        Text(voice.detail.isEmpty ? voice.name : "\(voice.name), \(voice.detail)").tag(voice.id)
                    }
                }
                Button {
                    playSample()
                } label: {
                    Image(systemName: playing ? "hourglass" : "play.fill")
                }
                .disabled(playing)
                .help("Play a sample (uses about 60 characters of your ElevenLabs allowance)")
            }
            .task { await loadVoices() }
        } else {
            HStack {
                SecureField("ElevenLabs API key", text: $draft, prompt: Text("Paste your key"))
                    .onSubmit(saveKey)
                Button("Save Key", action: saveKey)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        if let message {
            Text(message).font(.caption).foregroundStyle(.secondary)
        }
        Text("Uses your own ElevenLabs account: make a key at elevenlabs.io under Developers, API Keys. Only what Buddy says out loud is sent to ElevenLabs. Their free plan covers roughly 10 to 20 minutes of speech a month; after that they charge, or Buddy switches back to the Mac voice. Without a key, the Mac voice is used.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func saveKey() {
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        if Keychain.save(key, account: ElevenLabsVoice.keyAccount) {
            draft = ""
            hasKey = true
            message = "Saved. Checking the key…"
            Task { await loadVoices() }
        } else {
            message = "Couldn't save the key to your Keychain."
        }
    }

    @MainActor
    private func loadVoices() async {
        do {
            voices = try await ElevenLabsVoice.shared.voices()
            message = voices.isEmpty ? "Key works. Using Sarah, ElevenLabs' default voice." : nil
        } catch {
            message = error.localizedDescription
        }
    }

    private func playSample() {
        playing = true
        Task { @MainActor in
            ElevenLabsVoice.shared.stop()
            ElevenLabsVoice.shared.onFailure = { _, reason in message = reason }
            ElevenLabsVoice.shared.speak("Hi, I'm Buddy. Hold Control and Option and ask me anything about your screen.")
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            playing = false
        }
    }
}
