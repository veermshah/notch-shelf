import AppKit
import SwiftUI

// Shared look for everything inside the notch: soft cards on black, rounded type,
// one accent color at a time, and springy motion.

enum Theme {
    static let cardFill = Color.white.opacity(0.065)
    static let cardStroke = Color.white.opacity(0.06)
    static let cardRadius: CGFloat = 13
    static let secondary = Color.white.opacity(0.6)
    static let tertiary = Color.white.opacity(0.55)
    static var spring: Animation { Motion.spring(response: 0.38, dampingFraction: 0.8) }
}

/// A rounded panel that groups one thing.
struct NotchCard<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Theme.cardStroke, lineWidth: 1)
            )
    }
}

struct SectionDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.1))
            .frame(width: 1)
            .padding(.vertical, 4)
    }
}

/// A vertical scroll view whose edges fade out instead of cutting rows in half.
struct FadingScroll<Content: View>: View {
    var top: CGFloat = 0
    var bottom: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) { content }
            .mask(
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: top)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: bottom)
                }
            )
    }
}

struct CardTitle: View {
    let text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .bold))
            }
            Text(text.uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.8)
        }
        .foregroundStyle(Theme.tertiary)
        // Every card header is the same height, so titles sit on one line across tabs.
        .frame(height: 20, alignment: .leading)
    }
}

struct PillButtonStyle: ButtonStyle {
    var prominent = false
    var tint: Color = .white
    /// A fixed width, so a row of pills lines up.
    var width: CGFloat?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .frame(width: width.map { $0 - 22 })
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(prominent ? tint.opacity(configuration.isPressed ? 0.75 : 0.95) : Color.white.opacity(configuration.isPressed ? 0.24 : 0.12))
            )
            .foregroundStyle(prominent ? Color.black : Color.white)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(Motion.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Quiet text button for actions like Clear: gray, white on hover, no pill.
struct QuietTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietLabel(configuration: configuration)
    }

    private struct QuietLabel: View {
        let configuration: ButtonStyleConfiguration
        @State private var hover = false

        var body: some View {
            configuration.label
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hover ? Color.white : Theme.secondary)
                .opacity(configuration.isPressed ? 0.6 : 1)
                .onHover { hover = $0 }
        }
    }
}

/// A small switch drawn by GoldenNotch itself, so it reads as on or off even when the panel isn't the key window
/// (the native switch turns gray then, which looks disabled).
struct NotchSwitchStyle: ToggleStyle {
    var tint: Color = Color(red: 0.30, green: 0.85, blue: 0.45)
    var size = CGSize(width: 30, height: 18)

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(Motion.spring(response: 0.25, dampingFraction: 0.75)) { configuration.isOn.toggle() }
        } label: {
            Capsule()
                .fill(configuration.isOn ? tint : Color.white.opacity(0.18))
                .frame(width: size.width, height: size.height)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                        .padding(2)
                }
        }
        .buttonStyle(.plain)
    }
}

/// Round icon buttons for media controls and quick actions.
struct CircleIconButtonStyle: ButtonStyle {
    var size: CGFloat = 30
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: size, height: size)
            .background(Circle().fill(Color.white.opacity(filled ? 0.16 : (configuration.isPressed ? 0.14 : 0))))
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(Motion.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct HintText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color.white.opacity(0.66))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Album art with rounded corners and a soft glow in its own color, or a placeholder.
struct ArtworkView: View {
    let image: NSImage?
    let fallbackIcon: NSImage?
    var size: CGFloat
    var radius: CGFloat
    var glow: Color?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                LinearGradient(
                    colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                if let fallbackIcon {
                    Image(nsImage: fallbackIcon)
                        .resizable()
                        .frame(width: size * 0.5, height: size * 0.5)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.32, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.5))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: (glow ?? .clear).opacity(image == nil ? 0 : 0.45), radius: size * 0.18, y: size * 0.05)
    }
}

/// A thin progress bar you can drag to jump around in the song.
struct Scrubber: View {
    let elapsed: Double
    let duration: Double
    let tint: Color
    var onSeek: (Double) -> Void

    @State private var dragFraction: Double?
    @State private var isHovering = false

    var body: some View {
        GeometryReader { proxy in
            let fraction = dragFraction ?? (duration > 0 ? min(max(elapsed / duration, 0), 1) : 0)
            let height: CGFloat = (isHovering || dragFraction != nil) ? 7 : 4
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16))
                Capsule()
                    .fill(LinearGradient(colors: [tint.opacity(0.75), tint], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(height, proxy.size.width * fraction))
            }
            .frame(height: height)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        dragFraction = min(max(value.location.x / max(proxy.size.width, 1), 0), 1)
                    }
                    .onEnded { value in
                        let final = min(max(value.location.x / max(proxy.size.width, 1), 0), 1)
                        onSeek(final * duration)
                        dragFraction = nil
                    }
            )
            .onHover { hovering in
                withAnimation(Motion.spring(response: 0.25, dampingFraction: 0.75)) { isHovering = hovering }
            }
        }
        .frame(height: 12)
    }
}

/// Opening and closing content: a little blur and scale from the notch, like it pours out of the camera housing.
private struct BlurScaleModifier: ViewModifier {
    let blur: CGFloat
    let scale: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content
            .blur(radius: blur)
            .scaleEffect(scale, anchor: .top)
            .opacity(opacity)
    }
}

extension AnyTransition {
    static var blurScale: AnyTransition {
        if Motion.reduced { return .opacity }
        return .asymmetric(
            insertion: .modifier(
                active: BlurScaleModifier(blur: 10, scale: 0.9, opacity: 0),
                identity: BlurScaleModifier(blur: 0, scale: 1, opacity: 1)
            ),
            removal: .modifier(
                active: BlurScaleModifier(blur: 6, scale: 0.96, opacity: 0),
                identity: BlurScaleModifier(blur: 0, scale: 1, opacity: 1)
            )
        )
    }
}

enum TimeText {
    static func clock(_ seconds: Double) -> String {
        let total = max(Int(seconds), 0)
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func shortTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }
}
