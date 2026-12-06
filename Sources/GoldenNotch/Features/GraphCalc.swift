import AppKit
import SwiftUI

/// A graphing calculator that floats over your screen (Command-Shift-J), with the key layout of a
/// school graphing calculator: 2nd and alpha layers, a home screen, Y=, graphs with trace and
/// calculate, a table, and menus. GoldenNotch's own maths; no calculator's software is inside.
enum GraphMath {
    /// Works out an expression as it is shown on the calculator's screen.
    /// A missing closing bracket at the end is allowed, like on a handheld.
    static func evaluate(_ text: String, x: Double? = nil, ans: Double = 0, degrees: Bool = false, vars: [String: Double] = [:]) -> Double? {
        run(text, x: x, ans: ans, degrees: degrees, vars: vars).value
    }

    /// The value, and whether the text made sense at all (so a sum that can't be worked out, like 1/0,
    /// can be told apart from one that is mistyped).
    static func run(_ text: String, x: Double? = nil, ans: Double = 0, degrees: Bool = false, vars: [String: Double] = [:]) -> (value: Double?, understood: Bool) {
        var all = vars
        if let x { all["X"] = x }
        var parser = Parser(chars: Array(text.replacingOccurrences(of: " ", with: "")), ans: ans, degrees: degrees, vars: all)
        guard !parser.chars.isEmpty, let value = parser.expression(), parser.index == parser.chars.count else { return (nil, parser.mathProblem) }
        return (value.isFinite ? value : nil, true)
    }

    /// Up to 10 significant digits, the way a calculator shows a result.
    static func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        let size = abs(value)
        if size >= 1e10 || size < 1e-4 {
            var text = String(format: "%.9e", value)
            let parts = text.split(separator: "e")
            if parts.count == 2, let power = Int(parts[1]) {
                var mantissa = String(parts[0])
                while mantissa.contains("."), mantissa.hasSuffix("0") { mantissa.removeLast() }
                if mantissa.hasSuffix(".") { mantissa.removeLast() }
                text = "\(mantissa)ᴇ\(power)"
            }
            return text
        }
        var text = String(format: "%.10g", value)
        if text.contains("e") { text = String(format: "%.10f", value) }
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text == "-0" ? "0" : text
    }

    /// A value as a fraction when it is one with a small denominator; otherwise the decimal.
    static func fraction(_ value: Double) -> String {
        guard value.isFinite, abs(value) < 1e9, value != value.rounded() else { return format(value) }
        var (h0, h1, k0, k1) = (0.0, 1.0, 1.0, 0.0)
        var rest = abs(value)
        for _ in 0..<20 {
            let whole = rest.rounded(.down)
            (h0, h1) = (h1, whole * h1 + h0)
            (k0, k1) = (k1, whole * k1 + k0)
            if k1 > 9999 { break }
            if abs(abs(value) - h1 / k1) < 1e-10 { return "\(value < 0 ? "-" : "")\(Int(h1))/\(Int(k1))" }
            let part = rest - whole
            if part < 1e-12 { break }
            rest = 1 / part
        }
        return format(value)
    }

    static let functions = ["sin⁻¹(", "cos⁻¹(", "tan⁻¹(", "sin(", "cos(", "tan(", "ln(", "log(", "³√(", "√(", "abs(", "round(", "min(", "max(", "nDeriv(", "fnInt("]
    /// Everything typed as one piece, so one press of del removes it whole.
    static let tokens = functions + ["Ans", "10^(", "e^(", "⁻¹", "►Frac", "►Dec", " nCr ", " nPr "]

    private struct Parser {
        let chars: [Character]
        let ans: Double
        let degrees: Bool
        let vars: [String: Double]
        var index = 0
        var depth = 0
        /// Set when the text was fine but the sum has no answer (a factorial of 2.5, say).
        var mathProblem = false

        var peek: Character? { index < chars.count ? chars[index] : nil }

        func starts(_ word: String) -> Bool {
            let letters = Array(word)
            guard index + letters.count <= chars.count else { return false }
            return Array(chars[index..<index + letters.count]) == letters
        }

        static func isVariable(_ character: Character) -> Bool {
            character == "θ" || (character.isASCII && character.isLetter && character.isUppercase)
        }

        mutating func expression() -> Double? {
            guard var value = term() else { return nil }
            while let op = peek, op == "+" || op == "-" || op == "−" {
                index += 1
                guard let next = term() else { return nil }
                value = op == "+" ? value + next : value - next
            }
            return value
        }

        mutating func term() -> Double? {
            guard var value = unary() else { return nil }
            while let op = peek {
                if op == "*" || op == "×" {
                    index += 1
                    guard let next = unary() else { return nil }
                    value *= next
                } else if op == "/" || op == "÷" {
                    index += 1
                    guard let next = unary() else { return nil }
                    value /= next
                } else if starts("nCr") || starts("nPr") {
                    let choose = starts("nCr")
                    index += 3
                    guard let next = unary() else { return nil }
                    guard let top = Self.factorial(value), let under = Self.factorial(value - next), let other = Self.factorial(next) else {
                        mathProblem = true
                        return nil
                    }
                    value = choose ? (top / (under * other)).rounded() : (top / under).rounded()
                } else if (op.isWholeNumber && op.isASCII) || op == "." || op == "(" || op == "π" || op == "e" || Self.isVariable(op) || startsFunction() {
                    // 2X, 3(4), 2sin(X): written next to each other means multiplied.
                    guard let next = power() else { return nil }
                    value *= next
                } else {
                    break
                }
            }
            return value
        }

        func startsFunction() -> Bool { GraphMath.functions.contains { starts($0) } }

        static func factorial(_ value: Double) -> Double? {
            guard value >= 0, value <= 170, value == value.rounded() else { return nil }
            return value < 2 ? 1 : (2...Int(value)).reduce(1.0) { $0 * Double($1) }
        }

        mutating func unary() -> Double? {
            if peek == "-" || peek == "−" {
                index += 1
                guard let value = unary() else { return nil }
                return -value
            }
            return power()
        }

        mutating func power() -> Double? {
            guard var base = primary() else { return nil }
            while true {
                if starts("⁻¹") {
                    index += 2
                    base = 1 / base
                } else if peek == "²" {
                    index += 1
                    base *= base
                } else if peek == "³" && !starts("³√(") {
                    index += 1
                    base = base * base * base
                } else if peek == "!" {
                    index += 1
                    guard let result = Self.factorial(base) else {
                        mathProblem = true
                        return nil
                    }
                    base = result
                } else {
                    break
                }
            }
            if peek == "^" {
                index += 1
                guard let exponent = unary() else { return nil }
                base = pow(base, exponent)
            }
            return base
        }

        mutating func closing() {
            if peek == ")" { index += 1 }
        }

        /// The pieces between the commas of a function whose first piece is itself an expression
        /// to work out several times (nDeriv, fnInt), left as text.
        mutating func rawArguments() -> [String] {
            var pieces: [String] = [""]
            var nesting = 0
            while let next = peek {
                if next == ")" && nesting == 0 { break }
                if next == "(" { nesting += 1 }
                if next == ")" { nesting -= 1 }
                if next == "," && nesting == 0 { pieces.append("") } else { pieces[pieces.count - 1].append(next) }
                index += 1
            }
            closing()
            return pieces
        }

        func value(of text: String, setting name: String? = nil, to number: Double = 0) -> Double? {
            var changed = vars
            if let name { changed[name] = number }
            return GraphMath.evaluate(text, ans: ans, degrees: degrees, vars: changed)
        }

        mutating func primary() -> Double? {
            depth += 1
            defer { depth -= 1 }
            guard depth < 60, let next = peek else { return nil }
            if next == "(" {
                index += 1
                guard let value = expression() else { return nil }
                closing()
                return value
            }
            if next == "π" {
                index += 1
                return .pi
            }
            if starts("Ans") {
                index += 3
                return ans
            }
            if starts("nDeriv(") || starts("fnInt(") {
                let slope = starts("nDeriv(")
                index += slope ? 7 : 6
                let pieces = rawArguments()
                guard pieces.count == (slope ? 3 : 4), pieces[1].count == 1 else { return nil }
                let name = pieces[1]
                if slope {
                    guard let at = value(of: pieces[2]) else { return nil }
                    let step = 1e-4
                    guard let high = value(of: pieces[0], setting: name, to: at + step), let low = value(of: pieces[0], setting: name, to: at - step) else {
                        mathProblem = true
                        return nil
                    }
                    return ((high - low) / (2 * step) * 1e8).rounded() / 1e8
                }
                guard let from = value(of: pieces[2]), let to = value(of: pieces[3]) else { return nil }
                // Simpson's rule over 400 slices.
                let slices = 400
                let width = (to - from) / Double(slices)
                var total = 0.0
                for step in 0...slices {
                    guard let y = value(of: pieces[0], setting: name, to: from + width * Double(step)) else {
                        mathProblem = true
                        return nil
                    }
                    total += y * (step == 0 || step == slices ? 1 : (step % 2 == 1 ? 4 : 2))
                }
                return (total * width / 3 * 1e9).rounded() / 1e9
            }
            for name in GraphMath.functions where starts(name) {
                index += name.count
                guard let inner = expression() else { return nil }
                var others: [Double] = []
                while peek == "," {
                    index += 1
                    guard let more = expression() else { return nil }
                    others.append(more)
                }
                closing()
                let toRadians = degrees ? Double.pi / 180 : 1
                switch name {
                case "sin(": return sin(inner * toRadians)
                case "cos(": return cos(inner * toRadians)
                case "tan(": return tan(inner * toRadians)
                case "sin⁻¹(": return asin(inner) / toRadians
                case "cos⁻¹(": return acos(inner) / toRadians
                case "tan⁻¹(": return atan(inner) / toRadians
                case "ln(": return log(inner)
                case "log(": return log10(inner)
                case "√(": return sqrt(inner)
                case "³√(": return cbrt(inner)
                case "round(":
                    let scale = pow(10, (others.first ?? 9).rounded())
                    return (inner * scale).rounded() / scale
                case "min(": return ([inner] + others).min()
                case "max(": return ([inner] + others).max()
                default: return abs(inner)
                }
            }
            if next == "e" {
                index += 1
                return M_E
            }
            if Self.isVariable(next) {
                index += 1
                return vars[String(next)] ?? 0
            }
            var digits = ""
            while let digit = peek, (digit.isWholeNumber && digit.isASCII) || digit == "." {
                digits.append(digit)
                index += 1
            }
            // "ᴇ" between digits is "times ten to the".
            if !digits.isEmpty, peek == "ᴇ" {
                var look = index + 1
                var exponent = ""
                if look < chars.count, chars[look] == "-" || chars[look] == "−" {
                    exponent = "-"
                    look += 1
                }
                while look < chars.count, chars[look].isASCII && chars[look].isNumber {
                    exponent.append(chars[look])
                    look += 1
                }
                if exponent.contains(where: { $0.isASCII && $0.isNumber }) {
                    index = look
                    digits += "e" + exponent
                }
            }
            return Double(digits)
        }
    }
}

/// One line being typed: pieces ("sin(" is one piece) and where the cursor is among them.
struct CalcField: Equatable {
    var tokens: [String] = []
    var cursor = 0

    init() {}
    init(text: String) {
        tokens = text.map(String.init)
        cursor = tokens.count
    }

    var text: String { tokens.joined() }
    var isEmpty: Bool { tokens.isEmpty }

    mutating func insert(_ token: String) {
        guard tokens.count < 80 else { return }
        tokens.insert(token, at: cursor)
        cursor += 1
    }

    /// Removes what is under the cursor, or the piece before it at the end of the line.
    mutating func delete() {
        if cursor < tokens.count { tokens.remove(at: cursor) } else if cursor > 0 {
            cursor -= 1
            tokens.remove(at: cursor)
        }
    }

    mutating func move(_ step: Int) { cursor = min(max(cursor + step, 0), tokens.count) }
    mutating func clear() { self = CalcField() }
}

struct CalcKey: Identifiable {
    enum Style { case top, dark, number, op, second, alpha }
    let id: String
    let label: String
    var second = ""
    var alpha = ""
    var style: Style = .dark

    static let top: [CalcKey] = [
        .init(id: "y=", label: "Y=", second: "STAT PLOT", alpha: "F1", style: .top), .init(id: "window", label: "WINDOW", second: "TBLSET", alpha: "F2", style: .top),
        .init(id: "zoom", label: "ZOOM", second: "FORMAT", alpha: "F3", style: .top), .init(id: "trace", label: "TRACE", second: "CALC", alpha: "F4", style: .top),
        .init(id: "graph", label: "GRAPH", second: "TABLE", alpha: "F5", style: .top),
    ]
    static let edit: [[CalcKey]] = [
        [.init(id: "2nd", label: "2ND", style: .second), .init(id: "mode", label: "MODE", second: "QUIT"), .init(id: "del", label: "DEL", second: "INS")],
        [.init(id: "alpha", label: "ALPHA", second: "A-LOCK", style: .alpha), .init(id: "xtn", label: "X,T,θ,n", second: "LINK"), .init(id: "stat", label: "STAT", second: "LIST")],
    ]
    static let rows: [[CalcKey]] = [
        [.init(id: "math", label: "MATH", second: "TEST", alpha: "A"), .init(id: "apps", label: "APPS", second: "ANGLE", alpha: "B"), .init(id: "prgm", label: "PRGM", second: "DRAW", alpha: "C"),
         .init(id: "vars", label: "VARS", second: "DISTR"), .init(id: "clear", label: "CLEAR")],
        [.init(id: "inv", label: "X⁻¹", second: "MATRIX", alpha: "D"), .init(id: "sin", label: "SIN", second: "SIN⁻¹", alpha: "E"), .init(id: "cos", label: "COS", second: "COS⁻¹", alpha: "F"),
         .init(id: "tan", label: "TAN", second: "TAN⁻¹", alpha: "G"), .init(id: "pow", label: "^", second: "π", alpha: "H")],
        [.init(id: "sq", label: "X²", second: "√", alpha: "I"), .init(id: "comma", label: ",", second: "EE", alpha: "J"), .init(id: "lparen", label: "(", second: "{", alpha: "K"),
         .init(id: "rparen", label: ")", second: "}", alpha: "L"), .init(id: "div", label: "÷", second: "e", alpha: "M", style: .op)],
        [.init(id: "log", label: "LOG", second: "10ˣ", alpha: "N"), .init(id: "7", label: "7", second: "u", alpha: "O", style: .number), .init(id: "8", label: "8", second: "v", alpha: "P", style: .number),
         .init(id: "9", label: "9", second: "w", alpha: "Q", style: .number), .init(id: "mul", label: "×", second: "[", alpha: "R", style: .op)],
        [.init(id: "ln", label: "LN", second: "eˣ", alpha: "S"), .init(id: "4", label: "4", second: "L4", alpha: "T", style: .number), .init(id: "5", label: "5", second: "L5", alpha: "U", style: .number),
         .init(id: "6", label: "6", second: "L6", alpha: "V", style: .number), .init(id: "sub", label: "−", second: "]", alpha: "W", style: .op)],
        [.init(id: "sto", label: "STO→", second: "RCL", alpha: "X"), .init(id: "1", label: "1", second: "L1", alpha: "Y", style: .number), .init(id: "2", label: "2", second: "L2", alpha: "Z", style: .number),
         .init(id: "3", label: "3", second: "L3", alpha: "θ", style: .number), .init(id: "add", label: "+", second: "MEM", alpha: "\"", style: .op)],
        [.init(id: "on", label: "ON", second: "OFF"), .init(id: "0", label: "0", second: "CATALOG", alpha: "␣", style: .number), .init(id: "dot", label: ".", second: "i", alpha: ":", style: .number),
         .init(id: "neg", label: "(-)", second: "ANS", alpha: "?", style: .number), .init(id: "enter", label: "ENTER", second: "ENTRY", alpha: "SOLVE", style: .op)],
    ]
    static let all: [CalcKey] = top + edit.flatMap { $0 } + rows.flatMap { $0 }
}

@MainActor
final class GraphCalcModel: ObservableObject {
    enum Screen: Equatable { case home, functions, graph, window, table, menu }

    struct Line: Identifiable {
        let id = UUID()
        let entry: String
        let result: String
    }

    struct Menu {
        struct Item {
            let key: String
            let label: String
            let action: String
        }
        let title: String
        let items: [Item]
        var selected = 0
    }

    static let windowNames = ["Xmin", "Xmax", "Xscl", "Ymin", "Ymax", "Yscl"]
    static let standardWindow = ["-10", "10", "1", "-10", "10", "1"]

    @Published var screen: Screen = .home
    @Published var entry = CalcField()
    @Published var history: [Line] = []
    @Published var functions = Array(repeating: CalcField(), count: 6)
    @Published var window = GraphCalcModel.standardWindow.map(CalcField.init(text:))
    @Published var row = 0
    @Published var second = false
    @Published var alpha = false
    @Published var alphaLock = false
    @Published var degrees = false
    @Published var tracing = false
    @Published var traceX = 0.0
    @Published var traceRow = 0
    @Published var traceLabel = ""
    @Published var freeCursor: CGPoint?
    @Published var tableStart = 0.0
    @Published var menu: Menu?
    @Published var message: String?
    private(set) var vars: [String: Double] = [:]
    private(set) var ans = 0.0
    private var recall = 0
    private var returnTo: Screen = .home
    var onClose: (() -> Void)?

    static let primaryInsert: [String: String] = [
        "xtn": "X", "inv": "⁻¹", "sin": "sin(", "cos": "cos(", "tan": "tan(", "pow": "^", "sq": "²", "comma": ",", "lparen": "(", "rparen": ")",
        "div": "/", "log": "log(", "mul": "*", "ln": "ln(", "sub": "−", "sto": "→", "add": "+", "dot": ".", "neg": "-",
    ]
    static let secondInsert: [String: String] = [
        "sin": "sin⁻¹(", "cos": "cos⁻¹(", "tan": "tan⁻¹(", "pow": "π", "sq": "√(", "comma": "ᴇ", "div": "e", "log": "10^(", "ln": "e^(", "neg": "Ans",
    ]

    /// The window as numbers; the standard one if what's typed doesn't make sense.
    var bounds: (xmin: Double, xmax: Double, ymin: Double, ymax: Double) {
        let values = window.map { GraphMath.evaluate($0.text, ans: ans, degrees: degrees, vars: vars) }
        if let xmin = values[0], let xmax = values[1], let ymin = values[3], let ymax = values[4], xmax > xmin, ymax > ymin {
            return (xmin, xmax, ymin, ymax)
        }
        return (-10, 10, -10, 10)
    }

    var scales: (x: Double, y: Double) {
        let x = GraphMath.evaluate(window[2].text, ans: ans, degrees: degrees, vars: vars) ?? 1
        let y = GraphMath.evaluate(window[5].text, ans: ans, degrees: degrees, vars: vars) ?? 1
        return (x > 0 ? x : 1, y > 0 ? y : 1)
    }

    var usedRows: [Int] { functions.indices.filter { !functions[$0].isEmpty } }

    func value(of row: Int, at x: Double) -> Double? {
        guard functions.indices.contains(row), !functions[row].isEmpty else { return nil }
        return GraphMath.evaluate(functions[row].text, x: x, ans: ans, degrees: degrees, vars: vars)
    }

    /// Which screen typing goes to (the one behind a menu while a menu is up).
    private var typingScreen: Screen { screen == .menu ? returnTo : screen }

    private func edit(_ change: (inout CalcField) -> Void) {
        switch typingScreen {
        case .functions: change(&functions[row])
        case .window: change(&window[row])
        default: change(&entry)
        }
    }

    var activeField: CalcField {
        switch typingScreen {
        case .functions: return functions[row]
        case .window: return window[row]
        default: return entry
        }
    }

    // MARK: Keys

    func press(_ id: String) {
        message = nil
        let wasSecond = second
        let wasAlpha = alpha
        if id != "2nd" { second = false }
        if id != "alpha", !alphaLock { alpha = false }

        switch id {
        case "2nd":
            second.toggle()
            return
        case "alpha":
            if wasSecond {
                alphaLock = true
                alpha = true
            } else if alpha {
                alpha = false
                alphaLock = false
            } else {
                alpha = true
            }
            second = false
            return
        default:
            break
        }

        if screen == .menu, handleMenu(id) { return }

        if wasAlpha, let key = CalcKey.all.first(where: { $0.id == id }), !key.alpha.isEmpty, !["up", "down", "left", "right"].contains(id) {
            let letter = key.alpha
            if letter.count == 1, letter == "θ" || (letter.first?.isLetter == true) { insert(letter) } else { unavailable(letter) }
            return
        }

        if wasSecond {
            pressSecond(id)
            return
        }

        switch id {
        case "y=":
            show(.functions)
        case "window":
            show(.window)
        case "zoom":
            open(Menu(title: "ZOOM", items: [
                .init(key: "2", label: "Zoom In", action: "zoom:in"), .init(key: "3", label: "Zoom Out", action: "zoom:out"),
                .init(key: "4", label: "ZDecimal", action: "zoom:decimal"), .init(key: "5", label: "ZSquare", action: "zoom:square"),
                .init(key: "6", label: "ZStandard", action: "zoom:standard"), .init(key: "7", label: "ZTrig", action: "zoom:trig"),
                .init(key: "0", label: "ZoomFit", action: "zoom:fit"),
            ]))
        case "trace":
            startTrace()
        case "graph":
            show(.graph)
        case "mode":
            open(Menu(title: "MODE", items: [
                .init(key: "1", label: "Radian" + (degrees ? "" : "  ✓"), action: "mode:radian"),
                .init(key: "2", label: "Degree" + (degrees ? "  ✓" : ""), action: "mode:degree"),
            ]))
        case "math":
            open(Menu(title: "MATH", items: [
                .init(key: "1", label: "►Frac", action: "insert:►Frac"), .init(key: "2", label: "►Dec", action: "insert:►Dec"),
                .init(key: "3", label: "³", action: "insert:³"), .init(key: "4", label: "³√(", action: "insert:³√("),
                .init(key: "5", label: "abs(", action: "insert:abs("), .init(key: "6", label: "round(", action: "insert:round("),
                .init(key: "7", label: "min(", action: "insert:min("), .init(key: "8", label: "nDeriv(", action: "insert:nDeriv("),
                .init(key: "9", label: "fnInt(", action: "insert:fnInt("), .init(key: "0", label: "max(", action: "insert:max("),
                .init(key: "", label: "!", action: "insert:!"), .init(key: "", label: "nCr", action: "insert: nCr "), .init(key: "", label: "nPr", action: "insert: nPr "),
            ]))
        case "del":
            if screen == .graph || screen == .table { show(.home) } else { edit { $0.delete() } }
        case "clear":
            if screen == .graph || screen == .table { show(.home) } else if activeField.isEmpty, screen == .home { history.removeAll() } else { edit { $0.clear() } }
        case "enter":
            enter()
        case "up", "down", "left", "right":
            arrow(id)
        case "on":
            break
        case "stat", "apps", "prgm", "vars":
            unavailable(id.uppercased())
        default:
            if let token = Self.primaryInsert[id] { insert(token) } else if id.count == 1, id.first?.isNumber == true { insert(id) }
        }
    }

    private func pressSecond(_ id: String) {
        if let token = Self.secondInsert[id] {
            insert(token)
            return
        }
        switch id {
        case "mode":
            show(.home)
        case "trace":
            open(Menu(title: "CALCULATE", items: [
                .init(key: "2", label: "zero", action: "calc:zero"), .init(key: "3", label: "minimum", action: "calc:minimum"),
                .init(key: "4", label: "maximum", action: "calc:maximum"), .init(key: "5", label: "intersect", action: "calc:intersect"),
                .init(key: "6", label: "dy/dx", action: "calc:slope"),
            ]))
        case "graph":
            show(.table)
        case "enter":
            recallEntry(older: true)
        case "clear":
            history.removeAll()
            edit { $0.clear() }
        case "del":
            break
        case "on":
            onClose?()
        default:
            unavailable(CalcKey.all.first { $0.id == id }?.second ?? id)
        }
    }

    private func unavailable(_ name: String) {
        message = "\(name) isn't in this calculator"
    }

    private func show(_ next: Screen) {
        screen = next
        menu = nil
        row = 0
        tracing = false
        traceLabel = ""
        if next != .graph { freeCursor = nil }
    }

    private func open(_ next: Menu) {
        if screen != .menu { returnTo = screen }
        menu = next
        screen = .menu
    }

    private func insert(_ token: String) {
        if screen == .graph || screen == .table { show(.home) }
        // Starting a line with an operator carries on from the last answer.
        if typingScreen == .home, entry.isEmpty, ["+", "−", "*", "/", "^", "²", "⁻¹", "→", "!", "³", "►Frac", "►Dec"].contains(token), !history.isEmpty {
            entry.insert("Ans")
        }
        edit { $0.insert(token) }
        recall = 0
    }

    /// An answer as other apps expect it: a plain minus sign and "e" for the exponent.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "ᴇ", with: "e")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Text copied elsewhere, rewritten the way this calculator types it: "1,234.50" is 1234.50,
    /// "×" and "÷" are its own signs, "sqrt(" is "√(", "pi" is "π", and a minus that starts a
    /// number is the negative sign. Spaces, currency signs and line breaks are dropped.
    static func fromClipboard(_ text: String) -> String {
        var work = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let line = work.split(whereSeparator: \.isNewline).first { work = String(line) }
        // A comma between a digit and exactly three digits is a thousands separator.
        work = work.replacingOccurrences(of: #"(?<=\d),(?=\d{3}(?!\d))"#, with: "", options: .regularExpression)
        for (from, to) in [("**", "^"), ("×", "*"), ("·", "*"), ("•", "*"), ("÷", "/"), ("–", "-"), ("—", "-"), ("−", "-"),
                           ("sqrt(", "√("), ("SQRT(", "√("), ("pi", "π"), ("PI", "π"), ("Pi", "π"), ("²", "²")] {
            work = work.replacingOccurrences(of: from, with: to)
        }
        // A number written with an exponent: 1.5e-3.
        work = work.replacingOccurrences(of: #"(?<=\d)[eE](?=[-+]?\d)"#, with: "ᴇ", options: .regularExpression)
        var out = ""
        for character in work where !character.isWhitespace && !"$€£¥=".contains(character) {
            if character == "-" {
                // After a number, a closing bracket or a letter it subtracts; anywhere else it negates.
                let subtracts = out.last.map { $0 != "ᴇ" && ($0.isNumber || $0.isLetter || ")π²³!.".contains($0)) } ?? false
                out.append(subtracts ? "−" : "-")
            } else {
                out.append(character)
            }
        }
        return String(out.prefix(80))
    }

    /// Copies an answer for use in another app.
    func copy(_ text: String) {
        guard !text.isEmpty, !text.hasSuffix("Error") else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.plain(text), forType: .string)
    }

    /// Command-V: whatever is on the clipboard goes into the line being typed.
    func pasteClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        let cleaned = Self.fromClipboard(text)
        guard !cleaned.isEmpty else { return }
        paste(cleaned)
    }

    /// Puts an earlier answer or entry into the line being typed, where the cursor is.
    func paste(_ text: String) {
        guard !text.hasSuffix("Error") else { return }
        message = nil
        for token in Self.split(text) { edit { $0.insert(token) } }
        recall = 0
    }

    private func arrow(_ id: String) {
        let step = id == "up" || id == "left" ? -1 : 1
        switch screen {
        case .home:
            if id == "left" || id == "right" { entry.move(step) } else { recallEntry(older: id == "up") }
        case .functions:
            if id == "left" || id == "right" { functions[row].move(step) } else { row = min(max(row + step, 0), functions.count - 1) }
        case .window:
            if id == "left" || id == "right" { window[row].move(step) } else { row = min(max(row + step, 0), window.count - 1) }
        case .table:
            if id == "up" || id == "down" { tableStart += Double(step) }
        case .graph:
            let size = bounds
            if tracing {
                if id == "left" || id == "right" {
                    traceLabel = ""
                    traceX = min(max(traceX + Double(step) * (size.xmax - size.xmin) / 132, size.xmin), size.xmax)
                } else if let at = usedRows.firstIndex(of: traceRow) {
                    traceRow = usedRows[(at + step + usedRows.count) % usedRows.count]
                }
            } else {
                var point = freeCursor ?? CGPoint(x: (size.xmin + size.xmax) / 2, y: (size.ymin + size.ymax) / 2)
                if id == "left" || id == "right" { point.x += Double(step) * (size.xmax - size.xmin) / 66 } else { point.y -= Double(step) * (size.ymax - size.ymin) / 42 }
                point.x = min(max(point.x, size.xmin), size.xmax)
                point.y = min(max(point.y, size.ymin), size.ymax)
                freeCursor = point
            }
        case .menu:
            break
        }
    }

    private func recallEntry(older: Bool) {
        guard typingScreen == .home, !history.isEmpty else { return }
        recall = min(max(recall + (older ? 1 : -1), 0), history.count)
        entry = recall == 0 ? CalcField() : CalcField(tokens: Self.split(history[history.count - recall].entry))
    }

    /// Text back into the pieces it was typed as.
    static func split(_ text: String) -> [String] {
        var pieces: [String] = []
        var rest = Substring(text)
        while !rest.isEmpty {
            if let token = GraphMath.tokens.first(where: { rest.hasPrefix($0) }) {
                pieces.append(token)
                rest = rest.dropFirst(token.count)
            } else {
                pieces.append(String(rest.removeFirst()))
            }
        }
        return pieces
    }

    private func startTrace() {
        screen = .graph
        menu = nil
        tracing = true
        traceLabel = ""
        freeCursor = nil
        if !usedRows.contains(traceRow) { traceRow = usedRows.first ?? 0 }
        let size = bounds
        if traceX < size.xmin || traceX > size.xmax || traceX == 0 { traceX = (size.xmin + size.xmax) / 2 }
    }

    // MARK: Enter

    private func enter() {
        switch screen {
        case .home, .graph, .table:
            screen = .home
            let line = entry.isEmpty ? (history.last?.entry ?? "") : entry.text
            guard !line.isEmpty else { return }
            let result = work(out: line)
            history.append(Line(entry: line, result: result))
            // The answer is ready to paste into whatever you were working on.
            copy(result)
            if history.count > 40 { history.removeFirst(history.count - 40) }
            entry.clear()
            recall = 0
        case .functions:
            if row < functions.count - 1 { row += 1 } else { show(.graph) }
        case .window:
            if row < window.count - 1 { row += 1 } else { show(.graph) }
        case .menu:
            break
        }
    }

    private func work(out line: String) -> String {
        var sum = line
        var store: String?
        if let arrow = sum.range(of: "→") {
            store = String(sum[arrow.upperBound...])
            sum = String(sum[..<arrow.lowerBound])
            guard let name = store, name.count == 1, name == "θ" || (name.first?.isLetter == true && name.first?.isUppercase == true) else { return "Syntax Error" }
        }
        let asFraction = sum.hasSuffix("►Frac")
        for ending in ["►Frac", "►Dec"] where sum.hasSuffix(ending) { sum = String(sum.dropLast(ending.count)) }
        let result = GraphMath.run(sum, ans: ans, degrees: degrees, vars: vars)
        guard let value = result.value else { return result.understood ? "Math Error" : "Syntax Error" }
        ans = value
        if let store { vars[store] = value }
        return asFraction ? GraphMath.fraction(value) : GraphMath.format(value)
    }

    // MARK: Menus

    private func handleMenu(_ id: String) -> Bool {
        guard var current = menu else { return false }
        switch id {
        case "up", "down":
            current.selected = (current.selected + (id == "up" ? -1 : 1) + current.items.count) % current.items.count
            menu = current
        case "enter":
            perform(current.items[current.selected].action)
        case "clear", "del":
            closeMenu()
        default:
            if id.count == 1, let item = current.items.first(where: { !$0.key.isEmpty && $0.key == id }) {
                perform(item.action)
            } else {
                closeMenu()
                return false
            }
        }
        return true
    }

    private func closeMenu() {
        menu = nil
        screen = returnTo
    }

    private func perform(_ action: String) {
        closeMenu()
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        switch parts[0] {
        case "insert": insert(parts[1])
        case "mode": degrees = parts[1] == "degree"
        case "zoom": zoom(parts[1])
        case "calc": calculate(parts[1])
        default: break
        }
    }

    // MARK: Zoom and calculate

    private func setWindow(_ xmin: Double, _ xmax: Double, _ ymin: Double, _ ymax: Double) {
        for (index, value) in [(0, xmin), (1, xmax), (3, ymin), (4, ymax)] { window[index] = CalcField(text: GraphMath.format(value)) }
    }

    private func zoom(_ kind: String) {
        let size = bounds
        let cx = tracing ? traceX : Double(freeCursor?.x ?? (size.xmin + size.xmax) / 2)
        let cy = tracing ? (value(of: traceRow, at: traceX) ?? (size.ymin + size.ymax) / 2) : Double(freeCursor?.y ?? (size.ymin + size.ymax) / 2)
        let halfX = (size.xmax - size.xmin) / 2
        let halfY = (size.ymax - size.ymin) / 2
        switch kind {
        case "in": if halfX > 1e-6 { setWindow(cx - halfX / 4, cx + halfX / 4, cy - halfY / 4, cy + halfY / 4) }
        case "out": if halfX < 1e9 { setWindow(cx - halfX * 4, cx + halfX * 4, cy - halfY * 4, cy + halfY * 4) }
        case "decimal": setWindow(-6.6, 6.6, -4.1, 4.1)
        case "square":
            let middle = (size.xmin + size.xmax) / 2
            let wanted = halfY * 264 / 164
            setWindow(middle - wanted, middle + wanted, size.ymin, size.ymax)
        case "trig":
            let quarter = degrees ? 352.5 : 2.0625 * Double.pi
            setWindow(-quarter, quarter, -4, 4)
            window[2] = CalcField(text: degrees ? "90" : "π/2")
        case "fit":
            var low = Double.infinity
            var high = -Double.infinity
            for index in usedRows {
                for step in 0...200 {
                    guard let y = value(of: index, at: size.xmin + (size.xmax - size.xmin) * Double(step) / 200) else { continue }
                    low = min(low, y)
                    high = max(high, y)
                }
            }
            if low < high { setWindow(size.xmin, size.xmax, low, high) }
        default:
            window = Self.standardWindow.map(CalcField.init(text:))
        }
        screen = .graph
        freeCursor = nil
    }

    /// Where `f` crosses zero in the window, found by looking for sign changes and closing in on each.
    static func zeros(of f: (Double) -> Double?, from xmin: Double, to xmax: Double) -> [Double] {
        var found: [Double] = []
        let steps = 400
        var lastX = xmin
        var lastY = f(xmin)
        for step in 1...steps {
            let x = xmin + (xmax - xmin) * Double(step) / Double(steps)
            let y = f(x)
            if let a = lastY, let b = y {
                if a == 0 { found.append(lastX) } else if a * b < 0, abs(a - b) < 1e6 {
                    var (low, high, lowY) = (lastX, x, a)
                    for _ in 0..<60 {
                        let middle = (low + high) / 2
                        guard let value = f(middle) else { break }
                        if lowY * value <= 0 { high = middle } else { (low, lowY) = (middle, value) }
                    }
                    found.append((low + high) / 2)
                }
            }
            (lastX, lastY) = (x, y)
        }
        if lastY == 0 { found.append(lastX) }
        return found
    }

    /// The lowest (or highest) point of `f` in the window.
    static func extreme(of f: (Double) -> Double?, from xmin: Double, to xmax: Double, highest: Bool) -> Double? {
        let steps = 400
        let width = (xmax - xmin) / Double(steps)
        var best: (x: Double, y: Double)?
        for step in 0...steps {
            let x = xmin + width * Double(step)
            guard let y = f(x) else { continue }
            if best == nil || (highest ? y > best!.y : y < best!.y) { best = (x, y) }
        }
        guard let start = best else { return nil }
        var (low, high) = (max(start.x - width, xmin), min(start.x + width, xmax))
        for _ in 0..<80 {
            let (a, b) = (low + (high - low) / 3, high - (high - low) / 3)
            guard let ya = f(a), let yb = f(b) else { break }
            if highest ? ya < yb : ya > yb { low = a } else { high = b }
        }
        return (low + high) / 2
    }

    private func calculate(_ kind: String) {
        guard let first = usedRows.contains(traceRow) ? traceRow : usedRows.first else {
            message = "Enter a function in Y= first"
            return
        }
        let size = bounds
        let near = tracing ? traceX : (size.xmin + size.xmax) / 2
        let tidy: (Double) -> Double = { ($0 * 1e9).rounded() / 1e9 }
        var target: Double?
        switch kind {
        case "zero":
            target = Self.zeros(of: { self.value(of: first, at: $0) }, from: size.xmin, to: size.xmax).min { abs($0 - near) < abs($1 - near) }
            traceLabel = "Zero"
        case "minimum", "maximum":
            target = Self.extreme(of: { self.value(of: first, at: $0) }, from: size.xmin, to: size.xmax, highest: kind == "maximum")
            traceLabel = kind == "maximum" ? "Maximum" : "Minimum"
        case "intersect":
            guard let other = usedRows.first(where: { $0 != first }) else {
                message = "Intersect needs two functions"
                return
            }
            target = Self.zeros(of: { x in
                guard let a = self.value(of: first, at: x), let b = self.value(of: other, at: x) else { return nil }
                return a - b
            }, from: size.xmin, to: size.xmax).min { abs($0 - near) < abs($1 - near) }
            traceLabel = "Intersection"
        default:
            if let high = value(of: first, at: near + 1e-4), let low = value(of: first, at: near - 1e-4) {
                traceLabel = "dy/dx=\(GraphMath.format(((high - low) / 2e-4 * 1e6).rounded() / 1e6))"
                target = near
            }
        }
        screen = .graph
        freeCursor = nil
        guard let target else {
            traceLabel = ""
            message = "None found in this window"
            return
        }
        tracing = true
        traceRow = first
        traceX = tidy(target)
    }

    // MARK: Keyboard

    func type(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), !event.modifierFlags.contains(.control) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "v":
                pasteClipboard()
                return true
            case "c":
                // The line being typed, or the last answer when it is empty.
                copy(entry.isEmpty ? (history.last?.result ?? "") : entry.text)
                return true
            default:
                return false
            }
        }
        if event.modifierFlags.contains(.control) { return false }
        switch event.keyCode {
        case 36, 76: press("enter")
        case 51: press("del")
        case 123: press("left")
        case 124: press("right")
        case 125: press("down")
        case 126: press("up")
        default:
            guard let character = event.characters?.first else { return false }
            let keys: [Character: String] = ["*": "mul", "/": "div", "-": "sub", "+": "add", "^": "pow", "(": "lparen", ")": "rparen", ".": "dot", ",": "comma", "x": "xtn"]
            let typed: [Character: String] = ["p": "π", "e": "e", "s": "sin(", "c": "cos(", "t": "tan(", "l": "ln(", "r": "√(", "a": "Ans", "!": "!"]
            if character.isASCII, character.isNumber {
                press(String(character))
            } else if let key = keys[character] {
                second = false
                alpha = alphaLock
                press(key)
            } else if let token = typed[character] {
                message = nil
                insert(token)
            } else if character.isASCII, character.isLetter, character.isUppercase {
                message = nil
                insert(String(character))
            } else {
                return false
            }
        }
        return true
    }
}

extension CalcField {
    init(tokens: [String]) {
        self.tokens = tokens
        cursor = tokens.count
    }
}

private struct GraphScreen: View {
    @ObservedObject var model: GraphCalcModel
    static let colors: [Color] = [.blue, .red, Color(red: 0, green: 0.55, blue: 0.2), .purple, .orange, .brown]
    private let ink = Color(white: 0.08)
    private let font = Font.system(size: 15, weight: .semibold, design: .serif)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            switch model.screen {
            case .home: home
            case .functions: editor(names: ["Y₁=", "Y₂=", "Y₃=", "Y₄=", "Y₅=", "Y₆="], fields: model.functions, colored: true)
            case .window: editor(names: GraphCalcModel.windowNames.map { $0 + "=" }, fields: model.window, colored: false)
            case .graph: graph
            case .table: table
            case .menu: menu
            }
            VStack {
                HStack(spacing: 5) {
                    Spacer()
                    if model.second { flag("2nd", Color(red: 0.3, green: 0.62, blue: 0.85)) }
                    if model.alpha { flag(model.alphaLock ? "A-LOCK" : "ALPHA", Color(red: 0.45, green: 0.68, blue: 0.2)) }
                    flag(model.degrees ? "DEG" : "RAD", Color(white: 0.6))
                }
                Spacer()
                if let message = model.message {
                    Text(message)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(white: 0.2)))
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(5)
        }
        .foregroundStyle(ink)
    }

    private func flag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 7.5, weight: .bold)).foregroundStyle(color)
    }

    static func shown(_ text: String) -> String { text.replacingOccurrences(of: "*", with: "•") }

    private func typed(_ field: CalcField, active: Bool) -> Text {
        let before = Self.shown(field.tokens.prefix(field.cursor).joined())
        let after = Self.shown(field.tokens.dropFirst(field.cursor).joined())
        return Text(before) + (active ? Text("|").foregroundColor(.pink).fontWeight(.regular) : Text("")) + Text(after)
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 2) {
            Spacer(minLength: 0)
            ForEach(model.history.suffix(3)) { line in
                Text(Self.shown(line.entry)).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1).minimumScaleFactor(0.6)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.paste(line.entry); model.copy(line.entry) }
                    .help("Double-click to copy this and put it into the current line")
                Text(line.result).frame(maxWidth: .infinity, alignment: .trailing).lineLimit(1)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.paste(line.result); model.copy(line.result) }
                    .help("Double-click to copy this and put it into the current line")
                Rectangle().fill(Color.black.opacity(0.07)).frame(height: 1)
            }
            typed(model.entry, active: true).italic(model.entry.isEmpty).frame(maxWidth: .infinity, alignment: .leading).lineLimit(2).minimumScaleFactor(0.6)
        }
        .font(font)
        .padding(.horizontal, 10)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private func editor(names: [String], fields: [CalcField], colored: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(names.indices, id: \.self) { index in
                HStack(spacing: 3) {
                    Text(names[index]).foregroundStyle(colored ? Self.colors[index] : ink)
                    typed(fields[index], active: index == model.row).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                }
            }
            Spacer(minLength: 0)
        }
        .font(font)
        .padding(.horizontal, 10)
        .padding(.top, 14)
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let menu = model.menu {
                Text(menu.title).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 1).background(ink)
                let first = min(max(menu.selected - 3, 0), max(menu.items.count - 7, 0))
                ForEach(Array(menu.items.enumerated()).filter { $0.offset >= first && $0.offset < first + 7 }, id: \.offset) { index, item in
                    HStack(spacing: 0) {
                        Text(item.key.isEmpty ? "  " : "\(item.key):")
                            .padding(.horizontal, 3)
                            .background(index == menu.selected ? ink : .clear)
                            .foregroundStyle(index == menu.selected ? .white : ink)
                        Text(" " + item.label)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.menu?.selected = index
                        model.press("enter")
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 14, weight: .semibold, design: .serif))
        .padding(.horizontal, 10)
        .padding(.top, 12)
    }

    private var table: some View {
        let rows = Array(model.usedRows.prefix(2))
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("X").frame(width: 60, alignment: .leading)
                ForEach(rows, id: \.self) { Text("Y\($0 + 1)").foregroundStyle(Self.colors[$0]).frame(maxWidth: .infinity, alignment: .leading) }
            }
            Rectangle().fill(Color.black.opacity(0.2)).frame(height: 1)
            ForEach(0..<7, id: \.self) { offset in
                let x = model.tableStart + Double(offset)
                HStack {
                    Text(GraphMath.format(x)).frame(width: 60, alignment: .leading)
                    ForEach(rows, id: \.self) { row in
                        Text(model.value(of: row, at: x).map { GraphMath.format(($0 * 1e6).rounded() / 1e6) } ?? "ERROR")
                            .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 13, weight: .semibold, design: .serif))
        .padding(.horizontal, 10)
        .padding(.top, 13)
    }

    private var graph: some View {
        Canvas { context, size in
            let bounds = model.bounds
            let scales = model.scales
            func px(_ x: Double) -> CGFloat { CGFloat((x - bounds.xmin) / (bounds.xmax - bounds.xmin)) * size.width }
            func py(_ y: Double) -> CGFloat { size.height - CGFloat((y - bounds.ymin) / (bounds.ymax - bounds.ymin)) * size.height }
            var axes = Path()
            if bounds.ymin <= 0, bounds.ymax >= 0 {
                axes.move(to: CGPoint(x: 0, y: py(0)))
                axes.addLine(to: CGPoint(x: size.width, y: py(0)))
                if (bounds.xmax - bounds.xmin) / scales.x <= 80 {
                    var tick = (bounds.xmin / scales.x).rounded(.up) * scales.x
                    while tick <= bounds.xmax {
                        axes.move(to: CGPoint(x: px(tick), y: py(0) - 2))
                        axes.addLine(to: CGPoint(x: px(tick), y: py(0) + 2))
                        tick += scales.x
                    }
                }
            }
            if bounds.xmin <= 0, bounds.xmax >= 0 {
                axes.move(to: CGPoint(x: px(0), y: 0))
                axes.addLine(to: CGPoint(x: px(0), y: size.height))
                if (bounds.ymax - bounds.ymin) / scales.y <= 80 {
                    var tick = (bounds.ymin / scales.y).rounded(.up) * scales.y
                    while tick <= bounds.ymax {
                        axes.move(to: CGPoint(x: px(0) - 2, y: py(tick)))
                        axes.addLine(to: CGPoint(x: px(0) + 2, y: py(tick)))
                        tick += scales.y
                    }
                }
            }
            context.stroke(axes, with: .color(ink.opacity(0.7)), lineWidth: 0.8)

            for row in model.usedRows {
                var path = Path()
                var drawing = false
                var lastY: CGFloat = 0
                let steps = Int(size.width * 2)
                for step in 0...steps {
                    let x = bounds.xmin + (bounds.xmax - bounds.xmin) * Double(step) / Double(steps)
                    guard let y = model.value(of: row, at: x) else {
                        drawing = false
                        continue
                    }
                    let point = CGPoint(x: px(x), y: min(max(py(y), -2000), 2000))
                    // A jump taller than the screen is a break (like tan), not a line to draw.
                    if drawing, abs(point.y - lastY) < size.height { path.addLine(to: point) } else { path.move(to: point) }
                    drawing = true
                    lastY = point.y
                }
                context.stroke(path, with: .color(Self.colors[row]), lineWidth: 1.5)
            }

            func cross(at point: CGPoint) {
                var mark = Path()
                mark.move(to: CGPoint(x: point.x - 5, y: point.y))
                mark.addLine(to: CGPoint(x: point.x + 5, y: point.y))
                mark.move(to: CGPoint(x: point.x, y: point.y - 5))
                mark.addLine(to: CGPoint(x: point.x, y: point.y + 5))
                context.stroke(mark, with: .color(ink), lineWidth: 1.2)
            }
            func tidy(_ value: Double) -> String { GraphMath.format((value * 1e6).rounded() / 1e6) }
            var label: String?
            var title: String?
            if model.tracing {
                let y = model.value(of: model.traceRow, at: model.traceX)
                if let y { cross(at: CGPoint(x: px(model.traceX), y: py(y))) }
                title = model.traceLabel.isEmpty ? "Y\(model.traceRow + 1)=\(Self.shown(model.functions[model.traceRow].text))" : model.traceLabel
                label = "X=\(tidy(model.traceX))    Y=\(y.map(tidy) ?? "")"
            } else if let point = model.freeCursor {
                cross(at: CGPoint(x: px(Double(point.x)), y: py(Double(point.y))))
                label = "X=\(tidy(Double(point.x)))    Y=\(tidy(Double(point.y)))"
            }
            let small = Font.system(size: 10, weight: .semibold, design: .serif)
            if let title { context.draw(Text(title).font(small).foregroundColor(ink), at: CGPoint(x: 5, y: 4), anchor: .topLeading) }
            if let label { context.draw(Text(label).font(small).foregroundColor(ink), at: CGPoint(x: 5, y: size.height - 4), anchor: .bottomLeading) }
        }
    }
}

struct GraphCalcView: View {
    @ObservedObject var model: GraphCalcModel
    var close: () -> Void

    private let keyWidth: CGFloat = 56
    private let gap: CGFloat = 8
    private let blue = Color(red: 0.42, green: 0.74, blue: 0.93)
    private let green = Color(red: 0.62, green: 0.84, blue: 0.3)

    var body: some View {
        VStack(spacing: 7) {
            GraphScreen(model: model)
                .frame(height: 176)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Capsule().fill(Color(white: 0.45)).frame(width: 44, height: 4)
            VStack(spacing: 3) {
                row(CalcKey.top)
                HStack(alignment: .center, spacing: gap) {
                    VStack(spacing: 3) {
                        row(CalcKey.edit[0])
                        row(CalcKey.edit[1])
                    }
                    arrows.frame(width: keyWidth * 2 + gap)
                }
                ForEach(CalcKey.rows.indices, id: \.self) { row(CalcKey.rows[$0]) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color.black)
                .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
        )
    }

    private func row(_ keys: [CalcKey]) -> some View {
        HStack(spacing: gap) {
            ForEach(keys) { button($0) }
        }
    }

    private var arrows: some View {
        ZStack {
            arrow("left", "chevron.left").offset(x: -30)
            arrow("right", "chevron.right").offset(x: 30)
            arrow("up", "chevron.up").offset(y: -21)
            arrow("down", "chevron.down").offset(y: 21)
        }
        .frame(height: 74)
    }

    private func arrow(_ id: String, _ symbol: String) -> some View {
        Button { model.press(id) } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(.black)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.white))
                .contentShape(Circle())
        }
        .buttonStyle(CalcPress())
        .accessibilityLabel(id)
    }

    private func button(_ key: CalcKey) -> some View {
        let fill: Color
        let text: Color
        var outline = Color.clear
        switch key.style {
        case .top, .op: (fill, text) = (Color(white: 0.8), .black)
        case .dark: (fill, text, outline) = (.black, .white, Color.white.opacity(0.85))
        case .number: (fill, text) = (.white, .black)
        case .second: (fill, text) = (blue, .white)
        case .alpha: (fill, text) = (green, .white)
        }
        let lit = (key.id == "2nd" && model.second) || (key.id == "alpha" && model.alpha)
        let big = key.style == .number || key.style == .op && key.label.count == 1
        return Button { model.press(key.id) } label: {
            VStack(spacing: 1) {
                HStack(spacing: 4) {
                    if !key.second.isEmpty { Text(key.second).foregroundStyle(blue) }
                    if !key.alpha.isEmpty { Text(key.alpha).foregroundStyle(green) }
                }
                .font(.system(size: 8, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(height: 10)
                Text(key.label)
                    .font(.system(size: big ? 16 : 9.5, weight: .semibold))
                    .foregroundStyle(text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: keyWidth, height: key.style == .number ? 30 : 26)
                    .background(Capsule().fill(fill).overlay(Capsule().stroke(lit ? Color.orange : outline, lineWidth: lit ? 2 : 1)))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CalcPress())
        .accessibilityLabel(key.label)
    }
}

private struct CalcPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}

/// The floating calculator window: Command-Shift-J (or your own shortcut) shows and hides it.
@MainActor
final class GraphCalcController {
    static let shared = GraphCalcController()
    private var panel: ClipboardFloatingPanel?
    private var monitor: Any?
    private let model = GraphCalcModel()

    var isShown: Bool { panel?.isVisible == true }

    func toggle() {
        if isShown { hide() } else { show() }
    }

    func show() {
        if panel == nil {
            model.onClose = { [weak self] in self?.hide() }
            let host = NSHostingView(rootView: GraphCalcView(model: model, close: { [weak self] in self?.hide() }))
            let size = host.fittingSize
            let created = ClipboardFloatingPanel(contentRect: NSRect(origin: .zero, size: size))
            created.contentView = host
            created.hasShadow = true
            if let screen = NSScreen.main?.visibleFrame {
                created.setFrameOrigin(NSPoint(x: screen.maxX - size.width - 40, y: screen.midY - size.height / 2))
            }
            panel = created
        }
        panel?.makeKeyAndOrderFront(nil)
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.panel?.isKeyWindow == true else { return event }
                if event.keyCode == 53 {
                    self.hide()
                    return nil
                }
                return self.model.type(event) ? nil : event
            }
        }
    }

    func hide() {
        panel?.orderOut(nil)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
