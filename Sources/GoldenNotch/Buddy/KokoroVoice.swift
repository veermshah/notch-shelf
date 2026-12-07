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

    nonisolated static var folder: URL {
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

    /// The Kokoro runtime is built for Apple silicon only; an Intel Mac uses the Mac's own voice.
    static var runsOnThisMac: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    static var isOn: Bool { runsOnThisMac && Prefs.buddyVoiceEngine == "kokoro" && isInstalled }

    /// The runtime's program files and what each must hash to. They are checked again before the first use
    /// in each run of the app and whenever a file changes, so a file swapped after the download is never run.
    nonisolated static let runtimeFiles: [String: String] = [
        "runtime/bin/sherpa-onnx-offline-tts": "21b4b9931886098b54d268ce4176eb5503ffe9e54a9994fe250c3436414aa1f2",
        "runtime/bin/sherpa-onnx-offline": "d0d6d64ef67733584c8d162fee092fc4a9085f53a2cbfc608279c2020551ca2c",
        "runtime/lib/libonnxruntime.dylib": "3567d114f7299d559993e536d605a6f46d7bc9d2542004accc80ee9bf5457f0b",
        "runtime/lib/libsherpa-onnx-c-api.dylib": "449a179b2349906debfe7c56333a9fc05e67db32e5d184291b0df177281e6180",
        "runtime/lib/libsherpa-onnx-cxx-api.dylib": "2bc5c54a9a68d41a628441c0563b36dccab89efc799e6f1520f5e53942322765",
    ]
    private static var verifiedStamps: [String: Date] = [:]

    /// True when every program file is the one that was published. Hashing happens once per file per change.
    static func runtimeIsGenuine(in folder: URL = KokoroVoice.folder, files: [String: String] = runtimeFiles) -> Bool {
        for (path, expected) in files {
            let url = folder.appendingPathComponent(path)
            guard let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return false }
            if verifiedStamps[url.path] == modified { continue }
            guard (try? sha256(of: url)) == expected else { return false }
            verifiedStamps[url.path] = modified
        }
        return true
    }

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
        guard Self.runtimeIsGenuine() else {
            Log.warn("buddy", "Kokoro's program files don't match the published ones; not running them")
            let rest = waiting.joined(separator: " ")
            waiting.removeAll()
            onFailure?(rest, "its files were changed; remove and download Kokoro again in Settings")
            return
        }
        let text = waiting.removeFirst()
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("buddy-\(UUID().uuidString).wav")
        let process = Process()
        process.executableURL = Self.program
        process.arguments = Self.arguments(text: text, voice: Prefs.kokoroVoice, output: output)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let mine = generation
        let started = Date()
        let length = text.count
        process.terminationHandler = { [weak self] finished in
            let worked = finished.terminationStatus == 0 && FileManager.default.fileExists(atPath: output.path)
            Task { @MainActor in
                guard let self, self.generation == mine else {
                    try? FileManager.default.removeItem(at: output)
                    return
                }
                self.making = nil
                if worked {
                    Log.info("buddy", String(format: "Kokoro made %d characters of speech in %.1f s", length, Date().timeIntervalSince(started)))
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
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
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
