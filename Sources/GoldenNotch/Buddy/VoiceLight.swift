import AVFoundation
import Foundation

/// Turns how loud Buddy's voice is into how bright the light around the notch is: up with a word at once, down
/// again gently, so it moves with the talking without flickering.
struct VoiceLight {
    private(set) var brightness: Float = 0

    mutating func follow(_ loudness: Float, for seconds: TimeInterval) -> Float {
        let speed: Double = loudness > brightness ? 22 : 7
        brightness += (min(max(loudness, 0), 1) - brightness) * Float(min(1, seconds * speed))
        return brightness
    }

    /// From a sound's level in decibels: speech is mostly between -40 and -10.
    static func loudness(decibels: Float) -> Float { min(max((decibels + 42) / 30, 0), 1) }
}

/// The Mac's own voices don't say how loud they are, only which word they have reached. Each word is a swell as
/// long as the word.
struct WordSwell: Equatable {
    var began: Date
    var letters: Int

    func loudness(at now: Date) -> Float {
        let time = now.timeIntervalSince(began)
        let length = min(0.12 + 0.055 * Double(letters), 0.6)
        guard time >= 0, time < length else { return 0 }
        // Long words carry the stress; "of" and "the" hardly any.
        let height = min(0.5 + 0.07 * Double(letters), 1)
        return Float(height * sin(.pi * (0.15 + 0.85 * time / length)))
    }
}

/// Tells which word the Mac's voice is saying.
final class WordFollower: NSObject, AVSpeechSynthesizerDelegate {
    private let lock = NSLock()
    private var swell: WordSwell?

    var loudness: Float { loudness(at: Date()) }

    func loudness(at now: Date) -> Float {
        lock.lock()
        defer { lock.unlock() }
        if let swell, now.timeIntervalSince(swell.began) < 1.5 { return swell.loudness(at: now) }
        // Some voices don't tell their words: then it breathes.
        return 0.4 + 0.25 * Float(sin(now.timeIntervalSinceReferenceDate * 4.5))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance) {
        lock.lock()
        swell = WordSwell(began: Date(), letters: range.length)
        lock.unlock()
    }
}
