import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Clipboard history in a floating window in the middle of the screen, like Raycast's: a big search field,
/// the list on the left and a preview on the right. Opens with the clipboard shortcut. It never makes
/// GoldenNotch the active app, so Return pastes straight into the app you were using.
@MainActor
final class ClipboardPanelController: NSObject, NSWindowDelegate {
    private let clipboard: ClipboardHistory
    private var panel: ClipboardFloatingPanel?
    private let state = ClipboardPanelState()
    private var monitor: Any?

    init(clipboard: ClipboardHistory) {
        self.clipboard = clipboard
    }

    var isShown: Bool { panel?.isVisible == true }

    func toggle() {
        isShown ? close() : show()
    }

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        state.reset()
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.minY + visible.height * 0.58 - size.height / 2))
        }
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }
        state.focusRequest += 1
        startKeys()
    }

    func close() {
        stopKeys()
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func makePanel() -> ClipboardFloatingPanel {
        let panel = ClipboardFloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 780, height: 470))
        panel.delegate = self
        let view = ClipboardPanelView(clipboard: clipboard, state: state, paste: { [weak self] entry, plain in
            self?.paste(entry, plain: plain)
        }, close: { [weak self] in self?.close() })
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 16
        effect.layer?.masksToBounds = true
        let host = NSHostingView(rootView: view)
        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            host.topAnchor.constraint(equalTo: effect.topAnchor),
            host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        panel.contentView = effect
        return panel
    }

    private func paste(_ entry: ClipboardHistory.Entry, plain: Bool) {
        close()
        ClipboardPaster.paste(entry, plain: plain, clipboard: clipboard, close: {})
    }

    // MARK: Keys

    private func startKeys() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return MainActor.assumeIsolated { self.handle(event) } ? nil : event
        }
    }

    private func stopKeys() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let command = flags.contains(.command)
        switch Int(event.keyCode) {
        case kVK_Escape:
            if !state.query.isEmpty { state.query = "" } else { close() }
            return true
        case kVK_DownArrow:
            state.move(1); return true
        case kVK_UpArrow:
            state.move(-1); return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if let entry = state.selectedEntry(in: clipboard) { paste(entry, plain: flags.contains(.shift)) }
            return true
        case kVK_Tab:
            state.cycleKind(flags.contains(.shift) ? -1 : 1); return true
        default:
            break
        }
        if command, let chars = event.charactersIgnoringModifiers?.lowercased() {
            if let n = Int(chars), (1...9).contains(n) {
                let list = state.filtered(clipboard)
                if list.indices.contains(n - 1) { paste(list[n - 1], plain: flags.contains(.shift)) }
                return true
            }
            if chars == "p", let entry = state.selectedEntry(in: clipboard) {
                clipboard.togglePin(entry); return true
            }
            if chars == "w" { close(); return true }
        }
        return false
    }
}

final class ClipboardFloatingPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        isMovableByWindowBackground = true
        isFloatingPanel = true
        level = .modalPanel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// What the panel is showing: the search, the type filter and the selected row.
@MainActor
final class ClipboardPanelState: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { selected = 0 } } }
    @Published var kind: ClipboardHistory.Kind? { didSet { selected = 0 } }
    @Published var selected = 0
    @Published var focusRequest = 0
    private var lastCount = 0

    func reset() {
        query = ""
        kind = nil
        selected = 0
    }

    func filtered(_ clipboard: ClipboardHistory) -> [ClipboardHistory.Entry] {
        var list = clipboard.ordered
        if let kind { list = list.filter { $0.kind == kind } }
        let needle = query.trimmingCharacters(in: .whitespaces)
        let result: [ClipboardHistory.Entry]
        if needle.isEmpty {
            result = list
        } else {
            result = list
                .compactMap { entry in ClipboardHistory.score(entry.preview, needle).map { (entry, $0) } }
                .sorted { $0.1 > $1.1 }
                .map(\.0)
        }
        lastCount = result.count
        return result
    }

    func selectedEntry(in clipboard: ClipboardHistory) -> ClipboardHistory.Entry? {
        let list = filtered(clipboard)
        return list.indices.contains(selected) ? list[selected] : list.first
    }

    func move(_ delta: Int) {
        selected = max(0, min(max(lastCount - 1, 0), selected + delta))
    }

    func cycleKind(_ delta: Int) {
        let all: [ClipboardHistory.Kind?] = [nil] + ClipboardHistory.Kind.allCases.map { Optional($0) }
        let index = all.firstIndex(where: { $0 == kind }) ?? 0
        kind = all[(index + delta + all.count) % all.count]
    }
}

struct ClipboardPanelView: View {
    @ObservedObject var clipboard: ClipboardHistory
    @ObservedObject var state: ClipboardPanelState
    var paste: (ClipboardHistory.Entry, Bool) -> Void
    var close: () -> Void
    @AppStorage(Prefs.Key.clipboardEnabled) private var enabled = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        let list = state.filtered(clipboard)
        let current = list.indices.contains(state.selected) ? list[state.selected] : list.first
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("Search clipboard history", text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 19))
                    .focused($searchFocused)
                Picker("", selection: $state.kind) {
                    Text("All").tag(ClipboardHistory.Kind?.none)
                    ForEach(ClipboardHistory.Kind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(ClipboardHistory.Kind?.some(kind))
                    }
                }
                .labelsHidden()
                .frame(width: 110)
                .help("Filter by type (Tab)")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            Divider()

            if !enabled {
                VStack(spacing: 10) {
                    Text("Clipboard history is off").font(.system(size: 15, weight: .semibold))
                    Text("Turn it on to keep the text, links, images and files you copy, saved on this Mac only.")
                        .foregroundStyle(.secondary)
                    Button("Turn On") { enabled = true }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if list.isEmpty {
                Text(clipboard.entries.isEmpty ? "Copy something and it shows up here." : "Nothing matches.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 2) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { index, entry in
                                    PanelRow(entry: entry, index: index, selected: index == state.selected)
                                        .id(entry.id)
                                        .onTapGesture(count: 2) { paste(entry, false) }
                                        .onTapGesture { state.selected = index }
                                        .contextMenu {
                                            Button("Paste") { paste(entry, false) }
                                            Button("Paste as Plain Text") { paste(entry, true) }
                                            Button(entry.pinned ? "Unpin" : "Pin") { clipboard.togglePin(entry) }
                                            Divider()
                                            Button("Delete") { clipboard.remove(entry) }
                                        }
                                }
                            }
                            .padding(8)
                        }
                        .onChange(of: state.selected) { value in
                            if list.indices.contains(value) { proxy.scrollTo(list[value].id) }
                        }
                    }
                    .frame(width: 330)
                    Divider()
                    if let current {
                        PanelPreview(entry: current)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            Divider()
            HStack(spacing: 16) {
                hint("↩", "Paste")
                hint("⇧↩", "Plain text")
                hint("⌘1–9", "Quick paste")
                hint("⌘P", "Pin")
                hint("⇥", "Filter")
                Spacer()
                hint("esc", "Close")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
        }
        .onAppear { searchFocused = true }
        .onChange(of: state.focusRequest) { _ in searchFocused = true }
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.1)))
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

private struct PanelRow: View {
    let entry: ClipboardHistory.Entry
    let index: Int
    let selected: Bool

    var body: some View {
        HStack(spacing: 9) {
            Group {
                if entry.kind == .image, let data = entry.imageData, let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 22, height: 16).clipShape(RoundedRectangle(cornerRadius: 3))
                } else if entry.kind == .file, let first = entry.fileURLs.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: first.path)).resizable().frame(width: 18, height: 18)
                } else {
                    Image(systemName: entry.kind.symbol).foregroundStyle(.secondary)
                }
            }
            .frame(width: 22)
            Text(entry.preview)
                .lineLimit(1)
                .truncationMode(.tail)
                .font(.system(size: 13))
            Spacer(minLength: 4)
            if entry.pinned {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            if index < 9 {
                Text("⌘\(index + 1)").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Color.accentColor.opacity(0.35) : Color.clear))
        .contentShape(Rectangle())
    }
}

private struct PanelPreview: View {
    let entry: ClipboardHistory.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                switch entry.kind {
                case .image:
                    if let data = entry.imageData, let image = NSImage(data: data) {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .file:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(entry.fileURLs, id: \.self) { url in
                                HStack(spacing: 8) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 28, height: 28)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(url.lastPathComponent).font(.system(size: 13, weight: .medium))
                                        Text(url.deletingLastPathComponent().path).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                default:
                    ScrollView {
                        Text(entry.text)
                            .font(ClipKind(entry.text) == .code ? .system(size: 12.5, design: .monospaced) : .system(size: 13.5))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(16)
            .frame(maxHeight: .infinity, alignment: .top)
            Divider()
            VStack(alignment: .leading, spacing: 5) {
                info("Type", entry.kind.title)
                if let app = entry.sourceApp { info("Copied from", app) }
                if entry.date > .distantPast { info("Copied", entry.date.formatted(date: .abbreviated, time: .shortened)) }
                if entry.kind == .text || entry.kind == .link { info("Characters", "\(entry.text.count)") }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func info(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).lineLimit(1)
        }
        .font(.system(size: 11.5))
    }
}
