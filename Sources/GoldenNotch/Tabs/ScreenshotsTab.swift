import AppKit
import SwiftUI

/// Recent screenshots from the folder macOS saves them to. Drag one out, click to Quick Look,
/// double-click to open, right-click for Copy, Add to Shelf and Show in Finder.
struct ScreenshotsTab: View {
    @ObservedObject var store: ScreenshotStore
    let shelf: ShelfStore

    var body: some View {
        NotchCard(padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    CardTitle(text: store.shots.isEmpty ? "Screenshots" : "Screenshots · \(store.shots.count)", symbol: "camera.viewfinder")
                    Spacer()
                    Button {
                        ScreenshotTaker.take(.area)
                    } label: {
                        Label("Take Screenshot", systemImage: "camera.viewfinder")
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                    .help("Drag over the part of the screen you want. Same as Command-Shift-4.")
                    Menu {
                        Button("Area to Clipboard") { ScreenshotTaker.take(.areaToClipboard) }
                        Button("A Window") { ScreenshotTaker.take(.window) }
                        Button("Recording and More Options…") { ScreenshotTaker.take(.options) }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Other ways to capture")
                    Button {
                        store.openFolder()
                    } label: {
                        Label(store.folder.lastPathComponent, systemImage: "folder")
                    }
                    .buttonStyle(PillButtonStyle())
                    .help("Open the folder screenshots are saved to")
                }
                strip
            }
        }
        .onAppear { store.start() }
    }

    @ViewBuilder
    private var strip: some View {
        if store.cantRead {
            VStack(spacing: 8) {
                HintText(text: "GoldenNotch needs permission to see your \(store.folder.lastPathComponent) folder, where your screenshots are saved. Turn it on under Privacy & Security, Files and Folders, GoldenNotch.")
                    .multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    Button("Open Privacy Settings") { store.openPrivacySettings() }
                        .buttonStyle(PillButtonStyle())
                    Button("Try Again") { store.retry() }
                        .buttonStyle(QuietTextButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.shots.isEmpty && store.savesToClipboard {
            HintText(text: "Your screenshots go to the clipboard instead of a file, so they're in Clipboard history. To keep them here too, press Shift-Command-5, click Options, and choose a folder under Save to.")
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.shots.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 24, weight: .medium))
                Text("Your screenshots show up here")
                    .font(.system(size: 12, weight: .medium))
                Text("Press Shift-Command-4. They're read from \(store.folder.lastPathComponent), where macOS saves them.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
            }
            .foregroundStyle(Color.white.opacity(0.7))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.shots) { shot in
                        ScreenshotTile(shot: shot, store: store, shelf: shelf)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
}

struct ScreenshotTile: View {
    let shot: ScreenshotStore.Shot
    @ObservedObject var store: ScreenshotStore
    let shelf: ShelfStore
    @State private var image: NSImage?
    @State private var hover = false
    @State private var copied = false
    /// How many pieces of private text the last copy covered.
    @State private var hiddenCount = 0

    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    static func relative(_ date: Date) -> String {
        Date().timeIntervalSince(date) < 60 ? "Just now" : formatter.localizedString(for: date, relativeTo: Date())
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Color.white.opacity(0.06)
                    }
                }
                .frame(width: 120, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(hover ? 0.35 : 0.1), lineWidth: 1)
                )

                if hover || copied {
                    Button { copyHidingPrivateText() } label: {
                        Image(systemName: copied ? (hiddenCount > 0 ? "eye.slash" : "checkmark") : "doc.on.doc")
                    }
                    .buttonStyle(CircleIconButtonStyle(size: 22, filled: true))
                    .help(Prefs.redactShots ? "Copy, with emails, numbers and keys hidden" : "Copy")
                    .padding(4)
                }
            }
            Text(copied && hiddenCount > 0 ? "\(hiddenCount) hidden" : Self.relative(shot.date))
                .font(.system(size: 10.5))
                .foregroundStyle(Color.white.opacity(0.7))
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help(shot.url.lastPathComponent)
        .onTapGesture(count: 2) { store.open(shot) }
        .onTapGesture { ShelfQuickLook.shared.show(urls: [shot.url]) }
        .onDrag { dragProvider() }
        .contextMenu {
            Button(Prefs.redactShots ? "Copy with Private Text Hidden" : "Copy") { copyHidingPrivateText() }
            if Prefs.redactShots {
                Button("Copy Original") { store.copy(shot) }
            }
            Button("Choose What's Hidden…") { RedactionEditor.shared.show(shot, store: store) }
            if store.hasOriginal(shot) {
                Button("Restore Original") {
                    store.restoreOriginal(shot)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { store.thumbnail(for: shot) { image = $0 } }
                }
            }
            Divider()
            Button("Quick Look") { ShelfQuickLook.shared.show(urls: [shot.url]) }
            Button("Open") { store.open(shot) }
            Button("Add to Shelf") { shelf.add(urls: [shot.url]) }
            Divider()
            Button("Show in Finder") { store.reveal(shot) }
        }
        .onAppear { store.thumbnail(for: shot) { image = $0 } }
    }

    private func copyHidingPrivateText() {
        store.copyShareable(shot) { hidden in
            hiddenCount = hidden
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + (hidden > 0 ? 2 : 1.2)) { copied = false }
        }
    }

    /// Dragging out gives the copy with private text covered; it is made when the drop asks for it.
    private func dragProvider() -> NSItemProvider {
        guard Prefs.redactShots else { return NSItemProvider(contentsOf: shot.url) ?? NSItemProvider() }
        let provider = NSItemProvider()
        provider.suggestedName = shot.name
        let shot = shot, store = store
        provider.registerFileRepresentation(forTypeIdentifier: "public.png", fileOptions: [], visibility: .all) { completion in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = store.shareableBlocking(shot)
                completion(result.url, false, nil)
            }
            return nil
        }
        return provider
    }
}
