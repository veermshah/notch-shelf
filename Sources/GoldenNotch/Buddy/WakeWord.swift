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

    /// Apple's recognizer sometimes starts over after a pause and leaves out what came before it. `before` is what is
    /// already kept, `last` the words so far and `new` the next result: what to keep, and all of the words.
    /// Now and then its last result is empty after good ones; what it heard before still counts.
    static func join(before: String, last: String, new: String) -> (before: String, words: String) {
        let new = new.isEmpty ? last : new
        func split(_ text: String) -> [Substring] { text.split(separator: " ") }
        let old = split(last), next = split(new)
        let sameStart = QuickCommand.plain(String(old.first ?? "")) == QuickCommand.plain(String(next.first ?? ""))
        let startedOver = old.count >= 3 && !next.isEmpty && next.count * 2 < old.count && !sameStart
        let kept = startedOver ? (before.isEmpty ? last : before + " " + last) : before
        return (kept, kept.isEmpty ? new : new.isEmpty ? kept : kept + " " + new)
    }
}

/// When the name can be left out: for a few seconds after Buddy answered, asked something or was called.
/// It counts when somebody starts talking, not when they finish.
struct RoomConversation {
    private var until = Date.distantPast
    /// Only the name was said, and what it was said for is still to come.
    private var isCalled = false
    private var number = 0
    /// Whether the talking being heard now could leave the name out.
    private(set) var isOpen = false
    /// Whether it is what Buddy was called for, so it may also change what Buddy is doing.
    private(set) var isTheRequest = false

    func isOver(at now: Date = Date()) -> Bool { now > until }

    mutating func stayOpen(from now: Date = Date()) { until = now.addingTimeInterval(WakeWord.staysOpen) }

    mutating func call(at now: Date = Date()) {
        stayOpen(from: now)
        isCalled = true
    }

    /// Words of stretch `number` came in. What begins while Buddy is still working something out isn't a
    /// follow-up: there is no answer yet, and it may be somebody replying to "hey buddy".
    mutating func heard(_ number: Int, isWorking: Bool, at now: Date = Date()) {
        guard number != self.number else { return }
        self.number = number
        isTheRequest = isCalled && !isOver(at: now)
        isOpen = !isOver(at: now) && (!isWorking || isTheRequest)
    }

    /// Something was asked. Talk that is already under way has nothing to do with the answer to it.
    mutating func asked() {
        isCalled = false
        isTheRequest = false
        isOpen = false
    }

    mutating func end() {
        asked()
        until = .distantPast
    }
}

/// What becomes of words heard in the room. Everything that isn't for Buddy ends here.
enum RoomTalk {
    struct Situation {
        /// The name could be left out when this talking began: Buddy had just answered, or been called.
        var isOpen = false
        /// Buddy is busy with an answer or a job, and hasn't asked anything.
        var isWorking = false
        /// Buddy waits for a yes or a no.
        var isAsking = false
    }

    enum Verdict: Equatable {
        /// Not for Buddy: not shown, not sent, not kept.
        case drop
        /// For Buddy, and still going on.
        case hearing(String)
        /// Only the name.
        case called
        case request(String, named: Bool)
    }

    static func judge(_ words: String, isFinal: Bool, _ now: Situation) -> Verdict {
        if let request = WakeWord.request(in: words) {
            guard isFinal else { return .hearing(request) }
            return request.isEmpty ? .called : .request(request, named: true)
        }
        // "Stop" always works while Buddy is at it.
        if isFinal, now.isWorking || now.isAsking, QuickCommand.parse(words) == .stop { return .request(words, named: false) }
        // To a question, only a clear yes or no; the rest of the room's talk neither answers it nor goes anywhere.
        if now.isAsking { return isFinal && now.isOpen && ActionGuard.answer(words, overheard: true) != nil ? .request(words, named: false) : .drop }
        guard now.isOpen, !now.isWorking, !words.isEmpty else { return .drop }
        return isFinal ? .request(words, named: false) : .hearing(words)
    }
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

    /// `level` is the loudness of the last `seconds` of sound, 0 to 1. `allowed`: up to there it's only Buddy.
    mutating func hear(_ level: Float, for seconds: TimeInterval, allowed: Float = 0) -> Event? {
        let isVoice = level > max(room * 3, Self.quietest, allowed)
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
