import Foundation

/// Hands-free: Buddy keeps listening, and works out by itself when you have finished a sentence.
enum HandsFree {
    /// Words nobody ends a request on, so a pause after one is a pause for thought.
    private static let unfinished: Set<String> = [
        "and", "or", "but", "with", "to", "the", "a", "an", "of", "for", "in", "on", "at", "about", "from", "into", "my", "your",
        "then", "so", "because", "if", "when", "that", "please", "could", "can", "would", "um", "uh", "like",
    ]

    /// How long a silence has to last, after `heard`, to count as the end.
    static func pause(after heard: String) -> TimeInterval {
        let words = heard.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
        guard let last = words.last else { return 1.2 }
        if unfinished.contains(last) || heard.hasSuffix(",") { return 2.6 }
        // "Stop" and "scroll down" shouldn't wait; "open Notes" may still go on.
        switch QuickCommand.parse(heard) {
        case .open?, .type?: return 1.1
        // A few words can be the start of more; a whole sentence usually is one, and a question mark says so.
        case nil: return words.count < 5 ? 1.2 : heard.hasSuffix("?") ? 0.75 : 0.95
        default: return 0.6
        }
    }

    /// With nothing said for this long, the microphone goes off.
    static let givesUpAfter: TimeInterval = 180

    /// What Claude answers when it overheard something that wasn't for it.
    static let notForMe = "[SKIP]"
    static let instructions = """
        They are talking to you hands-free, so you may also hear them talk to somebody else, or a video. \
        If what you heard clearly isn't meant for you, reply with exactly \(notForMe) and nothing else.
        """
}
