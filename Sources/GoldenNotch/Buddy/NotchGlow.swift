import AppKit
import SwiftUI

/// Light behind the notch while Buddy talks, or while Claude waits for your answer, as in the app's icon: gold along the edge and spilling out below,
/// brighter with each word. It has a window of its own under the notch, so clicks go through it.
@MainActor
final class NotchGlow {
    /// The black shape the light is behind.
    struct Outline: Equatable {
        var frame: NSRect
        var ears: CGFloat
        var corners: CGFloat
        /// The small floating pill on a display without a notch.
        var isPill = false

        var path: CGPath {
            let rect = CGRect(origin: .zero, size: frame.size)
            return isPill ? RoundedRectangle(cornerRadius: corners, style: .continuous).path(in: rect).cgPath : NotchShape(topRadius: ears, bottomRadius: corners).path(in: rect).cgPath
        }
    }

    private var window: NSPanel?
    private var light: GlowView?
    private var outline: Outline?
    private var next: (outline: Outline, since: Date)?
    private var isLit = false

    /// `level`: how loud Buddy is, 0 to 1.
    func shine(_ level: Float, around shape: Outline, under panel: NSPanel) {
        if window == nil { open(under: panel) }
        guard let window, let light else { return }
        if shape == outline {
            next = nil
            if !isLit { turn(on: true, seconds: 0.25) }
        } else if outline == nil {
            fit(shape)
            turn(on: true, seconds: 0.25)
        } else {
            // The notch is opening, closing or making room: the light goes down and comes back around the new shape.
            if isLit { turn(on: false, seconds: 0.12) }
            if next?.outline != shape { next = (shape, Date()) }
            if let next, Date().timeIntervalSince(next.since) > 0.35 {
                self.next = nil
                fit(shape)
                turn(on: true, seconds: 0.3)
            }
        }
        window.sharingType = panel.sharingType
        light.set(Motion.reduced ? 0.5 : level)
    }

    /// Buddy has finished talking.
    func fade() {
        guard let window, outline != nil else { return }
        outline = nil
        next = nil
        turn(on: false, seconds: 0.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.outline == nil, self.window === window else { return }
            self.close()
        }
    }

    func close() {
        window?.orderOut(nil)
        window = nil
        light = nil
        outline = nil
        next = nil
        isLit = false
    }

    private func open(under panel: NSPanel) {
        let window = NSPanel(contentRect: panel.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: panel.level.rawValue - 2)
        window.collectionBehavior = panel.collectionBehavior
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.alphaValue = 0
        let light = GlowView()
        window.contentView = light
        self.window = window
        self.light = light
    }

    private func fit(_ shape: Outline) {
        guard let window, let light else { return }
        outline = shape
        window.setFrame(GlowView.room(around: shape.frame), display: false)
        light.fit(shape, scale: window.screen?.backingScaleFactor ?? 2)
        window.orderFrontRegardless()
    }

    private func turn(on: Bool, seconds: TimeInterval) {
        isLit = on
        guard let window else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = seconds
            window.animator().alphaValue = on ? 1 : 0
        }
    }
}

/// The light itself, in the icon's colors. Loudness only moves and dims finished layers, which costs next to nothing.
final class GlowView: NSView {
    private static let side: CGFloat = 130
    private static let below: CGFloat = 130

    static func room(around frame: NSRect) -> NSRect {
        NSRect(x: frame.minX - side, y: frame.minY - below, width: frame.width + side * 2, height: frame.height + below)
    }

    private let wide = CAGradientLayer()
    private let near = CAGradientLayer()
    private let rim = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        let amber = NSColor(srgbRed: 0.788, green: 0.541, blue: 0.180, alpha: 1), gold = NSColor(srgbRed: 0.941, green: 0.725, blue: 0.353, alpha: 1)
        for (gradient, stops) in [
            (wide, [(0, amber, 0.9), (0.4, amber, 0.42), (0.75, amber, 0.1), (1, amber, 0)]),
            (near, [(0, gold, 1), (0.35, gold, 0.62), (0.7, amber, 0.2), (1, amber, 0)]),
        ] as [(CAGradientLayer, [(Double, NSColor, CGFloat)])] {
            gradient.type = .radial
            gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 1)
            gradient.locations = stops.map { NSNumber(value: $0.0) }
            gradient.colors = stops.map { $0.1.withAlphaComponent($0.2).cgColor }
            layer?.addSublayer(gradient)
        }
        layer?.addSublayer(rim)
        set(0)
    }

    required init?(coder: NSCoder) { nil }

    func fit(_ shape: NotchGlow.Outline, scale: CGFloat) {
        let size = shape.frame.size
        let middle = CGPoint(x: Self.side + size.width / 2, y: Self.below)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // At its loudest; `set` makes both smaller from there. Under the open notch it ends before the window does.
        let reach = min(size.width * 0.56, (size.width / 2 + Self.side) / 1.45)
        near.bounds = CGRect(x: 0, y: 0, width: reach * 2.04, height: 104)
        near.position = CGPoint(x: middle.x, y: middle.y + 2)
        wide.bounds = CGRect(x: 0, y: 0, width: reach * 2.9, height: 218)
        wide.position = middle
        rim.frame = CGRect(origin: .zero, size: Self.room(around: shape.frame).size)
        rim.contentsScale = scale
        rim.contents = Self.edge(of: shape, size: rim.bounds.size, scale: scale)
        CATransaction.commit()
    }

    func set(_ level: Float) {
        let level = CGFloat(min(max(level, 0), 1))
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.1)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        near.opacity = Float(0.30 + 0.60 * level)
        wide.opacity = Float(0.18 + 0.42 * level)
        rim.opacity = Float(0.45 + 0.50 * level)
        let size = CATransform3DMakeScale(0.89 + 0.11 * level, 0.5 + 0.5 * level, 1)
        near.transform = size
        wide.transform = size
        CATransaction.commit()
    }

    /// The thin bright line along the edge, white-hot at the bottom and gone at the top, with a soft gold one around it.
    private static func edge(of shape: NotchGlow.Outline, size: CGSize, scale: CGFloat) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        // The outline has its top at 0; here up is up.
        context.translateBy(x: side, y: size.height)
        context.scaleBy(x: 1, y: -1)
        let path = shape.path
        func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat) -> CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

        context.saveGState()
        context.setShadow(offset: .zero, blur: 12 * scale, color: color(1, 0.843, 0.541, 0.85))
        context.setStrokeColor(color(1, 0.843, 0.541, 0.55))
        context.setLineWidth(2)
        context.addPath(path)
        context.strokePath()
        context.restoreGState()

        context.addPath(path)
        context.setLineWidth(2.6)
        context.replacePathWithStrokedPath()
        context.clip()
        let height = shape.frame.height
        if let fade = CGGradient(colorsSpace: space, colors: [color(0.91, 0.706, 0.369, 0), color(0.953, 0.796, 0.514, 0.75), color(1, 0.945, 0.812, 1)] as CFArray, locations: [0, 0.55, 1]) {
            context.drawLinearGradient(fade, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: height), options: [.drawsAfterEndLocation])
        }
        context.resetClip()
        // Nothing where the notch meets the top of the screen.
        context.setBlendMode(.destinationIn)
        if let fade = CGGradient(colorsSpace: space, colors: [color(0, 0, 0, 0), color(0, 0, 0, 0.25), color(0, 0, 0, 1)] as CFArray, locations: [0, 0.3, 1]) {
            context.drawLinearGradient(fade, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: min(height, 80) * 0.8), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        return context.makeImage()
    }

    // MARK: Pictures

    /// The glow around a shape as a picture, for the rendered screenshots.
    static func picture(of shape: NotchGlow.Outline, level: Float) -> NSImage? {
        let view = GlowView(frame: NSRect(origin: .zero, size: room(around: shape.frame).size))
        view.fit(shape, scale: 2)
        view.set(level)
        let size = view.frame.size
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: 2, y: 2)
        view.layer?.frame = view.bounds
        view.layer?.render(in: context)
        return context.makeImage().map { NSImage(cgImage: $0, size: size) }
    }

    /// The closed notch over a wallpaper, lit.
    struct Preview: View {
        let level: Float
        var width: CGFloat = 212
        var isLight = false

        var body: some View {
            let shape = NotchGlow.Outline(frame: NSRect(x: 0, y: 0, width: width, height: 32), ears: 6, corners: 11)
            ZStack(alignment: .top) {
                LinearGradient(colors: isLight ? [Color(red: 0.81, green: 0.89, blue: 0.96), Color(red: 0.97, green: 0.86, blue: 0.78)]
                                              : [Color(red: 0.13, green: 0.19, blue: 0.29), Color(red: 0.35, green: 0.25, blue: 0.39), Color(red: 0.69, green: 0.42, blue: 0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if let image = GlowView.picture(of: shape, level: level) {
                    Image(nsImage: image)
                }
                NotchShape(topRadius: 6, bottomRadius: 11).fill(.black).frame(width: width, height: 32)
            }
            .frame(width: 520, height: 180, alignment: .top)
            .clipped()
        }
    }
}
