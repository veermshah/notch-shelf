import Combine
import SwiftUI

/// What the notch looks like when Claude or Buddy talk to you: black, quiet white, and one accent, the gold light of
/// the icon. Gold means "this is for you"; nothing else in the notch uses it.
extension Theme {
    static let gold = Color(red: 0.941, green: 0.725, blue: 0.353)
}

/// Buddy, as a small light: the one behind the notch in the icon. It breathes while Buddy thinks and swells with the
/// voice while it talks.
struct BuddyLight: View {
    static let symbolName = "buddy.light"

    enum Mood { case still, thinking }
    var size: CGFloat = 16
    var mood = Mood.still
    /// How loud Buddy is, while this light is the one that is talking.
    var voice: AnyPublisher<Float?, Never>?
    @State private var breathes = false
    @State private var level: Float = 0

    var body: some View {
        Circle()
            .fill(RadialGradient(stops: [
                .init(color: Color(red: 1, green: 0.955, blue: 0.84), location: 0),
                .init(color: Color(red: 1, green: 0.90, blue: 0.70), location: 0.22),
                .init(color: Color(red: 0.965, green: 0.784, blue: 0.451), location: 0.46),
                .init(color: Theme.gold.opacity(0.34), location: 0.74),
                .init(color: Theme.gold.opacity(0), location: 1),
            ], center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
            .scaleEffect(1 + 0.3 * CGFloat(level))
            .scaleEffect(breathes ? 1.12 : (mood == .thinking ? 0.82 : 1))
            .opacity(mood == .thinking && !breathes ? 0.65 : 1)
            // Only the size and the brightness: if the line it stands in moves, it must not swing back and forth.
            .animation(breathes ? .easeInOut(duration: 0.75).repeatForever(autoreverses: true) : .easeOut(duration: 0.25), value: breathes)
            .onAppear { breathes = mood == .thinking && !Motion.reduced }
            .onChange(of: mood) { breathes = $0 == .thinking && !Motion.reduced }
            .onReceive(voice ?? Empty<Float?, Never>().eraseToAnyPublisher()) { loudness in
                withAnimation(.linear(duration: 0.08)) { level = Motion.reduced ? 0 : (loudness ?? 0) }
            }
            // Something else is talking now, or nothing: it doesn't stay swollen.
            .onChange(of: voice == nil) { if $0 { level = 0 } }
            .accessibilityHidden(true)
    }
}

/// Keys drawn small, for a hint beside what they do: "⌃⌥⌘Y" as four caps.
struct KeyCaps: View {
    let keys: String
    var onGold = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(String(key))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(onGold ? Color.black.opacity(0.62) : Color.white.opacity(0.68))
                    .frame(width: 15, height: 15)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(onGold ? Color.black.opacity(0.13) : Color.white.opacity(0.1)))
            }
        }
        .fixedSize()
        .accessibilityLabel(keys)
    }

    /// "⌃⌥⌘Y Allow   ⌃⌥⌘N Deny" as pairs of keys and what they do.
    static func pairs(_ hint: String) -> [(keys: String, does: String)] {
        hint.components(separatedBy: "   ").compactMap { part in
            let words = part.split(separator: " ", maxSplits: 1).map(String.init)
            return words.count == 2 ? (words[0], words[1]) : nil
        }
    }
}

/// The buttons that answer Claude or Buddy: gold for yes, quiet for no.
struct AnswerButtonStyle: ButtonStyle {
    var isYes = false

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, isYes: isYes)
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isYes: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var hover = false

        var body: some View {
            let pressed = configuration.isPressed
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 13)
                .frame(height: 28)
                .foregroundStyle(isYes && isEnabled ? Color(red: 0.1, green: 0.07, blue: 0.015) : Color.white.opacity(isEnabled ? 1 : 0.55))
                .background(Capsule().fill(isYes && isEnabled ? Theme.gold.opacity(pressed ? 0.8 : hover ? 1 : 0.95) : Color.white.opacity(pressed ? 0.2 : hover ? 0.16 : 0.1)))
                .scaleEffect(pressed ? 0.97 : 1)
                .animation(Motion.spring(response: 0.2, dampingFraction: 0.75), value: pressed)
                .contentShape(Capsule())
                .onHover { hover = $0 }
        }
    }
}

/// Time left to answer, as a thin ring that empties.
struct CountdownRing: View {
    let deadline: Date
    let total: TimeInterval
    var size: CGFloat = 17
    @State private var remaining: CGFloat = 1

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.14), lineWidth: 1.8)
            Circle().trim(from: 0, to: remaining)
                .stroke(Theme.gold, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .onAppear {
            // From the real time left, so opening the panel again doesn't refill it.
            let left = max(0, deadline.timeIntervalSinceNow)
            remaining = total > 0 ? min(1, CGFloat(left / total)) : 0
            if left > 0 { withAnimation(.linear(duration: left)) { remaining = 0 } }
        }
        .accessibilityHidden(true)
    }
}

/// A shell command made easy to read: what runs stands out, what joins the commands is gold, and each one starts on
/// its own line. Not a character is changed; a line break after "&&", "||", "|" or ";" means nothing to the shell, so
/// it can still be copied and run.
enum CommandLook {
    enum Role: Equatable { case program, rest, joint, lineBreak }

    struct Piece: Equatable {
        let text: String
        let role: Role
    }

    static func pieces(_ command: String) -> [Piece] {
        // Several lines, a here-document, or a very long one: shown exactly as they are.
        guard command.utf8.count < 4_000, !command.contains(where: \.isNewline), !command.contains("<<") else { return [Piece(text: command, role: .rest)] }
        var pieces: [Piece] = [], word = "", isProgram = true
        var quote: Character?, escapes = false, depth = 0, previous: Character = " "
        let letters = Array(command)
        var index = 0

        func finishWord() {
            guard !word.isEmpty else { return }
            // "FOO=bar program": the program is still to come.
            let isSetting = isProgram && word.range(of: "^[A-Za-z_][A-Za-z0-9_]*=", options: .regularExpression) != nil
            pieces.append(Piece(text: word, role: isProgram && !isSetting ? .program : .rest))
            if isProgram, !isSetting { isProgram = false }
            word = ""
        }

        while index < letters.count {
            let letter = letters[index]
            // A backslash keeps the next letter from meaning anything, except between single quotes. $'…' is another matter.
            if previous == "\\", quote != "'" || escapes {
                word.append(letter)
                previous = " "
                index += 1
                continue
            }
            if let open = quote {
                word.append(letter)
                if letter == open { quote = nil }
            } else if letter == "\"" || letter == "'" || letter == "`" {
                quote = letter
                escapes = letter == "'" && previous == "$"
                word.append(letter)
            } else if letter == "(" || letter == "{" {
                depth += 1
                word.append(letter)
            } else if letter == ")" || letter == "}" {
                depth = max(0, depth - 1)
                word.append(letter)
            } else if depth == 0, let joint = joint(in: letters, at: index, after: previous) {
                finishWord()
                var end = index + joint
                pieces.append(Piece(text: String(letters[index..<end]), role: .joint))
                let gap = end
                while end < letters.count, letters[end] == " " { end += 1 }
                if end > gap { pieces.append(Piece(text: String(letters[gap..<end]), role: .rest)) }
                if end < letters.count { pieces.append(Piece(text: "\n", role: .lineBreak)) }
                isProgram = true
                previous = " "
                index = end
                continue
            } else if depth == 0, letter == " " || letter == "\t" {
                finishWord()
                pieces.append(Piece(text: String(letter), role: .rest))
            } else {
                word.append(letter)
            }
            previous = letter
            index += 1
        }
        finishWord()
        return pieces
    }

    /// How long the operator here is, if there is one.
    private static func joint(in letters: [Character], at index: Int, after previous: Character) -> Int? {
        let next = index + 1 < letters.count ? letters[index + 1] : " "
        switch letters[index] {
        // Not the one in "2>&1", "<&3" or "&>log".
        case "&": return next == "&" ? 2 : (previous == ">" || previous == "<" || next == ">" ? nil : 1)
        // ">|" writes to a file.
        case "|": return previous == ">" ? nil : (next == "|" || next == "&" ? 2 : 1)
        case ";": return next == ";" || previous == ";" ? nil : 1
        default: return nil
        }
    }

    /// Characters that don't show, or turn the text around, spelled out: "⟨U+202E⟩". What you read is what runs.
    static func visible(_ text: String) -> String {
        func isHidden(_ scalar: Unicode.Scalar) -> Bool {
            if scalar == "\n" || scalar == "\t" { return false }
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: return true
            default: return false
            }
        }
        guard text.unicodeScalars.contains(where: isHidden) else { return text }
        var shown = String.UnicodeScalarView(), previous: Unicode.Scalar = " "
        let scalars = Array(text.unicodeScalars)
        for (index, scalar) in scalars.enumerated() {
            let next = index + 1 < scalars.count ? scalars[index + 1] : " "
            // The end of a line in a Windows file, and what holds a family emoji together.
            let isUsual = (scalar == "\r" && next == "\n") || (scalar == "\u{200D}" && next.properties.isEmoji && next.value > 0xFF && (previous.properties.isEmoji || previous == "\u{FE0F}") && previous.value > 0xFF)
            if isHidden(scalar), !isUsual {
                shown.append(contentsOf: "⟨U+\(String(format: "%04X", scalar.value))⟩".unicodeScalars)
            } else {
                shown.append(scalar)
            }
            previous = scalar
        }
        return String(shown)
    }

    /// As it is shown, line breaks included.
    static func text(_ command: String) -> String { pieces(command).map(\.text).joined() }

    /// `inOneLine`: for a place with room for one line only, where a second one would be hidden.
    static func styled(_ command: String, size: CGFloat, inOneLine: Bool = false) -> AttributedString {
        var whole = AttributedString()
        for piece in pieces(command) where !(inOneLine && piece.role == .lineBreak) {
            var part = AttributedString(piece.text)
            part.font = .system(size: size, weight: piece.role == .program ? .semibold : .regular, design: .monospaced)
            switch piece.role {
            case .program: part.foregroundColor = .white
            case .joint: part.foregroundColor = Theme.gold
            case .rest, .lineBreak: part.foregroundColor = Color.white.opacity(0.78)
            }
            whole += part
        }
        return whole
    }
}
