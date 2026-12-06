import AppKit
import SwiftUI

/// A graphing calculator that floats over your screen (Command-Shift-J): a home screen for sums,
/// a Y= editor, graphs with trace and zoom, and a window editor, laid out like a school graphing
/// calculator. GoldenNotch's own design and its own maths; no calculator's software is inside.
enum GraphMath {
    /// Works out an expression as it is shown on the calculator's screen.
    /// A missing closing bracket at the end is allowed, like on a handheld.
    static func evaluate(_ text: String, x: Double = 0, ans: Double = 0, degrees: Bool = false) -> Double? {
        var parser = Parser(chars: Array(text.replacingOccurrences(of: " ", with: "")), x: x, ans: ans, degrees: degrees)
        guard !parser.chars.isEmpty, let value = parser.expression(), parser.index == parser.chars.count, value.isFinite else { return nil }
        return value
    }

    /// Up to 10 significant digits, the way a calculator shows a result.
    static func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        let size = abs(value)
        if size >= 1e10 || size < 1e-4 {
            var text = String(format: "%.9e", value)
            // 1.200000000e+05 becomes 1.2E5
            let parts = text.split(separator: "e")
            if parts.count == 2, let power = Int(parts[1]) {
                var mantissa = String(parts[0])
                while mantissa.contains("."), mantissa.hasSuffix("0") { mantissa.removeLast() }
                if mantissa.hasSuffix(".") { mantissa.removeLast() }
                text = "\(mantissa)E\(power)"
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

    static let functions = ["sin⁻¹(", "cos⁻¹(", "tan⁻¹(", "sin(", "cos(", "tan(", "ln(", "log(", "√(", "abs("]

    private struct Parser {
        let chars: [Character]
        let x: Double
        let ans: Double
        let degrees: Bool
        var index = 0
        var depth = 0

        var peek: Character? { index < chars.count ? chars[index] : nil }

        func starts(_ word: String) -> Bool {
            let letters = Array(word)
            guard index + letters.count <= chars.count else { return false }
            return Array(chars[index..<index + letters.count]) == letters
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
                } else if op.isWholeNumber && op.isASCII || op == "." || op == "(" || op == "X" || op == "π" || op == "e" || op == "A" || startsFunction() {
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
            while peek == "²" {
                index += 1
                base *= base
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
            if next == "X" {
                index += 1
                return x
            }
            if next == "π" {
                index += 1
                return .pi
            }
            if starts("Ans") {
                index += 3
                return ans
            }
            for name in GraphMath.functions where starts(name) {
                index += name.count
                guard let inner = expression() else { return nil }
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
                default: return abs(inner)
                }
            }
            if next == "e" {
                index += 1
                return M_E
            }
            var digits = ""
            while let digit = peek, digit.isWholeNumber && digit.isASCII || digit == "." {
                digits.append(digit)
                index += 1
            }
            // "E" between digits is "times ten to the".
            if !digits.isEmpty, peek == "E" {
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

@MainActor
final class GraphCalcModel: ObservableObject {
    enum Screen { case home, functions, graph, window }

    struct Line: Identifiable {
        let id = UUID()
        let entry: String
        let result: String
    }

    static let windowNames = ["Xmin", "Xmax", "Ymin", "Ymax"]
    static let standardWindow = ["-10", "10", "-10", "10"]

    @Published var screen: Screen = .home
    @Published var entry = ""
    @Published var history: [Line] = []
    @Published var functions = ["", "", "", ""]
    @Published var window = GraphCalcModel.standardWindow
    @Published var row = 0
    @Published var second = false
    @Published var degrees = false
    @Published var tracing = false
    @Published var traceX = 0.0
    @Published var traceRow = 0
    private(set) var ans = 0.0

    /// The window as numbers; the standard one if what's typed doesn't make sense.
    var bounds: (xmin: Double, xmax: Double, ymin: Double, ymax: Double) {
        let values = window.map { GraphMath.evaluate($0, ans: ans, degrees: degrees) }
        if let xmin = values[0], let xmax = values[1], let ymin = values[2], let ymax = values[3], xmax > xmin, ymax > ymin {
            return (xmin, xmax, ymin, ymax)
        }
        return (-10, 10, -10, 10)
    }

    func value(of row: Int, at x: Double) -> Double? {
        guard functions.indices.contains(row), !functions[row].isEmpty else { return nil }
        return GraphMath.evaluate(functions[row], x: x, ans: ans, degrees: degrees)
    }

    private var editing: String {
        get {
            switch screen {
            case .home, .graph: return entry
            case .functions: return functions[row]
            case .window: return window[row]
            }
        }
        set {
            switch screen {
            case .home, .graph: entry = newValue
            case .functions: functions[row] = newValue
            case .window: window[row] = newValue
            }
        }
    }

    /// Removes the last thing typed: a whole "sin(" or "Ans" at once.
    static func deleteLast(_ text: String) -> String {
        for token in GraphMath.functions + ["Ans"] where text.hasSuffix(token) { return String(text.dropLast(token.count)) }
        return String(text.dropLast())
    }

    func press(_ key: String) {
        let shifted = second
        if key != "2nd" { second = false }
        switch key {
        case "2nd":
            second.toggle()
        case "mode":
            degrees.toggle()
        case "y=":
            screen = .functions
            row = 0
            tracing = false
        case "window":
            screen = .window
            row = 0
            tracing = false
        case "zoom":
            // Zoom: back to the standard window. With 2nd: a square window, so circles look round.
            window = shifted ? ["-15", "15", "-10", "10"] : Self.standardWindow
            screen = .graph
        case "trace":
            screen = .graph
            tracing = true
            traceRow = functions.firstIndex { !$0.isEmpty } ?? 0
            traceX = (bounds.xmin + bounds.xmax) / 2
        case "graph":
            screen = .graph
            tracing = false
        case "clear":
            if screen == .graph { screen = .home } else if editing.isEmpty, screen == .home { history.removeAll() } else { editing = "" }
        case "del":
            if screen == .graph { screen = .home } else { editing = Self.deleteLast(editing) }
        case "enter":
            enter()
        case "up", "down":
            let step = key == "up" ? -1 : 1
            switch screen {
            case .functions: row = min(max(row + step, 0), functions.count - 1)
            case .window: row = min(max(row + step, 0), window.count - 1)
            case .home: if key == "up", entry.isEmpty, let last = history.last { entry = last.entry }
            case .graph:
                if tracing {
                    let used = functions.indices.filter { !functions[$0].isEmpty }
                    if let at = used.firstIndex(of: traceRow), !used.isEmpty { traceRow = used[(at + step + used.count) % used.count] }
                } else { pan(dx: 0, dy: -Double(step)) }
            }
        case "left", "right":
            let step = key == "left" ? -1.0 : 1.0
            if screen == .graph {
                if tracing {
                    let size = bounds
                    traceX = min(max(traceX + step * (size.xmax - size.xmin) / 94, size.xmin), size.xmax)
                } else { pan(dx: step, dy: 0) }
            }
        case "+", "−":
            if screen == .graph { zoom(by: key == "+" ? 0.5 : 2) } else { insert(key) }
        default:
            insert(shifted ? Self.shifted[key] ?? key : key)
        }
    }

    /// What a key types after 2nd.
    static let shifted = ["sin(": "sin⁻¹(", "cos(": "cos⁻¹(", "tan(": "tan⁻¹(", "ln(": "e^(", "log(": "10^(", "²": "abs(", "√(": "²", "π": "E", ".": "E"]

    private func insert(_ text: String) {
        if screen == .graph { screen = .home }
        // Starting a line with an operator carries on from the last answer.
        if screen == .home, editing.isEmpty, ["+", "×", "÷", "^", "²"].contains(text), !history.isEmpty { editing = "Ans" }
        guard editing.count < 60 else { return }
        editing += text
    }

    private func enter() {
        switch screen {
        case .home, .graph:
            screen = .home
            let line = entry.isEmpty ? (history.last?.entry ?? "") : entry
            guard !line.isEmpty else { return }
            if let value = GraphMath.evaluate(line, ans: ans, degrees: degrees) {
                ans = value
                history.append(Line(entry: line, result: GraphMath.format(value)))
            } else {
                history.append(Line(entry: line, result: "ERROR"))
            }
            if history.count > 40 { history.removeFirst(history.count - 40) }
            entry = ""
        case .functions:
            if row < functions.count - 1 { row += 1 } else { screen = .graph }
        case .window:
            if row < window.count - 1 { row += 1 } else { screen = .graph }
        }
    }

    private func setWindow(_ xmin: Double, _ xmax: Double, _ ymin: Double, _ ymax: Double) {
        window = [xmin, xmax, ymin, ymax].map(GraphMath.format)
    }

    private func zoom(by factor: Double) {
        let size = bounds
        let cx = tracing ? traceX : (size.xmin + size.xmax) / 2
        let cy = (size.ymin + size.ymax) / 2
        let halfX = (size.xmax - size.xmin) / 2 * factor
        let halfY = (size.ymax - size.ymin) / 2 * factor
        guard halfX > 1e-6, halfX < 1e9 else { return }
        setWindow(cx - halfX, cx + halfX, cy - halfY, cy + halfY)
    }

    private func pan(dx: Double, dy: Double) {
        let size = bounds
        let stepX = (size.xmax - size.xmin) / 10 * dx
        let stepY = (size.ymax - size.ymin) / 10 * dy
        setWindow(size.xmin + stepX, size.xmax + stepX, size.ymin + stepY, size.ymax + stepY)
    }

    /// Keys from the real keyboard.
    func type(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) { return false }
        switch event.keyCode {
        case 36, 76: press("enter")
        case 51: press("del")
        case 123: press("left")
        case 124: press("right")
        case 125: press("down")
        case 126: press("up")
        default:
            guard let character = event.characters?.first else { return false }
            let map: [Character: String] = ["*": "×", "/": "÷", "-": "−", "+": "+", "^": "^", "(": "(", ")": ")", ".": ".", "x": "X", "X": "X",
                                            "p": "π", "e": "e", "s": "sin(", "c": "cos(", "t": "tan(", "l": "ln(", "r": "√(", "a": "Ans",
                                            "y": "y=", "g": "graph", "w": "window", "z": "zoom"]
            if character.isASCII, character.isNumber { press(String(character)) } else if let key = map[character] { press(key) } else { return false }
        }
        return true
    }
}

private struct GraphScreen: View {
    @ObservedObject var model: GraphCalcModel
    static let colors: [Color] = [.blue, .red, Color(red: 0, green: 0.55, blue: 0.2), .purple]
    private let ink = Color(white: 0.08)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(red: 0.93, green: 0.95, blue: 0.93)
            switch model.screen {
            case .home: home
            case .functions: editor(names: (1...4).map { "Y\($0)=" }, values: model.functions, colored: true)
            case .window: editor(names: GraphCalcModel.windowNames.map { $0 + "=" }, values: model.window, colored: false)
            case .graph: graph
            }
            VStack {
                Spacer()
                HStack {
                    Text(model.degrees ? "DEG" : "RAD")
                    if model.second { Text("2nd").foregroundStyle(.blue) }
                    Spacer()
                }
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(ink.opacity(0.55))
                .padding(.horizontal, 5)
                .padding(.bottom, 2)
            }
        }
        .foregroundStyle(ink)
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 1) {
            Spacer(minLength: 0)
            ForEach(model.history.suffix(4)) { line in
                Text(line.entry).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
                Text(line.result).frame(maxWidth: .infinity, alignment: .trailing).lineLimit(1)
            }
            Text(model.entry + "▮").frame(maxWidth: .infinity, alignment: .leading).lineLimit(2)
        }
        .font(.system(size: 13, weight: .medium, design: .monospaced))
        .padding(.horizontal, 7)
        .padding(.bottom, 13)
    }

    private func editor(names: [String], values: [String], colored: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(names.indices, id: \.self) { index in
                HStack(spacing: 2) {
                    Text(names[index])
                        .foregroundStyle(colored ? Self.colors[index] : ink)
                    Text(values[index] + (index == model.row ? "▮" : ""))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 13, weight: .medium, design: .monospaced))
        .padding(7)
    }

    private var graph: some View {
        Canvas { context, size in
            let bounds = model.bounds
            func px(_ x: Double) -> CGFloat { CGFloat((x - bounds.xmin) / (bounds.xmax - bounds.xmin)) * size.width }
            func py(_ y: Double) -> CGFloat { size.height - CGFloat((y - bounds.ymin) / (bounds.ymax - bounds.ymin)) * size.height }
            // Axes, with a tick at each whole step when they aren't too crowded.
            var axes = Path()
            if bounds.ymin <= 0, bounds.ymax >= 0 {
                axes.move(to: CGPoint(x: 0, y: py(0)))
                axes.addLine(to: CGPoint(x: size.width, y: py(0)))
                if bounds.xmax - bounds.xmin <= 60 {
                    for tick in Int(bounds.xmin.rounded(.up))...Int(bounds.xmax.rounded(.down)) {
                        axes.move(to: CGPoint(x: px(Double(tick)), y: py(0) - 2))
                        axes.addLine(to: CGPoint(x: px(Double(tick)), y: py(0) + 2))
                    }
                }
            }
            if bounds.xmin <= 0, bounds.xmax >= 0 {
                axes.move(to: CGPoint(x: px(0), y: 0))
                axes.addLine(to: CGPoint(x: px(0), y: size.height))
                if bounds.ymax - bounds.ymin <= 60 {
                    for tick in Int(bounds.ymin.rounded(.up))...Int(bounds.ymax.rounded(.down)) {
                        axes.move(to: CGPoint(x: px(0) - 2, y: py(Double(tick))))
                        axes.addLine(to: CGPoint(x: px(0) + 2, y: py(Double(tick))))
                    }
                }
            }
            context.stroke(axes, with: .color(ink.opacity(0.7)), lineWidth: 0.8)

            for row in model.functions.indices where !model.functions[row].isEmpty {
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
                context.stroke(path, with: .color(Self.colors[row]), lineWidth: 1.4)
            }

            if model.tracing {
                let y = model.value(of: model.traceRow, at: model.traceX)
                if let y {
                    let point = CGPoint(x: px(model.traceX), y: py(y))
                    var cross = Path()
                    cross.move(to: CGPoint(x: point.x - 5, y: point.y))
                    cross.addLine(to: CGPoint(x: point.x + 5, y: point.y))
                    cross.move(to: CGPoint(x: point.x, y: point.y - 5))
                    cross.addLine(to: CGPoint(x: point.x, y: point.y + 5))
                    context.stroke(cross, with: .color(ink), lineWidth: 1.2)
                }
                let label = "Y\(model.traceRow + 1)  X=\(GraphMath.format((model.traceX * 1e6).rounded() / 1e6))  Y=\(y.map { GraphMath.format(($0 * 1e6).rounded() / 1e6) } ?? "")"
                context.draw(Text(label).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundColor(ink),
                             at: CGPoint(x: 4, y: 3), anchor: .topLeading)
            }
        }
    }
}

struct GraphCalcView: View {
    @ObservedObject var model: GraphCalcModel
    var close: () -> Void

    private struct Key {
        let id: String
        let label: String
        var above: String = ""
        var style: Style = .dark
        var wide = false
    }

    private enum Style { case dark, light, number, accent, top }

    private let rows: [[Key]] = [
        [Key(id: "y=", label: "y=", style: .top), Key(id: "window", label: "window", style: .top), Key(id: "zoom", label: "zoom", above: "square", style: .top),
         Key(id: "trace", label: "trace", style: .top), Key(id: "graph", label: "graph", style: .top)],
        [Key(id: "2nd", label: "2nd", style: .accent), Key(id: "mode", label: "mode", above: "rad/deg"), Key(id: "del", label: "del"),
         Key(id: "left", label: "◀", style: .light), Key(id: "right", label: "▶", style: .light)],
        [Key(id: "X", label: "X"), Key(id: "²", label: "x²", above: "abs"), Key(id: "√(", label: "√", above: "x²"),
         Key(id: "up", label: "▲", style: .light), Key(id: "down", label: "▼", style: .light)],
        [Key(id: "sin(", label: "sin", above: "sin⁻¹"), Key(id: "cos(", label: "cos", above: "cos⁻¹"), Key(id: "tan(", label: "tan", above: "tan⁻¹"),
         Key(id: "^", label: "^"), Key(id: "clear", label: "clear")],
        [Key(id: "ln(", label: "ln", above: "eˣ"), Key(id: "log(", label: "log", above: "10ˣ"), Key(id: "(", label: "("),
         Key(id: ")", label: ")"), Key(id: "÷", label: "÷", style: .light)],
        [Key(id: "7", label: "7", style: .number), Key(id: "8", label: "8", style: .number), Key(id: "9", label: "9", style: .number),
         Key(id: "π", label: "π", above: "EE"), Key(id: "×", label: "×", style: .light)],
        [Key(id: "4", label: "4", style: .number), Key(id: "5", label: "5", style: .number), Key(id: "6", label: "6", style: .number),
         Key(id: "e", label: "e"), Key(id: "−", label: "−", style: .light)],
        [Key(id: "1", label: "1", style: .number), Key(id: "2", label: "2", style: .number), Key(id: "3", label: "3", style: .number),
         Key(id: "Ans", label: "ans"), Key(id: "+", label: "+", style: .light)],
        [Key(id: "0", label: "0", style: .number), Key(id: ".", label: ".", style: .number), Key(id: "−neg", label: "(–)", style: .number),
         Key(id: "enter", label: "enter", style: .accent, wide: true)],
    ]

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("GoldenNotch Graph")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(white: 0.45))
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color(white: 0.45))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close (Escape)")
            }
            GraphScreen(model: model)
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.1)))
            VStack(spacing: 6) {
                ForEach(rows.indices, id: \.self) { index in
                    HStack(spacing: 6) {
                        ForEach(rows[index], id: \.id) { key in button(key) }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 286)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(white: 0.96))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color.black.opacity(0.12), lineWidth: 1))
        )
    }

    private func button(_ key: Key) -> some View {
        let fill: Color
        let text: Color
        switch key.style {
        case .dark: (fill, text) = (Color(white: 0.2), .white)
        case .light: (fill, text) = (Color(white: 0.84), Color(white: 0.1))
        case .number: (fill, text) = (Color.white, Color(white: 0.1))
        case .accent: (fill, text) = (Color(red: 0.2, green: 0.5, blue: 0.9), .white)
        case .top: (fill, text) = (Color(white: 0.84), Color(white: 0.1))
        }
        let lit = key.id == "2nd" && model.second
        return Button {
            model.press(key.id == "−neg" ? "−" : key.id)
        } label: {
            VStack(spacing: 0) {
                Text(key.above.isEmpty ? " " : key.above)
                    .font(.system(size: 7, weight: .semibold))
                    .foregroundStyle(Color(red: 0.2, green: 0.5, blue: 0.9))
                Text(key.label)
                    .font(.system(size: key.style == .number ? 15 : 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(text)
                    .frame(maxWidth: .infinity)
                    .frame(height: key.style == .top ? 20 : 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(fill)
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(lit ? Color.orange : Color.black.opacity(0.1), lineWidth: lit ? 2 : 0.5)))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: key.wide ? .infinity : nil)
        .frame(width: key.wide ? nil : 46.8)
        .accessibilityLabel(key.label)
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
