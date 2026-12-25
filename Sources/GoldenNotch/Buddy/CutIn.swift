import Foundation

/// Tells whether somebody is talking over Buddy. The microphone may hear Buddy too, so words Buddy is saying
/// itself never count, in the order it says them.
struct CutIn {
    enum Cut: Equatable {
        /// "Stop." "That's enough." In the words it was said in. `named`: it was said to Buddy by name.
        case quiet(String, named: Bool)
        /// "Wait." "Hold on." There's more to come.
        case wait(named: Bool)
        /// Something else to do or to answer.
        case request(String, named: Bool)

        var isNamed: Bool {
            switch self {
            case .quiet(_, let named), .wait(let named), .request(_, let named): return named
            }
        }
    }

    private let hers: [String]

    init(saying text: String) { hers = Self.words(of: text).map(\.word) }

    /// What was said over Buddy, or nil when it was only Buddy, or too little to tell.
    func cut(in heard: String) -> Cut? {
        let said = Self.words(of: heard)
        let isHers = said.indices.map { index in self.isHers(said.map(\.word), index) }
        // By name, wherever it falls: "…drag the slider Buddy use the other one".
        if let index = said.indices.first(where: { Self.names.contains(said[$0].word) && !isMisheard(said, $0..<$0 + 1, as: Self.soundsLikeTheName) }),
           index == 0 || isHers[index - 1] || Self.openers.contains(said[index - 1].word) || WakeWord.request(in: heard) != nil {
            let cut = Self.meaning(of: said[(index + 1)...].map { $0 }, in: heard, named: true)
            // Only Buddy's own words after it: "in the body, send it" may have sounded like "Buddy, send it".
            if case .request = cut, isHers[(index + 1)...].allSatisfy({ $0 }) { return .wait(named: true) }
            return cut
        }
        // Without it: a word that means "stop", or enough words in a row that aren't Buddy's.
        var start = 0, earlier: [Range<Int>] = []
        while start < said.count {
            guard !isHers[start] else { start += 1; continue }
            var end = start
            while end < said.count, !isHers[end] { end += 1 }
            let run = said[start..<end].map { $0 }
            let first = run.drop { Self.openers.contains($0.word) || Self.names.contains($0.word) }.map { $0 }
            // "Stop" may be one of Buddy's own words ("press Stop"), or one it was mistaken for: then it takes the name, or more words.
            if let phrase = Self.phrase(at: first), run.count > 2
                || !(phrase.words.allSatisfy(hers.contains) || isMisheard(said, start..<end, as: Self.soundsLike[phrase.words[0], default: []])) {
                return Self.meaning(of: said[(start + run.count - first.count)...].map { $0 }, in: heard, named: false)
            }
            if run.count >= Self.enough {
                // A sentence often has a word or two in it that Buddy says as well: "No, I meant the other screen, the one…"
                for before in earlier.reversed() where before.count >= 3 && start - before.upperBound <= 3 { start = before.lowerBound }
                return Self.meaning(of: said[start...].map { $0 }, in: heard, named: false)
            }
            earlier.append(start..<end)
            start = end
        }
        return nil
    }

    /// So many words in a row that aren't Buddy's are somebody else's. Two or three can be Buddy's, misheard.
    private static let enough = 4

    // MARK: Whose words

    /// Whether this word is one Buddy says near the same neighbor. One word alone could be anybody's, so then it is Buddy's.
    private func isHers(_ said: [String], _ index: Int) -> Bool {
        let word = said[index]
        guard hers.contains(where: { Self.same($0, word) }) else { return false }
        if said.count == 1 { return true }
        // One word in between may have been misheard.
        return [1, 2].contains { away in
            (index >= away && arePair(said[index - away], word)) || (index + away < said.count && arePair(word, said[index + away]))
        }
    }

    /// Whether Buddy says one of `others` just where these words were heard: "the top" where it became "the stop".
    private func isMisheard(_ said: [Word], _ place: Range<Int>, as others: Set<String>) -> Bool {
        others.contains { other in
            (place.lowerBound > 0 && arePair(said[place.lowerBound - 1].word, other)) || (place.upperBound < said.count && arePair(other, said[place.upperBound].word))
        }
    }

    /// Two words Buddy says one after the other, with at most one in between.
    private func arePair(_ first: String, _ second: String) -> Bool {
        hers.indices.contains { index in
            Self.same(hers[index], first) && [index + 1, index + 2].contains { $0 < hers.count && Self.same(hers[$0], second) }
        }
    }

    /// The same word, give or take an ending: "display" for "displays".
    private static func same(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let shared = zip(a, b).prefix { $0 == $1 }.count
        return shared >= 4 && max(a.count, b.count) - shared <= 2
    }

    // MARK: What it means

    private static let names: Set<String> = ["buddy", "buddie", "budy"]
    private static let openers: Set<String> = ["hey", "ok", "okay", "oh", "um", "uh", "no", "yeah", "please", "just", "alright", "well", "and", "but", "hi"]
    private static let politeness: Set<String> = ["please", "now", "it", "that", "there", "talking", "buddy", "thanks", "thank", "you", "a", "for", "second", "sec", "minute", "moment", "right", "ok", "okay"]
    private static let quiets = ["stop", "quiet", "be quiet", "shut up", "enough", "thats enough", "never mind", "nevermind", "cancel", "silence", "hush", "shush"]
    private static let waits = ["wait", "hold on", "hang on", "hold up", "pause", "one second", "one sec", "one moment", "just a second", "excuse me"]
    /// Said by Buddy and taken for the other.
    private static let soundsLike: [String: Set<String>] = [
        "wait": ["weight", "weights", "way", "ways"], "stop": ["stopped", "stops", "top", "step", "shop", "tab"], "pause": ["paws", "pose"], "quiet": ["quite"],
        "enough": ["off"], "cancel": ["channel"],
    ]
    private static let soundsLikeTheName: Set<String> = ["buddy", "buddys", "buddies", "body", "bodies", "muddy", "bunny", "study"]

    private struct Word { let word: String; let range: Range<String.Index> }

    private static func words(of text: String) -> [Word] {
        var found: [Word] = []
        var index = text.startIndex
        while index < text.endIndex {
            guard text[index].isLetter || text[index].isNumber else {
                index = text.index(after: index)
                continue
            }
            let end = text[index...].firstIndex { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" } ?? text.endIndex
            found.append(Word(word: text[index..<end].lowercased().filter { $0.isLetter || $0.isNumber }, range: index..<end))
            index = end
        }
        return found
    }

    private static func phrase(at words: [Word]) -> (words: [String], isQuiet: Bool)? {
        for (list, isQuiet) in [(quiets, true), (waits, false)] {
            for phrase in list {
                let parts = phrase.split(separator: " ").map(String.init)
                if words.count >= parts.count, zip(words, parts).allSatisfy({ $0.word == $1 }) { return (parts, isQuiet) }
            }
        }
        return nil
    }

    private static func meaning(of words: [Word], in heard: String, named: Bool) -> Cut {
        guard let first = words.first, let last = words.last else { return .wait(named: named) }
        let point = words.drop { openers.contains($0.word) }.map { $0 }
        if let phrase = phrase(at: point), point.dropFirst(phrase.words.count).allSatisfy({ politeness.contains($0.word) }) {
            return phrase.isQuiet ? .quiet(phrase.words.joined(separator: " "), named: named) : .wait(named: named)
        }
        return .request(String(heard[first.range.lowerBound..<last.range.upperBound]) + heard[last.range.upperBound...].prefix { ".?!".contains($0) }, named: named)
    }
}
