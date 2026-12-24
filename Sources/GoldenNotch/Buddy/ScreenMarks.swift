import AppKit
import SwiftUI

/// Something Buddy draws on your screen: a ring or box around a thing, an arrow, or words.
struct ScreenMark: Equatable {
    enum Kind: String, CaseIterable { case circle, box, arrow, text }
    enum Tint: String, CaseIterable {
        case yellow, blue, green, red, white

        var color: Color {
            switch self {
            case .yellow: return Color(red: 1, green: 0.78, blue: 0.22)
            case .blue: return Color(red: 0.28, green: 0.58, blue: 1)
            case .green: return Color(red: 0.25, green: 0.83, blue: 0.42)
            case .red: return Color(red: 1, green: 0.34, blue: 0.32)
            case .white: return .white
            }
        }
        var ink: Color { self == .blue || self == .red ? .white : .black }
    }

    var kind: Kind
    /// AppKit screen coordinates. A ring or box fills the rectangle between them, an arrow runs from the first
    /// to the second, and words stand at the first.
    var from: CGPoint
    var to: CGPoint
    var label = ""
    var tint = Tint.yellow

    var rect: CGRect {
        CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(from.x - to.x), height: abs(from.y - to.y))
    }

    static let most = 16

    /// From the draw tool: `{"kind": "circle", "points": [x0, y0, x1, y1], "label": "Export", "color": "blue"}`.
    /// `place` turns screenshot pixels into a spot on screen.
    static func parse(_ input: [String: Any], place: (CGPoint) -> CGPoint) -> ScreenMark? {
        guard let kind = (input["kind"] as? String).flatMap({ Kind(rawValue: $0.lowercased()) }) else { return nil }
        let numbers = ((input["points"] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
        return make(kind, numbers: numbers, label: (input["label"] as? String) ?? "", tint: input["color"] as? String, place: place)
    }

    private static func make(_ kind: Kind, numbers: [Double], label: String, tint: String?, place: (CGPoint) -> CGPoint) -> ScreenMark? {
        let label = String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard numbers.count >= (kind == .text ? 2 : 4), numbers.allSatisfy(\.isFinite), kind != .text || !label.isEmpty else { return nil }
        let from = place(CGPoint(x: numbers[0], y: numbers[1]))
        let to = kind == .text ? from : place(CGPoint(x: numbers[2], y: numbers[3]))
        return ScreenMark(kind: kind, from: from, to: to, label: label, tint: tint.flatMap { Tint(rawValue: $0.lowercased()) } ?? .yellow)
    }

    // MARK: In an answer

    /// Takes the DRAW tags out of an answer: `[DRAW:circle:120,80,260,140:Export:blue]`, or a control from the
    /// window's list, `[DRAW:box:el:12:Export]`.
    static func extract(from text: String, element: (Int) -> CGRect?, place: (CGPoint) -> CGPoint) -> (text: String, marks: [ScreenMark]) {
        let pattern = #"\[DRAW:\s*(circle|box|arrow|text)\s*:\s*(?:el\s*:\s*(\d+)|([\d.,\s]+))\s*(?::\s*([^\]:]*))?(?::\s*([A-Za-z]+)\s*)?\]"#
        guard text.contains("[DRAW"), let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return (text, []) }
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var marks: [ScreenMark] = []
        for match in regex.matches(in: text, range: all) where marks.count < most {
            func group(_ index: Int) -> String? {
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : ns.substring(with: range)
            }
            guard let kind = group(1).flatMap({ Kind(rawValue: $0.lowercased()) }) else { continue }
            if let id = group(2).flatMap(Int.init) {
                guard let frame = element(id) else { continue }
                let mark = make(kind, numbers: [frame.minX, frame.minY, frame.maxX, frame.maxY], label: group(4) ?? "", tint: group(5), place: { $0 })
                if let mark { marks.append(mark) }
            } else {
                let numbers = (group(3) ?? "").split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                if let mark = make(kind, numbers: numbers, label: group(4) ?? "", tint: group(5), place: place) { marks.append(mark) }
            }
        }
        let clean = regex.stringByReplacingMatches(in: text, range: all, withTemplate: "")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (clean, marks)
    }

    // MARK: Where the words go

    static func labelSize(_ text: String) -> CGSize {
        let width = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]).width
        return CGSize(width: ceil(width) + 20, height: 26)
    }

    /// A place for each label, near its mark, on the screen and clear of the other labels and marks where possible.
    /// `shapes` and the result are measured from the screen's top left.
    static func placeLabels(_ shapes: [(rect: CGRect, size: CGSize)], in bounds: CGRect) -> [CGRect] {
        var placed: [CGRect] = []
        for (index, shape) in shapes.enumerated() {
            guard shape.size.width > 0 else {
                placed.append(.zero)
                continue
            }
            let rect = shape.rect, size = shape.size, gap: CGFloat = 12
            let inside = bounds.insetBy(dx: 6, dy: 6)
            let spots = [
                CGPoint(x: rect.midX - size.width / 2, y: rect.maxY + gap), CGPoint(x: rect.midX - size.width / 2, y: rect.minY - gap - size.height),
                CGPoint(x: rect.maxX + gap, y: rect.midY - size.height / 2), CGPoint(x: rect.minX - gap - size.width, y: rect.midY - size.height / 2),
                CGPoint(x: rect.midX - size.width / 2, y: rect.maxY + gap + size.height + 6),
                CGPoint(x: rect.midX - size.width / 2, y: rect.minY - gap - size.height * 2 - 6),
            ].enumerated().map { place, origin -> CGRect in
                // Above and below, a label may slide sideways to stay on the screen.
                let slides = place != 2 && place != 3
                let x = slides ? min(max(origin.x, inside.minX), max(inside.maxX - size.width, inside.minX)) : origin.x
                return CGRect(x: x, y: origin.y, width: size.width, height: size.height)
            }
            let others = placed.filter { $0 != .zero } + shapes.enumerated().filter { $0.offset != index }.map { $0.element.rect }
            let free = spots.first { spot in inside.contains(spot) && !others.contains { $0.intersects(spot) } }
            var spot = free ?? spots.first { inside.contains($0) } ?? spots[0]
            spot.origin.x = min(max(spot.minX, inside.minX), max(inside.maxX - size.width, inside.minX))
            spot.origin.y = min(max(spot.minY, inside.minY), max(inside.maxY - size.height, inside.minY))
            placed.append(spot)
        }
        return placed
    }
}

/// Shows Buddy's drawings over everything, lets clicks through, and takes them away again.
@MainActor
final class DrawingBoard: ObservableObject {
    static let shared = DrawingBoard()

    @Published private(set) var marks: [ScreenMark] = []
    private var windows: [NSWindow] = []
    private var clearing: DispatchWorkItem?
    /// Nobody wants a forgotten circle on their screen all day.
    static let longest: TimeInterval = 180

    var isShowing: Bool { !marks.isEmpty }

    func add(_ new: [ScreenMark]) {
        guard !new.isEmpty else { return }
        marks = Array((marks + new).suffix(ScreenMark.most))
        guard !SnapshotMode.isActive else { return }
        if windows.isEmpty { windows = NSScreen.screens.map(makeWindow) }
        clearing?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.clear() }
        clearing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.longest, execute: work)
    }

    func clear() {
        clearing?.cancel()
        clearing = nil
        guard isShowing || !windows.isEmpty else { return }
        marks = []
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }

    private func makeWindow(on screen: NSScreen) -> NSWindow {
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.contentView = NSHostingView(rootView: MarksView(board: self, screenFrame: screen.frame))
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        return window
    }

    /// For rendered screenshots.
    static func preview(_ marks: [ScreenMark], in frame: CGRect) -> some View {
        let board = DrawingBoard()
        board.marks = marks
        return MarksView(board: board, screenFrame: frame, drawnAtOnce: true)
    }
}

private struct MarksView: View {
    @ObservedObject var board: DrawingBoard
    let screenFrame: CGRect
    var drawnAtOnce = false

    var body: some View {
        let shapes = board.marks.filter { screenFrame.intersects($0.rect.insetBy(dx: -1, dy: -1)) }
        let outlines = shapes.map { local($0) }
        let labels = self.labels(for: shapes, outlines: outlines)
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(shapes.enumerated()), id: \.offset) { index, mark in
                DrawnMark(mark: mark, rect: outlines[index], from: point(mark.from), to: point(mark.to), label: labels[index], drawnAtOnce: drawnAtOnce)
            }
        }
        .frame(width: screenFrame.width, height: screenFrame.height)
        .ignoresSafeArea()
    }

    private func labels(for shapes: [ScreenMark], outlines: [CGRect]) -> [CGRect] {
        var items: [(rect: CGRect, size: CGSize)] = []
        for (index, mark) in shapes.enumerated() {
            let size = ScreenMark.labelSize(mark.label)
            switch mark.kind {
            case .text:
                // Words are their own label; the others keep clear of them.
                let middle = point(mark.from)
                items.append((CGRect(x: middle.x - size.width / 2, y: middle.y - 13, width: size.width, height: 26), .zero))
            case .arrow:
                // An arrow's words stand where it starts, away from what it points at.
                items.append((CGRect(origin: point(mark.from), size: .zero), mark.label.isEmpty ? .zero : size))
            case .circle, .box:
                items.append((outlines[index], mark.label.isEmpty ? .zero : size))
            }
        }
        return ScreenMark.placeLabels(items, in: CGRect(origin: .zero, size: screenFrame.size))
    }

    /// SwiftUI measures from the top left of the window.
    private func point(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - screenFrame.minX, y: screenFrame.maxY - point.y) }

    private func local(_ mark: ScreenMark) -> CGRect {
        let rect = mark.rect
        let flipped = CGRect(x: rect.minX - screenFrame.minX, y: screenFrame.maxY - rect.maxY, width: rect.width, height: rect.height)
        switch mark.kind {
        case .circle: return flipped.insetBy(dx: -max(10, flipped.width * 0.12), dy: -max(8, flipped.height * 0.14))
        case .box: return flipped.insetBy(dx: -6, dy: -6)
        case .arrow, .text: return flipped
        }
    }
}

private struct DrawnMark: View {
    let mark: ScreenMark
    let rect: CGRect
    let from: CGPoint
    let to: CGPoint
    let label: CGRect
    var drawnAtOnce: Bool
    @State private var drawn = false

    var body: some View {
        let done = drawn || drawnAtOnce || Motion.reduced
        ZStack(alignment: .topLeading) {
            switch mark.kind {
            case .circle: line(Path(ellipseIn: rect), done)
            case .box: line(Path(roundedRect: rect, cornerRadius: min(12, rect.height / 3)), done)
            case .arrow: line(Self.arrow(from: from, to: to), done)
            case .text: words(mark.label).position(from)
            }
            if label != .zero { words(mark.label).position(x: label.midX, y: label.midY).opacity(done ? 1 : 0) }
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.55)) { drawn = true } }
    }

    private func line(_ path: Path, _ done: Bool) -> some View {
        path.trimmedPath(from: 0, to: done ? 1 : 0)
            .stroke(mark.tint.color, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
    }

    private func words(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(mark.tint.ink)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(mark.tint.color))
            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
            .fixedSize()
    }

    /// A line with a slight bend, and a head that follows it.
    static func arrow(from: CGPoint, to: CGPoint) -> Path {
        let length = max(hypot(to.x - from.x, to.y - from.y), 1)
        let bend = min(length * 0.12, 40)
        let middle = CGPoint(x: (from.x + to.x) / 2 - (to.y - from.y) / length * bend, y: (from.y + to.y) / 2 + (to.x - from.x) / length * bend)
        let angle = atan2(to.y - middle.y, to.x - middle.x)
        let head = min(max(length * 0.14, 14), 26)
        var path = Path()
        path.move(to: from)
        path.addQuadCurve(to: to, control: middle)
        for side in [CGFloat.pi * 0.82, -CGFloat.pi * 0.82] {
            path.move(to: to)
            path.addLine(to: CGPoint(x: to.x + cos(angle + side) * head, y: to.y + sin(angle + side) * head))
        }
        return path
    }
}
