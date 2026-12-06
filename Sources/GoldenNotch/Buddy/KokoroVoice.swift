import AVFoundation
import CryptoKit
import SwiftUI

/// Buddy's free natural voice: Kokoro, an open voice model that runs on this Mac. Nothing Buddy says
/// leaves the computer and there is no bill. The model and the small program that runs it (sherpa-onnx)
/// are downloaded once, about 350 MB, checked against known checksums, and kept in Application Support.
@MainActor
final class KokoroVoice: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = KokoroVoice()

    enum InstallState: Equatable {
        case missing
        case working(String)
        case ready
        case failed(String)
    }

    struct Download {
        let url: URL
        let sha256: String
        let folder: String
    }

    /// Pinned releases: a file that doesn't match its checksum is thrown away, never run.
    static let downloads = [
        Download(url: URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/v2.0.3/sherpa-onnx-v2.0.3-osx-arm64-shared.tar.bz2")!,
                 sha256: "14afb4ed15dc4f376c69be5a795039824e47f5ffcfc2488556f796ecaf420d07", folder: "runtime"),
        Download(url: URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-multi-lang-v1_0.tar.bz2")!,
                 sha256: "60703707bc05ccd48d60e1eb723f38b07d6e474795a0b6a588d7220400e0f7a4", folder: "model"),
    ]

    /// A few of the model's English voices, by its speaker number.
    static let voices: [(id: Int, name: String)] = [
        (3, "Heart (warm, American)"), (2, "Bella (American)"), (6, "Nicole (soft, American)"), (9, "Sarah (American)"),
        (11, "Adam (American)"), (16, "Michael (American)"), (21, "Emma (British)"), (26, "George (British)"),
    ]

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("GoldenNotch/Kokoro", isDirectory: true)
    }

    private static var program: URL { folder.appendingPathComponent("runtime/bin/sherpa-onnx-offline-tts") }
    private static var model: URL { folder.appendingPathComponent("model") }

    static var isInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: program.path)
            && FileManager.default.fileExists(atPath: model.appendingPathComponent("model.onnx").path)
    }

    static var isOn: Bool { Prefs.buddyVoiceEngine == "kokoro" && isInstalled }

    @Published private(set) var state: InstallState = KokoroVoice.isInstalled ? .ready : .missing

    /// Called when speaking fails, with the text to say with the Mac voice instead.
    var onFailure: ((String, String) -> Void)?

    private var waiting: [String] = []
    private var ready: [URL] = []
    private var making: Process?
    private var player: AVAudioPlayer?
    private var generation = 0

    var isSpeaking: Bool { player?.isPlaying == true || making != nil || !waiting.isEmpty || !ready.isEmpty }

    // MARK: Speaking

    /// One sentence at a time, so the first words start quickly while the rest is still being made.
    static func sentences(_ text: String) -> [String] {
        var parts: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { piece, _, _, _ in
            let clean = (piece ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty { parts.append(clean) }
        }
        // Very short pieces ("Sure.") sound better joined to what follows.
        var joined: [String] = []
        for part in parts {
            if let last = joined.last, last.count < 25 { joined[joined.count - 1] = last + " " + part } else { joined.append(part) }
        }
        return joined
    }

    static func arguments(text: String, voice: Int, output: URL) -> [String] {
        let model = Self.model
        return [
            "--kokoro-model=\(model.appendingPathComponent("model.onnx").path)",
            "--kokoro-voices=\(model.appendingPathComponent("voices.bin").path)",
            "--kokoro-tokens=\(model.appendingPathComponent("tokens.txt").path)",
            "--kokoro-data-dir=\(model.appendingPathComponent("espeak-ng-data").path)",
            "--kokoro-dict-dir=\(model.appendingPathComponent("dict").path)",
            "--kokoro-lexicon=\(model.appendingPathComponent("lexicon-us-en.txt").path)",
            "--num-threads=4",
            "--sid=\(voice)",
            "--output-filename=\(output.path)",
            text,
        ]
    }

    func speak(_ text: String) {
        let clean = BuddyVoice.spoken(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        waiting.append(contentsOf: Self.sentences(clean))
        makeNext()
    }

    func stop() {
        generation += 1
        waiting.removeAll()
        making?.terminate()
        making = nil
        player?.stop()
        player = nil
        ready.forEach { try? FileManager.default.removeItem(at: $0) }
        ready.removeAll()
    }

    private func makeNext() {
        guard making == nil, !waiting.isEmpty else { return }
        let text = waiting.removeFirst()
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("buddy-\(UUID().uuidString).wav")
        let process = Process()
        process.executableURL = Self.program
        process.arguments = Self.arguments(text: text, voice: Prefs.kokoroVoice, output: output)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let mine = generation
        process.terminationHandler = { [weak self] finished in
            let worked = finished.terminationStatus == 0 && FileManager.default.fileExists(atPath: output.path)
            Task { @MainActor in
                guard let self, self.generation == mine else {
                    try? FileManager.default.removeItem(at: output)
                    return
                }
                self.making = nil
                if worked {
                    self.ready.append(output)
                    self.playNext()
                    self.makeNext()
                } else {
                    Log.warn("buddy", "Kokoro couldn't speak (exit \(finished.terminationStatus))")
                    let rest = ([text] + self.waiting).joined(separator: " ")
                    self.waiting.removeAll()
                    self.onFailure?(rest, "Kokoro stopped unexpectedly")
                }
            }
        }
        do {
            try process.run()
            making = process
        } catch {
            Log.warn("buddy", "Kokoro couldn't start: \(error.localizedDescription)")
            let rest = ([text] + waiting).joined(separator: " ")
            waiting.removeAll()
            onFailure?(rest, "Kokoro couldn't start")
        }
    }

    private func playNext() {
        guard player?.isPlaying != true, !ready.isEmpty else { return }
        let file = ready.removeFirst()
        defer { try? FileManager.default.removeItem(at: file) }
        guard let data = try? Data(contentsOf: file), let next = try? AVAudioPlayer(data: data) else {
            playNext()
            return
        }
        next.delegate = self
        player = next
        next.play()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.player = nil
            self.playNext()
        }
    }

    // MARK: Getting and removing it

    func install() {
        if case .working = state { return }
        state = .working("Starting…")
        Task {
            do {
                for (index, item) in Self.downloads.enumerated() {
                    state = .working("Downloading part \(index + 1) of \(Self.downloads.count)…")
                    let (file, response) = try await URLSession.shared.download(from: item.url)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("The download didn't come through.") }
                    state = .working("Checking part \(index + 1)…")
                    let sum = try await Task.detached { try Self.sha256(of: file) }.value
                    guard sum == item.sha256 else {
                        try? FileManager.default.removeItem(at: file)
                        throw Failure("A downloaded file didn't match its checksum, so it was thrown away.")
                    }
                    state = .working("Unpacking part \(index + 1)…")
                    let target = Self.folder.appendingPathComponent(item.folder, isDirectory: true)
                    try await Task.detached { try Self.unpack(file, into: target) }.value
                    try? FileManager.default.removeItem(at: file)
                }
                state = Self.isInstalled ? .ready : .failed("The files unpacked but something is missing.")
                Log.info("buddy", "Kokoro installed")
            } catch {
                state = .failed((error as? Failure)?.message ?? error.localizedDescription)
                Log.warn("buddy", "Kokoro install failed: \(error.localizedDescription)")
            }
        }
    }

    func remove() {
        stop()
        try? FileManager.default.removeItem(at: Self.folder)
        state = .missing
    }

    func refresh() {
        if case .working = state { return }
        state = Self.isInstalled ? .ready : .missing
    }

    struct Failure: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    nonisolated static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func unpack(_ archive: URL, into target: URL) throws {
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-xjf", archive.path, "-C", target.path, "--strip-components", "1"]
        try tar.run()
        tar.waitUntilExit()
        guard tar.terminationStatus == 0 else { throw Failure("The download couldn't be unpacked.") }
    }
}

/// Kokoro's rows in Settings: get it, pick a voice, hear it, remove it.
struct KokoroSettings: View {
    @ObservedObject private var kokoro = KokoroVoice.shared
    @AppStorage(Prefs.Extra.kokoroVoice) private var voice = 3

    var body: some View {
        switch kokoro.state {
        case .ready:
            HStack {
                Picker("Kokoro voice", selection: $voice) {
                    ForEach(KokoroVoice.voices, id: \.id) { Text($0.name).tag($0.id) }
                }
                Button {
                    kokoro.stop()
                    kokoro.speak("Hi, I'm Buddy. Hold Control and Option and ask me anything about your screen.")
                } label: {
                    Image(systemName: "play.fill")
                }
                .help("Play a sample")
            }
            HStack {
                Text("Runs on this Mac: free, and nothing Buddy says is sent anywhere.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Remove (frees about 450 MB)") { kokoro.remove() }
            }
        case .working(let step):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(step).font(.caption).foregroundStyle(.secondary)
            }
        case .missing, .failed:
            if case .failed(let reason) = kokoro.state {
                Text(reason).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text("A natural voice that runs on this Mac, free. One download of about 350 MB from GitHub (the open source sherpa-onnx program and the Kokoro voice model), checked before it is used.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Download Kokoro") { kokoro.install() }
            }
            Text("Until it is downloaded, the Mac voice is used.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
