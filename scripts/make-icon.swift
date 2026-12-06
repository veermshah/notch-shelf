// Draws the app icon: a golden apple with the MacBook notch cut into its top.
// Run: swift scripts/make-icon.swift Resources/AppIcon.png
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let size: CGFloat = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Work in top-left coordinates.
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, alpha])!
}
func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}

// The macOS icon tile: 824 points with a continuous corner, centered.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
ctx.addPath(tilePath)
ctx.setFillColor(color(0x15120C))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
// Background: warm near-black, a soft gold glow behind the apple.
ctx.drawLinearGradient(gradient([(0, color(0x2A2216)), (1, color(0x0D0B08))]),
                       start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
ctx.drawRadialGradient(gradient([(0, color(0xFFC83D, 0.42)), (0.55, color(0xFFB020, 0.10)), (1, color(0xFFB020, 0))]),
                       startCenter: CGPoint(x: 512, y: 520), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 520), endRadius: 450, options: [])

// The apple: two full shoulders, a slightly narrower base with a small dip.
let apple = CGMutablePath()
apple.move(to: CGPoint(x: 512, y: 318))
apple.addCurve(to: CGPoint(x: 226, y: 470), control1: CGPoint(x: 440, y: 226), control2: CGPoint(x: 226, y: 250))
apple.addCurve(to: CGPoint(x: 418, y: 800), control1: CGPoint(x: 226, y: 650), control2: CGPoint(x: 326, y: 800))
apple.addCurve(to: CGPoint(x: 512, y: 778), control1: CGPoint(x: 462, y: 800), control2: CGPoint(x: 484, y: 778))
apple.addCurve(to: CGPoint(x: 606, y: 800), control1: CGPoint(x: 540, y: 778), control2: CGPoint(x: 562, y: 800))
apple.addCurve(to: CGPoint(x: 798, y: 470), control1: CGPoint(x: 698, y: 800), control2: CGPoint(x: 798, y: 650))
apple.addCurve(to: CGPoint(x: 512, y: 318), control1: CGPoint(x: 798, y: 250), control2: CGPoint(x: 584, y: 226))
apple.closeSubpath()

// Drop shadow under the apple.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: color(0x000000, 0.55))
ctx.addPath(apple)
ctx.setFillColor(color(0xF2B21C))
ctx.fillPath()
ctx.restoreGState()

// Gold body.
ctx.saveGState()
ctx.addPath(apple)
ctx.clip()
ctx.drawRadialGradient(gradient([(0, color(0xFFF3B0)), (0.28, color(0xFFD84A)), (0.68, color(0xF2A91A)), (1, color(0xA8650A))]),
                       startCenter: CGPoint(x: 400, y: 420), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 540), endRadius: 410, options: [.drawsAfterEndLocation])
// A soft sheen on the upper left shoulder.
ctx.saveGState()
ctx.translateBy(x: 330, y: 450)
ctx.rotate(by: -0.5)
ctx.scaleBy(x: 1, y: 1.7)
ctx.drawRadialGradient(gradient([(0, color(0xFFFFFF, 0.7)), (1, color(0xFFFFFF, 0))]),
                       startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 62, options: [])
ctx.restoreGState()
// A rim of light along the bottom edge.
ctx.addPath(apple)
ctx.setStrokeColor(color(0xFFE89A, 0.35))
ctx.setLineWidth(10)
ctx.strokePath()
ctx.restoreGState()

// The notch: hangs from the top edge of the tile and cuts into the top of the apple.
let notchWidth: CGFloat = 268
let notchBottom: CGFloat = 372
let radius: CGFloat = 40
let left = 512 - notchWidth / 2, right = 512 + notchWidth / 2
let notch = CGMutablePath()
notch.move(to: CGPoint(x: left - 26, y: 100))
// Small outward curves where the notch meets the top edge, like the real one.
notch.addQuadCurve(to: CGPoint(x: left, y: 126), control: CGPoint(x: left, y: 100))
notch.addLine(to: CGPoint(x: left, y: notchBottom - radius))
notch.addQuadCurve(to: CGPoint(x: left + radius, y: notchBottom), control: CGPoint(x: left, y: notchBottom))
notch.addLine(to: CGPoint(x: right - radius, y: notchBottom))
notch.addQuadCurve(to: CGPoint(x: right, y: notchBottom - radius), control: CGPoint(x: right, y: notchBottom))
notch.addLine(to: CGPoint(x: right, y: 126))
notch.addQuadCurve(to: CGPoint(x: right + 26, y: 100), control: CGPoint(x: right, y: 100))
notch.closeSubpath()
ctx.addPath(notch)
ctx.setFillColor(color(0x000000))
ctx.fillPath()
// A thin gold line where the notch meets the apple, so the cut reads at small sizes.
ctx.saveGState()
ctx.addPath(apple)
ctx.clip()
ctx.addPath(notch)
ctx.setStrokeColor(color(0x7A4A06, 0.9))
ctx.setLineWidth(7)
ctx.strokePath()
ctx.restoreGState()

// The camera.
ctx.setFillColor(color(0x1B1D24))
ctx.fillEllipse(in: CGRect(x: 512 - 16, y: 222, width: 32, height: 32))
ctx.setFillColor(color(0x3A4A78, 0.9))
ctx.fillEllipse(in: CGRect(x: 512 - 6, y: 232, width: 12, height: 12))

// A leaf beside the notch.
let leaf = CGMutablePath()
leaf.move(to: CGPoint(x: 676, y: 276))
leaf.addCurve(to: CGPoint(x: 826, y: 172), control1: CGPoint(x: 684, y: 204), control2: CGPoint(x: 752, y: 164))
leaf.addCurve(to: CGPoint(x: 676, y: 276), control1: CGPoint(x: 826, y: 246), control2: CGPoint(x: 760, y: 284))
leaf.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: color(0x000000, 0.45))
ctx.addPath(leaf)
ctx.setFillColor(color(0xF2B21C))
ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(leaf)
ctx.clip()
ctx.drawLinearGradient(gradient([(0, color(0xFFE98A)), (1, color(0xC98A12))]),
                       start: CGPoint(x: 826, y: 172), end: CGPoint(x: 676, y: 276), options: [])
ctx.restoreGState()
ctx.move(to: CGPoint(x: 688, y: 268))
ctx.addQuadCurve(to: CGPoint(x: 804, y: 190), control: CGPoint(x: 738, y: 212))
ctx.setStrokeColor(color(0x8A5A08, 0.55))
ctx.setLineWidth(6)
ctx.setLineCap(.round)
ctx.strokePath()

ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
