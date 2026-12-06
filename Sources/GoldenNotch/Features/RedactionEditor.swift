import AppKit
import SwiftUI

/// A small window for one screenshot: every piece of text is outlined, click one to hide or show it.
final class RedactionEditor: NSObject, NSWindowDelegate {
    static let shared = RedactionEditor()
    private var window: NSWindow?

    func show(_ shot: ScreenshotStore.Shot, store: ScreenshotStore) {
        guard let image = NSImage(contentsOf: shot.url), image.size.width > 0, image.size.height > 0 else { return }
        window?.close()
        let visible = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1200, height: 800)
        let scale = min(1, min((visible.width * 0.8) / image.size.width, (visible.height * 0.75) / image.size.height))
        let size = NSSize(width: max(420, image.size.width * scale), height: image.size.height * scale)
        let view = RedactionEditorView(shot: shot, store: store, image: image, imageSize: NSSize(width: image.size.width * scale, height: image.size.height * scale)) { [weak self] in
            self?.window?.close()
        }
        let panel = NSWindow(contentRect: NSRect(origin: .zero, size: NSSize(width: size.width, height: size.height + 48)),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "Choose What's Hidden"
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: view)
        panel.delegate = self
        panel.center()
        window = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { window = nil }
}

private struct RedactionEditorView: View {
    let shot: ScreenshotStore.Shot
    let store: ScreenshotStore
    let image: NSImage
    let imageSize: NSSize
    let close: () -> Void

    @State private var regions: [Redactor.Region] = []
    @State private var hidden: Set<Int> = []
    @State private var loading = true
    @State private var hovered: Int?

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: imageSize.width, height: imageSize.height)
                ForEach(regions.indices, id: \.self) { index in
                    let rect = regions[index].rect
                    let isHidden = hidden.contains(index)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(isHidden ? Color.black : Color.accentColor.opacity(hovered == index ? 0.22 : 0.001))
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(Color.accentColor.opacity(isHidden ? (hovered == index ? 0.9 : 0) : 0.55), lineWidth: 1)
                        )
                        .frame(width: rect.width * imageSize.width + 6, height: rect.height * imageSize.height + 4)
                        .offset(x: rect.minX * imageSize.width - 3, y: rect.minY * imageSize.height - 2)
                        .onHover { hovered = $0 ? index : (hovered == index ? nil : hovered) }
                        .onTapGesture {
                            if isHidden { hidden.remove(index) } else { hidden.insert(index) }
                        }
                        .accessibilityLabel(isHidden ? "Hidden text" : "Visible text")
                        .accessibilityAddTraits(.isButton)
                }
                if loading {
                    ProgressView().controlSize(.small)
                        .padding(8)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .padding(10)
                }
            }
            .frame(width: imageSize.width, height: imageSize.height)
            .frame(maxWidth: .infinity)
            .background(Color.black.opacity(0.85))

            HStack(spacing: 10) {
                Text(loading ? "Finding text…" : regions.isEmpty ? "No text found in this screenshot." : "Click any text to hide or show it. \(hidden.count) hidden.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("Reset") {
                    hidden = Set(regions.indices.filter { regions[$0].sensitive })
                }
                .disabled(loading)
                Button("Copy") {
                    store.setHidden(hidden, for: shot)
                    store.copyShareable(shot, force: true) { _ in }
                    close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(loading)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
        }
        .onAppear {
            store.regions(shot) { found, nowHidden in
                regions = found
                hidden = nowHidden
                loading = false
            }
        }
    }
}
