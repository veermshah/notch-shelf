import AVFoundation
import CoreAudio
import QuartzCore

/// Plays one piece of Buddy's voice, and knows how loud it is at any moment.
@MainActor
final class VoicePlayer: NSObject, AVAudioPlayerDelegate {
    /// On while somebody may talk over Buddy: what is played is remembered, so it can be taken out of the microphone.
    static var isRemembered = false

    private let player: AVAudioPlayer
    private let samples: [Float]
    private var piece: Int?
    var onFinish: (() -> Void)?

    /// Reads all of `file`, which may be deleted afterwards.
    init(file: URL) throws {
        player = try AVAudioPlayer(data: try Data(contentsOf: file))
        samples = Self.isRemembered ? Self.samples(of: file) : []
        super.init()
        player.delegate = self
        player.isMeteringEnabled = true
        player.prepareToPlay()
    }

    var isPlaying: Bool { player.isPlaying }

    /// 0 to 1, for the light around the notch; nil while it doesn't play.
    var loudness: Float? {
        guard player.isPlaying else { return nil }
        player.updateMeters()
        return VoiceLight.loudness(decibels: player.averagePower(forChannel: 0))
    }

    func play() {
        guard player.play() else {
            // No sound device, for example. It counts as said, so what comes next isn't held up.
            DispatchQueue.main.async { self.finish() }
            return
        }
        // Should it ever end without saying so.
        DispatchQueue.main.asyncAfter(deadline: .now() + player.duration + 1) { [weak self] in
            guard let self, !self.player.isPlaying else { return }
            self.finish()
        }
        guard !samples.isEmpty else { return }
        let id = PlayedSound.shared.begin(samples, at: CACurrentMediaTime())
        piece = id
        // Exactly when it began only shows once it runs.
        for delay in [0.04, 0.1, 0.3, 0.8] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.player.isPlaying, self.player.currentTime > 0 else { return }
                PlayedSound.shared.correct(id, start: CACurrentMediaTime() - self.player.currentTime)
            }
        }
    }

    func stop() {
        onFinish = nil
        player.stop()
        if let piece { PlayedSound.shared.end(piece, at: CACurrentMediaTime()) }
        piece = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finish() }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in self.finish() }
    }

    private func finish() {
        let next = onFinish
        onFinish = nil
        next?()
    }

    /// The sound as the microphone is listened to: one channel, 16,000 times a second.
    private static func samples(of file: URL) -> [Float] {
        guard let sound = try? AVAudioFile(forReading: file), sound.length > 0,
              let whole = AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: AVAudioFrameCount(sound.length)),
              (try? sound.read(into: whole)) != nil,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: PlayedSound.rate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: whole.format, to: format),
              let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(whole.frameLength) * PlayedSound.rate / whole.format.sampleRate) + 1024)
        else { return [] }
        var isGiven = false
        converter.convert(to: out, error: nil) { _, status in
            status.pointee = isGiven ? .endOfStream : .haveData
            defer { isGiven = true }
            return isGiven ? nil : whole
        }
        guard let data = out.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: data, count: Int(out.frameLength)))
    }
}

/// What Buddy played lately, and when. In memory only, and forgotten seconds later.
final class PlayedSound: @unchecked Sendable {
    static let shared = PlayedSound()
    static let rate = EchoCanceller.rate

    private struct Piece {
        let id: Int
        let samples: [Float]
        var start: TimeInterval
        var end: TimeInterval?
    }

    private let lock = NSLock()
    private var pieces: [Piece] = []
    private var last = 0

    /// Times are the Mac's own clock, `CACurrentMediaTime`.
    func begin(_ samples: [Float], at time: TimeInterval) -> Int {
        lock.lock()
        defer { lock.unlock() }
        pieces.removeAll { ($0.end ?? $0.start + Double($0.samples.count) / Self.rate) < time - 3 }
        last += 1
        pieces.append(Piece(id: last, samples: samples, start: time))
        return last
    }

    func correct(_ id: Int, start: TimeInterval) { change(id) { $0.start = start } }

    func end(_ id: Int, at time: TimeInterval) { change(id) { $0.end = time } }

    private func change(_ id: Int, _ change: (inout Piece) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        if let index = pieces.firstIndex(where: { $0.id == id }) { change(&pieces[index]) }
    }

    /// What was playing from `time` on, with silence where nothing was.
    func samples(from time: TimeInterval, count: Int) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        var out = [Float](repeating: 0, count: count)
        for piece in pieces {
            let offset = Int(((time - piece.start) * Self.rate).rounded())
            let length = min(piece.samples.count, piece.end.map { Int((($0 - piece.start) * Self.rate).rounded()) } ?? .max)
            let from = max(0, -offset), to = min(count, length - offset)
            guard from < to else { continue }
            for index in from..<to { out[index] += piece.samples[offset + index] }
        }
        return out
    }
}

/// Where the Mac's sound comes out.
enum SoundOutput {
    /// The device in use, to notice another one.
    static var device: AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }
}
