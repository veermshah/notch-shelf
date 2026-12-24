import Foundation

/// Buddy's name, said to call it: "Buddy, open Notes", "Hey Buddy". A buddy in the middle of a sentence
/// ("my buddy Sam") isn't a call.
enum WakeWord {
    private static let names: Set<String> = ["buddy", "buddie", "budy"]
    private static let greetings: Set<String> = ["hey", "ok", "okay", "hi"]
    /// Said before getting to the point.
    private static let openers: Set<String> = greetings.union(["hello", "yo", "so", "um", "uh", "oh", "and", "well", "alright"])

    /// What was asked after the name, in the words it was said in; empty for the name alone. Nil when Buddy wasn't called.
    static func request(in text: String) -> String? {
        var words: [(word: String, range: Range<String.Index>)] = []
        var index = text.startIndex
        while index < text.endIndex {
            let isWord = { (c: Character) in c.isLetter || c.isNumber || c == "'" || c == "’" }
            guard isWord(text[index]) else {
                index = text.index(after: index)
                continue
            }
            let end = text[index...].firstIndex { !isWord($0) } ?? text.endIndex
            words.append((text[index..<end].lowercased(), index..<end))
            index = end
        }
        for (i, item) in words.enumerated() where names.contains(item.word) {
            let first = words[..<i].allSatisfy { openers.contains($0.word) }
            let greeted = i > 0 && greetings.contains(words[i - 1].word)
            let newSentence = i > 0 && text[words[i - 1].range.upperBound..<item.range.lowerBound].contains { ".?!".contains($0) }
            guard first || greeted || newSentence else { continue }
            return String(text[item.range.upperBound...].drop { !$0.isLetter && !$0.isNumber })
        }
        return nil
    }

    /// After Buddy answers, or hears only its name, you can go on without saying it again.
    static let staysOpen: TimeInterval = 8
}

/// Tells from loudness alone when somebody starts and stops talking, so nothing has to be recognized in a quiet
/// room. It learns how loud the room itself is: a fan is not a voice.
struct VoiceGate {
    enum Event: Equatable { case began, ended }

    private(set) var isOpen = false
    /// The silence that ends an utterance.
    var patience: TimeInterval = 1.3
    /// Longer than anybody talks to Buddy; television goes on forever.
    static let longest: TimeInterval = 30
    static let quietest: Float = 0.004

    private var room: Float = 0.002
    private var loud: TimeInterval = 0
    private var quiet: TimeInterval = 0
    private var length: TimeInterval = 0

    /// `level` is the loudness of the last `seconds` of sound, 0 to 1.
    mutating func hear(_ level: Float, for seconds: TimeInterval) -> Event? {
        let isVoice = level > max(room * 3, Self.quietest)
        // Quick to notice a quieter room, slow to accept a louder one, and slower still while somebody talks.
        room += (level - room) * Float(min(1, seconds * (level < room ? 4 : isOpen ? 0.012 : 0.05)))
        guard isOpen else {
            loud = isVoice ? loud + seconds : 0
            guard loud >= 0.12 else { return nil }
            isOpen = true
            quiet = 0
            length = 0
            return .began
        }
        length += seconds
        quiet = isVoice ? 0 : quiet + seconds
        guard quiet >= patience || length >= Self.longest else { return nil }
        close()
        return .ended
    }

    mutating func close() {
        isOpen = false
        loud = 0
    }
}
