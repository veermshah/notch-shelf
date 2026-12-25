import Foundation

/// What Buddy knows about GoldenNotch itself: the app's own README, shipped inside the app, so
/// "how do I turn off the eye breaks?" or "what does the drop square do?" gets a real answer.
enum SelfGuide {
    /// README sections that are about using the app (not about building or releasing it).
    static let skipped: Set<String> = [
        "Install (download)", "Making a release", "Website", "Build and run from source", "How it works",
        "Ideas borrowed from other notch apps",
    ]

    /// Keeps the parts worth sending and drops the rest, section by section.
    static func trim(_ readme: String, limit: Int = 30_000) -> String {
        var kept: [String] = []
        var keeping = true
        for line in readme.components(separatedBy: "\n") {
            if line.hasPrefix("## ") {
                keeping = !skipped.contains(String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces))
            }
            // Pictures and the links under them say nothing in words.
            if keeping, !line.hasPrefix("[!["), !line.hasPrefix("!["), !line.hasPrefix("[Watch") { kept.append(line) }
        }
        return String(kept.joined(separator: "\n").prefix(limit))
    }

    /// Read once; nil in builds that don't carry the file.
    static let text: String? = {
        guard let url = Bundle.main.url(forResource: "GoldenNotchGuide", withExtension: "md"),
              let readme = try? String(contentsOf: url, encoding: .utf8), !readme.isEmpty else { return nil }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return """
        You live inside GoldenNotch\(version.isEmpty ? "" : " \(version)"), the notch app described below. When they ask about GoldenNotch, the notch, \
        its sections, settings or shortcuts, or about you, answer from this description: say where the thing is and how to use it. \
        If the description doesn't cover it, say you're not sure rather than guess.

        \(trim(readme))
        """
    }()
}
