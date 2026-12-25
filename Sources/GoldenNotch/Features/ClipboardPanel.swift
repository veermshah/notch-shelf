import AppKit
import Carbon.HIToolbox
import ImageIO
import SwiftUI

/// Clipboard history in a floating window in the middle of the screen, laid out like Raycast's: a big
/// filter field with a type picker, the history grouped by day on the left, a preview with an
/// Information list on the right, and a bar with "Paste to <app>" and an Actions menu (Command-K).
/// One click pastes an item; pointing at it shows the preview. It never makes GoldenNotch the active app,
/// so the paste goes straight into the app you were using.
@MainActor
final class ClipboardPanelController: NSObject, NSWindowDelegate {
    private let clipboard: ClipboardHistory
    private var panel: ClipboardFloatingPanel?
    private let state = ClipboardPanelState()
    private var monitor: Any?
    /// The app in front when the window opened: the one items are pasted into.
    private var target: NSRunningApplication?
    var onOpenSettings: (() -> Void)?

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
        // The history looks at the clipboard about once a second; this catches a copy made just now.
        clipboard.refresh()
        state.reset()
        let front = NSWorkspace.shared.frontmostApplication
        target = front
        state.targetApp = front?.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : front?.localizedName
        state.canPaste = ClipboardPaster.isAllowed
        state.filter.warmUp(clipboard)
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.minY + visible.height * 0.56 - size.height / 2))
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
        stopRecording()
        stopKeys()
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func makePanel() -> ClipboardFloatingPanel {
        let panel = ClipboardFloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        panel.delegate = self
        let view = ClipboardPanelView(
            clipboard: clipboard,
            state: state,
            actions: { [weak self] entry in self?.actions(for: entry) ?? [] },
            selectKind: { [weak self] kind in
                self?.state.kind = kind
                self?.state.overlay = .none
            },
            startRecording: { [weak self] in self?.startRecording() },
            stopRecording: { [weak self] in self?.stopRecording() },
            allowPasting: { [weak self] in
                self?.close()
                ClipboardPaster.openAccessSettings()
            },
            close: { [weak self] in self?.close() }
        )
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.maskImage = Self.roundedMask(radius: 18)
        let host = FirstMouseHostingView(rootView: view)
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

    /// Rounds the window. The blur behind the window and its shadow follow a mask image, not a layer's corners.
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    // MARK: Actions

    /// Everything you can do with the selected item, in the order the Actions menu lists them.
    func actions(for entry: ClipboardHistory.Entry?) -> [ClipAction] {
        var list: [ClipAction] = []
        if let entry {
            let app = state.targetApp
            list.append(ClipAction(id: "paste", title: app.map { "Paste to \($0)" } ?? "Paste", symbol: "doc.on.clipboard",
                                   keyCode: kVK_Return, keyLabel: "↩") { [weak self] in self?.paste(entry, plain: false) })
            list.append(ClipAction(id: "copy", title: "Copy to Clipboard", symbol: "doc.on.doc",
                                   keyCode: kVK_Return, mods: .command, keyLabel: "⌘↩") { [weak self] in
                self?.clipboard.copy(entry)
                self?.close()
            })
            if entry.kind != .image {
                list.append(ClipAction(id: "plain", title: "Paste as Plain Text", symbol: "textformat",
                                       keyCode: kVK_Return, mods: .shift, keyLabel: "⇧↩") { [weak self] in self?.paste(entry, plain: true) })
            }
            list.append(ClipAction(id: "pin", title: entry.pinned ? "Unpin Entry" : "Pin Entry", symbol: entry.pinned ? "pin.slash" : "pin",
                                   keyCode: kVK_ANSI_P, mods: [.command, .shift], keyLabel: "⇧⌘P") { [weak self] in
                guard let self else { return }
                self.clipboard.togglePin(entry)
                self.toast(entry.pinned ? "Unpinned" : "Pinned")
            })
            switch entry.kind {
            case .link:
                list.append(ClipAction(id: "open", title: "Open in Browser", symbol: "safari", keyCode: kVK_ANSI_O, mods: .command, keyLabel: "⌘O") { [weak self] in
                    if let url = URL(string: entry.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                        self?.close()
                        NSWorkspace.shared.open(url)
                    }
                })
            case .file:
                list.append(ClipAction(id: "open", title: entry.fileURLs.count == 1 ? "Open" : "Open Files", symbol: "arrow.up.forward.app", keyCode: kVK_ANSI_O, mods: .command, keyLabel: "⌘O") { [weak self] in
                    self?.close()
                    entry.fileURLs.forEach { NSWorkspace.shared.open($0) }
                })
                list.append(ClipAction(id: "finder", title: "Show in Finder", symbol: "folder", keyCode: kVK_ANSI_F, mods: [.command, .shift], keyLabel: "⇧⌘F") { [weak self] in
                    self?.close()
                    NSWorkspace.shared.activateFileViewerSelecting(entry.fileURLs)
                })
            case .image:
                list.append(ClipAction(id: "open", title: "Open in Preview", symbol: "photo", keyCode: kVK_ANSI_O, mods: .command, keyLabel: "⌘O") { [weak self] in
                    guard let data = entry.imageData else { return }
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("Clipboard Image \(entry.id.uuidString.prefix(6)).png")
                    try? data.write(to: url, options: .atomic)
                    self?.close()
                    NSWorkspace.shared.open(url)
                })
                list.append(ClipAction(id: "ocr", title: "Copy Text from Image", symbol: "text.viewfinder", keyCode: kVK_ANSI_C, mods: [.command, .shift], keyLabel: "⇧⌘C") { [weak self] in
                    guard let self else { return }
                    self.clipboard.recognizeText(entry) { [weak self] text in
                        guard let self else { return }
                        guard let text else {
                            self.toast("No text found in this image")
                            return
                        }
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        self.toast("Copied the text from the image")
                    }
                })
            case .color:
                if let color = ClipboardColor(entry.text) {
                    list.append(ClipAction(id: "rgb", title: "Copy as RGB", symbol: "paintpalette", keyCode: kVK_ANSI_C, mods: [.command, .shift], keyLabel: "⇧⌘C") { [weak self] in
                        self?.copyString(color.rgb)
                    })
                    list.append(ClipAction(id: "hex", title: "Copy as HEX", symbol: "number", keyCode: kVK_ANSI_C, mods: [.command, .option], keyLabel: "⌥⌘C") { [weak self] in
                        self?.copyString(color.hex)
                    })
                    list.append(ClipAction(id: "hsl", title: "Copy as HSL", symbol: "circle.lefthalf.filled", keyLabel: "") { [weak self] in
                        self?.copyString(color.hsl)
                    })
                }
            case .text:
                break
            }
            list.append(ClipAction(id: "delete", title: "Delete Entry", symbol: "trash", keyCode: kVK_ANSI_X, mods: .control, keyLabel: "⌃X", destructive: true) { [weak self] in
                self?.clipboard.remove(entry)
            })
            if let source = entry.sourceApp {
                list.append(ClipAction(id: "deleteApp", title: "Delete All from \(source)", symbol: "trash", keyLabel: "", destructive: true) { [weak self] in
                    self?.confirm("deleteApp", "Press again to delete everything copied from \(source)") { [weak self] in
                        self?.clipboard.clear(fromApp: source)
                    }
                })
            }
        }
        if !clipboard.entries.isEmpty {
            list.append(ClipAction(id: "deleteAll", title: "Delete All Entries", symbol: "trash.slash", keyCode: kVK_ANSI_X, mods: [.control, .shift], keyLabel: "⌃⇧X", destructive: true) { [weak self] in
                self?.confirm("deleteAll", "Press again to delete everything but pinned items") { [weak self] in
                    self?.clipboard.clear()
                }
            })
        }
        list.append(ClipAction(id: "shortcut", title: "Change Shortcut", symbol: "keyboard", keyLabel: Prefs.clipboardHotKey.title) { [weak self] in
            self?.startRecording()
        })
        list.append(ClipAction(id: "settings", title: "Clipboard Settings", symbol: "gearshape", keyCode: kVK_ANSI_Comma, mods: .command, keyLabel: "⌘,") { [weak self] in
            self?.close()
            self?.onOpenSettings?()
        })
        return list
    }

    private func paste(_ entry: ClipboardHistory.Entry, plain: Bool) {
        close()
        ClipboardPaster.paste(entry, plain: plain, clipboard: clipboard, target: target, close: {})
    }

    private func copyString(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        close()
    }

    private func toast(_ text: String) {
        state.toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.state.toast == text { self?.state.toast = nil }
        }
    }

    /// Bulk deletes ask for a second press, like Raycast's confirmation.
    private func confirm(_ id: String, _ message: String, _ run: @escaping () -> Void) {
        if state.confirmID == id, Date() < state.confirmUntil {
            state.confirmID = nil
            state.overlay = .none
            run()
            toast("Deleted")
        } else {
            state.confirmID = id
            state.confirmUntil = Date().addingTimeInterval(4)
            toast(message)
        }
    }

    // MARK: Changing the shortcut

    private func startRecording() {
        state.overlay = .recorder
        NotificationCenter.default.post(name: HotKeySpec.recording, object: true)
    }

    private func stopRecording() {
        guard state.overlay == .recorder else { return }
        state.overlay = .none
        NotificationCenter.default.post(name: HotKeySpec.recording, object: false)
    }

    private func record(_ event: NSEvent) {
        guard let spec = HotKeySpec(event: event) else {
            NSSound.beep()
            return
        }
        if spec == HotKeySpec(keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(controlKey | optionKey)) {
            toast("⌃⌥N already opens the notch")
            NSSound.beep()
            return
        }
        UserDefaults.standard.set(spec.stored, forKey: Prefs.Extra.clipboardHotKey)
        stopRecording()
        toast("\(spec.title) now opens Clipboard History")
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
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        var code = Int(event.keyCode)
        if code == kVK_ANSI_KeypadEnter { code = kVK_Return }
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        switch state.overlay {
        case .recorder:
            if code == kVK_Escape { stopRecording() } else { record(event) }
            return true

        case .actions:
            let list = state.filteredActions(actions(for: state.selectedEntry(in: clipboard)))
            if code == kVK_Escape { state.overlay = .none; return true }
            if code == kVK_DownArrow { state.menuIndex = min(state.menuIndex + 1, max(list.count - 1, 0)); return true }
            if code == kVK_UpArrow { state.menuIndex = max(state.menuIndex - 1, 0); return true }
            if code == kVK_Return, flags.isEmpty {
                if list.indices.contains(state.menuIndex) { run(list[state.menuIndex]) }
                return true
            }
            if flags == .command, chars == "k" { state.overlay = .none; return true }
            if let action = list.first(where: { $0.matches(code: code, flags: flags) }) {
                run(action)
                return true
            }
            return false

        case .types:
            let kinds = ClipboardPanelState.kindChoices
            if code == kVK_Escape { state.overlay = .none; return true }
            if code == kVK_DownArrow { state.menuIndex = min(state.menuIndex + 1, kinds.count - 1); return true }
            if code == kVK_UpArrow { state.menuIndex = max(state.menuIndex - 1, 0); return true }
            if code == kVK_Return {
                state.kind = kinds[state.menuIndex]
                state.overlay = .none
                return true
            }
            if flags == .command, chars == "p" { state.overlay = .none; return true }
            return false

        case .none:
            break
        }

        switch code {
        case kVK_Escape:
            if !state.query.isEmpty { state.query = "" } else { close() }
            return true
        case kVK_DownArrow:
            state.move(1); return true
        case kVK_UpArrow:
            state.move(-1); return true
        case kVK_Tab:
            state.cycleKind(flags.contains(.shift) ? -1 : 1); return true
        default:
            break
        }
        if flags == .command {
            if chars == "k" { state.openActions(); return true }
            if chars == "p" { state.openTypes(); return true }
            if chars == "w" { close(); return true }
            if let n = Int(chars), (1...9).contains(n) {
                let list = state.filtered(clipboard)
                if list.indices.contains(n - 1) { paste(list[n - 1], plain: false) }
                return true
            }
        }
        if let action = actions(for: state.selectedEntry(in: clipboard)).first(where: { $0.matches(code: code, flags: flags) }) {
            run(action)
            return true
        }
        // A click in the preview takes the keyboard from the search field. Typing filters all the same.
        if flags.subtracting(.shift).isEmpty, let typed = event.characters?.unicodeScalars.first, typed.value >= 0x20, !(0x7F...0x9F).contains(typed.value),
           !(0xF700...0xF8FF).contains(typed.value), !isSearching {
            state.focusRequest += 1
            type(event, tries: 8)
            return true
        }
        return false
    }

    private var isSearching: Bool { (panel?.firstResponder as? NSTextView)?.isEditable == true }

    /// Once the search field has the keyboard, which takes a moment.
    private func type(_ event: NSEvent, tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isShown else { return }
                guard self.isSearching, let field = self.panel?.firstResponder as? NSTextView else {
                    if tries > 0 { self.type(event, tries: tries - 1) }
                    return
                }
                field.moveToEndOfDocument(nil)
                field.interpretKeyEvents([event])
            }
        }
    }

    private func run(_ action: ClipAction) {
        if !ClipAction.keepsMenuOpen.contains(action.id) { state.overlay = .none }
        action.run()
    }
}

/// One thing in the Actions menu, with the shortcut that runs it straight from the list.
struct ClipAction: Identifiable {
    let id: String
    let title: String
    let symbol: String
    var keyCode: Int? = nil
    var mods: NSEvent.ModifierFlags = []
    var keyLabel: String
    var destructive = false
    let run: () -> Void

    /// Actions that ask for a second press or open something of their own.
    static let keepsMenuOpen: Set<String> = ["deleteAll", "deleteApp", "shortcut"]

    func matches(code: Int, flags: NSEvent.ModifierFlags) -> Bool {
        keyCode == code && flags == mods
    }
}

final class ClipboardFloatingPanel: NSPanel {
    init(contentRect: NSRect) {
        // No title bar, not even a hidden one: macOS keeps its height free at the top, which pushed
        // everything in the window down and left an empty strip above the search field.
        super.init(contentRect: contentRect, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        // Dragging works from the bars at the top and bottom (see `WindowDragArea`). If the whole window
        // could be dragged, a click that moves a pixel or two would drag it instead of pasting.
        isMovableByWindowBackground = false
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

/// What the panel is showing: the filter, the type, the selected row and any open menu.
@MainActor
final class ClipboardPanelState: ObservableObject {
    enum Overlay { case none, actions, types, recorder }

    static let kindChoices: [ClipboardHistory.Kind?] = [nil] + ClipboardHistory.Kind.allCases.map { Optional($0) }

    @Published var query = "" { didSet { if query != oldValue { selected = 0; revealRequest += 1 } } }
    @Published var kind: ClipboardHistory.Kind? { didSet { selected = 0; revealRequest += 1 } }
    @Published var selected = 0 { didSet { selectedID = shown.indices.contains(selected) ? shown[selected].id : nil } }
    /// The item that is selected, wherever it moves to.
    private var selectedID: UUID?
    private var shown: [ClipboardHistory.Entry] = []
    /// Bumped when the selected row should be scrolled into view: after the arrow keys or a new filter,
    /// not when the pointer picks a row that is already under it.
    @Published var revealRequest = 0
    @Published var focusRequest = 0
    @Published var overlay: Overlay = .none
    @Published var menuIndex = 0
    @Published var actionQuery = "" { didSet { menuIndex = 0 } }
    @Published var toast: String?
    /// The app Return pastes into: the one in front when the window opened.
    @Published var targetApp: String?
    /// Whether GoldenNotch may press Command-V for you. Without it, items are only copied.
    @Published var canPaste = true
    var confirmID: String?
    var confirmUntil = Date.distantPast
    let filter = ClipFilter()
    /// Where the pointer was when the window opened or a key moved the selection. Until it moves away
    /// from there, the row that happens to be under it doesn't take the selection.
    private var restingPointer: CGPoint?
    private var pointing: DispatchWorkItem?

    func reset() {
        query = ""
        kind = nil
        selected = 0
        overlay = .none
        toast = nil
        confirmID = nil
        restPointer()
    }

    private func restPointer() {
        pointing?.cancel()
        restingPointer = NSEvent.mouseLocation
    }

    /// The pointer is over a row. It's selected, so its preview shows, once the pointer pauses there.
    func point(at index: Int, pointer: CGPoint = NSEvent.mouseLocation) {
        guard overlay == .none else { return }
        if let rest = restingPointer {
            guard Self.hasMoved(from: rest, to: pointer) else { return }
            restingPointer = nil
        }
        pointing?.cancel()
        guard index != selected else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.selected = index }
        }
        pointing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: work)
    }

    /// A couple of points is a hand resting on the mouse, not someone pointing at a row.
    nonisolated static func hasMoved(from a: CGPoint, to b: CGPoint) -> Bool {
        abs(a.x - b.x) > 3 || abs(a.y - b.y) > 3
    }

    /// What a click on a row does: paste, or with Shift paste as plain text, or with Command only copy.
    nonisolated static func clickAction(_ flags: NSEvent.ModifierFlags) -> String {
        if flags.contains(.command) { return "copy" }
        return flags.contains(.shift) ? "plain" : "paste"
    }

    func filtered(_ clipboard: ClipboardHistory) -> [ClipboardHistory.Entry] {
        shown = filter.list(clipboard, query: query, kind: kind)
        return shown
    }

    /// Something was copied or deleted: the same item stays selected, unless that is the newest one.
    func historyChanged(_ clipboard: ClipboardHistory) {
        guard selected > 0, let id = selectedID, let index = filtered(clipboard).firstIndex(where: { $0.id == id }), index != selected else { return }
        selected = index
    }

    // MARK: Days

    struct ListItem: Identifiable {
        let index: Int
        let entry: ClipboardHistory.Entry
        var id: UUID { entry.id }
    }

    struct ListSection: Identifiable {
        let id: String
        let title: String
        var items: [ListItem]
        let isFirst: Bool
    }

    private var known: (version: Int, day: Date, sections: [ListSection])?

    /// Pinned, Today, Yesterday, This Week, This Month, Older; one list of results while filtering.
    func sections(_ clipboard: ClipboardHistory, now: Date = Date()) -> [ListSection] {
        let list = filtered(clipboard), today = Calendar.current.startOfDay(for: now)
        if let known, known.version == filter.version, known.day == today { return known.sections }
        let sections = Self.sections(of: list, isSearch: !query.trimmingCharacters(in: .whitespaces).isEmpty, now: now)
        known = (filter.version, today, sections)
        return sections
    }

    nonisolated static func sections(of list: [ClipboardHistory.Entry], isSearch: Bool, now: Date) -> [ListSection] {
        if isSearch {
            let title = list.count == 1 ? "1 Result" : "\(list.count) Results"
            return [ListSection(id: "results", title: title, items: list.enumerated().map { ListItem(index: $0.offset, entry: $0.element) }, isFirst: true)]
        }
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now, yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        func title(_ entry: ClipboardHistory.Entry) -> String {
            if entry.pinned { return "Pinned" }
            if entry.date >= today, entry.date < tomorrow { return "Today" }
            if entry.date >= yesterday, entry.date < today { return "Yesterday" }
            let days = now.timeIntervalSince(entry.date) / 86400
            if days < 7 { return "This Week" }
            if days < 31 { return "This Month" }
            return "Older"
        }
        var result: [ListSection] = []
        for (index, entry) in list.enumerated() {
            let name = title(entry)
            if result.last?.title == name {
                result[result.count - 1].items.append(ListItem(index: index, entry: entry))
            } else {
                result.append(ListSection(id: "\(name)-\(index)", title: name, items: [ListItem(index: index, entry: entry)], isFirst: result.isEmpty))
            }
        }
        return result
    }

    func filteredActions(_ all: [ClipAction]) -> [ClipAction] {
        let needle = actionQuery.trimmingCharacters(in: .whitespaces).lowercased()
        return needle.isEmpty ? all : all.filter { $0.title.lowercased().contains(needle) }
    }

    func selectedEntry(in clipboard: ClipboardHistory) -> ClipboardHistory.Entry? {
        let list = filtered(clipboard)
        return list.indices.contains(selected) ? list[selected] : list.first
    }

    func move(_ delta: Int) {
        restPointer()
        selected = max(0, min(max(shown.count - 1, 0), selected + delta))
        revealRequest += 1
    }

    func cycleKind(_ delta: Int) {
        let all = Self.kindChoices
        let index = all.firstIndex(where: { $0 == kind }) ?? 0
        kind = all[(index + delta + all.count) % all.count]
    }

    func openActions() {
        actionQuery = ""
        menuIndex = 0
        overlay = .actions
    }

    func openTypes() {
        menuIndex = Self.kindChoices.firstIndex(where: { $0 == kind }) ?? 0
        overlay = .types
    }
}

// MARK: The window's view

struct ClipboardPanelView: View {
    @ObservedObject var clipboard: ClipboardHistory
    @ObservedObject var state: ClipboardPanelState
    var actions: (ClipboardHistory.Entry?) -> [ClipAction]
    var selectKind: (ClipboardHistory.Kind?) -> Void
    var startRecording: () -> Void
    var stopRecording: () -> Void
    var allowPasting: () -> Void = {}
    var close: () -> Void
    @AppStorage(Prefs.Key.clipboardEnabled) private var enabled = false
    @AppStorage(Prefs.Extra.clipboardHotKey) private var hotKey = HotKeySpec.clipboardDefault.stored
    @FocusState private var focus: PanelField?

    var body: some View {
        let list = state.filtered(clipboard)
        let current = list.indices.contains(state.selected) ? list[state.selected] : list.first
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                header
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                content(list: list, current: current)
                if !state.canPaste { accessBar }
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                footer(current: current)
            }

            if state.overlay == .actions {
                ActionsMenu(state: state, actions: state.filteredActions(actions(current)), focus: $focus) { action in
                    if !ClipAction.keepsMenuOpen.contains(action.id) { state.overlay = .none }
                    action.run()
                }
                .padding(.trailing, 10)
                .padding(.bottom, 54)
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .bottomTrailing)))
            }

            if state.overlay == .types {
                TypesMenu(state: state, choose: selectKind)
                    .padding(.trailing, 14)
                    .padding(.top, 54)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .transition(.opacity)
            }

            if let toast = state.toast {
                Text(toast)
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(.regularMaterial))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
                    .padding(.bottom, 60)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            if state.overlay == .recorder {
                ShortcutRecorderCard(current: HotKeySpec(stored: hotKey) ?? .clipboardDefault,
                                     reset: {
                                         hotKey = HotKeySpec.clipboardDefault.stored
                                         stopRecording()
                                     },
                                     cancel: stopRecording)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.35))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: state.overlay)
        .animation(.easeOut(duration: 0.15), value: state.toast)
        .onAppear { focus = .search }
        .onChange(of: state.focusRequest) { _ in focus = .search }
        .onChange(of: clipboard.version) { _ in state.historyChanged(clipboard) }
        .onChange(of: state.overlay) { overlay in
            focus = overlay == .actions ? .actions : .search
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: close) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Close (esc)")

            TextField("Type to filter entries...", text: $state.query)
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .focused($focus, equals: .search)

            Button {
                if state.overlay == .types { state.overlay = .none } else { state.openTypes() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: state.kind?.symbol ?? "line.3.horizontal")
                        .font(.system(size: 13, weight: .medium))
                    Text(state.kind?.title ?? "All Types")
                        .font(.system(size: 14))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(state.overlay == .types ? 0.1 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Filter by type (⌘P)")
        }
        .padding(.horizontal, 12)
        .frame(height: 60)
        .background(WindowDragArea())
    }

    /// Shown until GoldenNotch may press Command-V: a click would only copy, which looks like a broken paste.
    private var accessBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.tap").font(.system(size: 13, weight: .medium)).foregroundStyle(.orange)
            Text("Clicking an item only copies it for now. Allow Accessibility and one click pastes it.")
                .font(.system(size: 12.5))
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("Allow…", action: allowPasting).controlSize(.small)
        }
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(Color.orange.opacity(0.1))
    }

    // MARK: List and preview

    @ViewBuilder
    private func content(list: [ClipboardHistory.Entry], current: ClipboardHistory.Entry?) -> some View {
        if !enabled {
            VStack(spacing: 10) {
                Image(systemName: "doc.on.clipboard").font(.system(size: 30)).foregroundStyle(.secondary)
                Text("Clipboard history is off").font(.system(size: 15, weight: .semibold))
                Text("Turn it on to keep the text, links, images and files you copy, saved on this Mac only.")
                    .foregroundStyle(.secondary)
                Button("Turn On") { enabled = true }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if list.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: clipboard.entries.isEmpty ? "doc.on.clipboard" : "magnifyingglass")
                    .font(.system(size: 28)).foregroundStyle(.tertiary)
                Text(clipboard.entries.isEmpty ? "Copy something and it shows up here." : "No matching entries")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(state.sections(clipboard)) { section in
                                Text(section.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 10)
                                    .padding(.top, section.isFirst ? 4 : 14)
                                    .padding(.bottom, 4)
                                ForEach(section.items) { item in
                                    // A button, so one click pastes even if the pointer drifts a little
                                    // between pressing and letting go.
                                    Button { click(item) } label: {
                                        PanelRow(entry: item.entry, selected: item.index == state.selected).equatable()
                                    }
                                    .buttonStyle(PanelRowStyle())
                                    .id(item.entry.id)
                                    .onContinuousHover { phase in
                                        if case .active = phase { state.point(at: item.index) }
                                    }
                                    .contextMenu { RowMenu(entry: item.entry, run: { id in perform(id, item.entry) }) }
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: state.revealRequest) { _ in
                        if list.indices.contains(state.selected) { proxy.scrollTo(list[state.selected].id) }
                    }
                }
                .frame(width: 300)
                Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1)
                if let current {
                    PanelDetail(entry: current)
                        .id(current.id)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onAppear {
                            if current.kind == .image, current.imageText == nil, !SnapshotMode.isActive { clipboard.recognizeText(current) }
                        }
                }
            }
        }
    }

    private func click(_ item: ClipboardPanelState.ListItem) {
        state.selected = item.index
        var action = ClipboardPanelState.clickAction(NSEvent.modifierFlags)
        if action == "plain", item.entry.kind == .image { action = "paste" }
        perform(action, item.entry)
    }

    /// Runs one action by id, building the list only when it's needed.
    private func perform(_ id: String, _ entry: ClipboardHistory.Entry) {
        actions(entry).first { $0.id == id }?.run()
    }

    // MARK: Bottom bar

    private func footer(current: ClipboardHistory.Entry?) -> some View {
        HStack(spacing: 8) {
            Button(action: startRecording) {
                HStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 20, height: 20)
                    Text("Clipboard History")
                        .font(.system(size: 13, weight: .medium))
                    Keycaps(label: (HotKeySpec(stored: hotKey) ?? .clipboardDefault).title)
                }
                .padding(.leading, 8)
                .padding(.trailing, 6)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("The shortcut that opens Clipboard History. Click to change it.")

            Spacer()

            HStack(spacing: 10) {
                if let current {
                    Button {
                        actions(current).first?.run()
                    } label: {
                        HStack(spacing: 7) {
                            Text(!state.canPaste ? "Copy" : state.targetApp.map { "Paste to \($0)" } ?? "Paste")
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                            Keycaps(label: "↩")
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Rectangle().fill(Color.primary.opacity(0.15)).frame(width: 1, height: 16)
                }
                Button {
                    if state.overlay == .actions { state.overlay = .none } else { state.openActions() }
                } label: {
                    HStack(spacing: 7) {
                        Text("Actions")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                        Keycaps(label: "⌘K")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        }
        .padding(.horizontal, 10)
        .frame(height: 50)
        .background(WindowDragArea())
    }
}

/// Empty parts of the bars at the top and bottom drag the window.
private struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Rows dim slightly while pressed, so a click is felt before the window closes.
private struct PanelRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

enum PanelField: Hashable { case search, actions }

/// Keys drawn as small caps, one per symbol: "⌘K" becomes ⌘ and K.
struct Keycaps: View {
    let label: String

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(Self.split(label).enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, key.count > 1 ? 5 : 0)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
            }
        }
    }

    static func split(_ label: String) -> [String] {
        var keys: [String] = []
        var rest = ""
        for char in label {
            if "⌃⌥⇧⌘".contains(char) { keys.append(String(char)) } else { rest.append(char) }
        }
        if !rest.isEmpty { keys.append(rest) }
        return keys
    }
}

private struct PanelRow: View, Equatable {
    let entry: ClipboardHistory.Entry
    let selected: Bool

    static func == (a: PanelRow, b: PanelRow) -> Bool {
        a.selected == b.selected && a.entry == b.entry
    }

    var body: some View {
        HStack(spacing: 11) {
            ClipEntryIcon(entry: entry, size: 22)
            Text(entry.preview)
                .lineLimit(1)
                .truncationMode(.tail)
                .font(.system(size: 14))
            Spacer(minLength: 4)
            if entry.pinned {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? Color.primary.opacity(0.11) : Color.clear))
        .contentShape(Rectangle())
    }
}

/// The small picture for an item: a thumbnail, the file's icon, a color swatch, or a symbol.
struct ClipEntryIcon: View {
    let entry: ClipboardHistory.Entry
    let size: CGFloat

    var body: some View {
        Group {
            switch entry.kind {
            case .image:
                ClipPicture(entry: entry, size: .thumbnail)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            case .file:
                if let first = entry.firstPaths(1).first {
                    Image(nsImage: ClipImageCache.icon(first)).resizable().frame(width: size, height: size)
                }
            case .color:
                Circle()
                    .fill(Color(nsColor: ClipboardColor(entry.text)?.nsColor ?? .gray))
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 0.5))
                    .frame(width: size * 0.72, height: size * 0.72)
            case .link:
                Image(systemName: "link").font(.system(size: size * 0.66, weight: .medium))
            case .text:
                Image(systemName: entry.isSecret ? "key" : "doc").font(.system(size: size * 0.7))
            }
        }
        .foregroundStyle(Color.primary.opacity(0.85))
        .frame(width: size, height: size)
    }
}

private struct PanelDetail: View {
    let entry: ClipboardHistory.Entry
    /// A masked API key shows its text only after you click Show.
    @State private var revealed = false
    @State private var counts: ClipCounts?
    @State private var bytes: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 2) {
                Text("Information")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)
                ForEach(Array(info.enumerated()), id: \.offset) { index, row in
                    HStack(spacing: 8) {
                        Text(row.label).foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                        if let icon = row.icon {
                            Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                        }
                        Text(row.value).lineLimit(1).truncationMode(.middle)
                    }
                    .font(.system(size: 13))
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(index.isMultiple(of: 2) ? Color.primary.opacity(0.05) : Color.clear))
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 10)
            .padding(.bottom, 10)
        }
        .task {
            let text = entry.text
            if entry.kind == .file { bytes = await Task.detached(priority: .userInitiated) { Self.bytes(of: text) }.value }
            guard entry.kind == .text || entry.kind == .link, text.utf8.count >= 4_000 else { return }
            counts = await Task.detached(priority: .userInitiated) { ClipCounts(text) }.value
        }
    }

    @ViewBuilder
    private var preview: some View {
        switch entry.kind {
        case .image:
            ClipPicture(entry: entry, size: .preview)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)
        case .file:
            ScrollView {
                let paths = entry.firstPaths(100), more = entry.fileCount - paths.count
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(paths.enumerated()), id: \.offset) { _, path in
                        HStack(spacing: 10) {
                            Image(nsImage: ClipImageCache.icon(path)).resizable()
                                .frame(width: paths.count == 1 ? 56 : 32, height: paths.count == 1 ? 56 : 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text((path as NSString).lastPathComponent).font(.system(size: 14, weight: .medium))
                                Text(((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                        }
                    }
                    if more > 0 { Text("and \(more) more").font(.system(size: 12)).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        case .color:
            if let color = ClipboardColor(entry.text) {
                VStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(nsColor: color.nsColor))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
                        .frame(height: 150)
                    Text(entry.text.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.system(size: 15, weight: .medium, design: .monospaced))
                }
                .padding(16)
            }
        default:
            if entry.isSecret && !revealed {
                VStack(alignment: .leading, spacing: 12) {
                    Text(entry.preview)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Button {
                        revealed = true
                    } label: {
                        Label("Show", systemImage: "eye")
                    }
                    Text("Paste and copy use the real key. It's kept in your Keychain, not the history file.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            } else if SnapshotMode.isActive {
                ScrollView {
                    Text(entry.text.prefix(2_000))
                        .font(.system(size: 13, design: .monospaced))
                        .lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            } else {
                ClipTextView(text: entry.text)
            }
        }
    }

    nonisolated private static func bytes(of paths: String) -> Int64 {
        paths.split(separator: "\n").reduce(0) { $0 + (((try? FileManager.default.attributesOfItem(atPath: String($1)))?[.size] as? Int64) ?? 0) }
    }

    private struct Row {
        let label: String
        let value: String
        var icon: NSImage? = nil
    }

    private var info: [Row] {
        var rows: [Row] = []
        if let app = entry.sourceApp {
            rows.append(Row(label: "Source", value: app, icon: Self.icon(bundle: entry.sourceBundle)))
        }
        switch entry.kind {
        case .text, .link:
            rows.append(Row(label: "Type", value: entry.isSecret ? "API key or token" : entry.kind.singular))
            if entry.kind == .link, let host = URL(string: entry.text.trimmingCharacters(in: .whitespacesAndNewlines))?.host {
                rows.append(Row(label: "Site", value: host))
            }
            // Counting a very long text takes a moment, so it's done on the side.
            let counts = entry.text.utf8.count < 4_000 || SnapshotMode.isActive ? ClipCounts(entry.text) : counts
            rows.append(Row(label: "Characters", value: counts?.characters.formatted() ?? "…"))
            rows.append(Row(label: "Words", value: counts?.words.formatted() ?? "…"))
        case .image:
            rows.append(Row(label: "Type", value: "Image"))
            if let data = entry.imageData {
                if let size = ClipImageCache.pixelSize(entry) {
                    rows.append(Row(label: "Dimensions", value: "\(size.width)×\(size.height)"))
                }
                rows.append(Row(label: "Image size", value: ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)))
            }
            if let text = entry.imageText, !text.isEmpty {
                rows.append(Row(label: "Text in image", value: "\(text.split(whereSeparator: { $0.isWhitespace }).count) words"))
            }
        case .file:
            let count = entry.fileCount
            rows.append(Row(label: "Type", value: count == 1 ? "File" : "\(count) Files"))
            // Asked of the disk, which may be slow or far away, so on the side too.
            if let bytes = bytes ?? (SnapshotMode.isActive ? Self.bytes(of: entry.text) : nil), bytes > 0 {
                rows.append(Row(label: "Size", value: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)))
            }
        case .color:
            rows.append(Row(label: "Type", value: "Color"))
            if let color = ClipboardColor(entry.text) {
                rows.append(Row(label: "HEX", value: color.hex))
                rows.append(Row(label: "RGB", value: color.rgb))
            }
        }
        if entry.copies > 1 {
            rows.append(Row(label: "Times copied", value: "\(entry.copies)"))
        }
        if entry.date > .distantPast {
            rows.append(Row(label: entry.copies > 1 ? "Last copied" : "Copied", value: Self.dates.string(from: entry.date)))
        }
        if entry.copies > 1, let first = entry.firstDate {
            rows.append(Row(label: "First copied", value: Self.dates.string(from: first)))
        }
        return rows
    }

    private static let dates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private static func icon(bundle: String?) -> NSImage? { bundle.flatMap(ClipImageCache.icon(bundle:)) }
}

/// How long a text is.
struct ClipCounts: Equatable, Sendable {
    let characters: Int
    let words: Int

    init(_ text: String) {
        characters = text.count
        words = text.split { $0.isWhitespace || $0.isNewline }.count
    }
}

/// A copied text of any length: only the part on screen is laid out, so a whole book opens as fast as a line.
struct ClipTextView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.layoutManager?.allowsNonContiguousLayout = true
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 11, height: 16)
        let spacing = NSMutableParagraphStyle()
        spacing.lineSpacing = 3
        view.textStorage?.setAttributedString(NSAttributedString(string: Self.shown(text), attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), .foregroundColor: NSColor.labelColor, .paragraphStyle: spacing,
        ]))
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {}

    /// All of it, unless it's one endless line: a line has to be laid out whole.
    static func shown(_ text: String) -> String {
        guard text.utf8.count > 12_000 else { return text }
        var line = 0, longest = 0
        for byte in text.utf8 {
            line = byte == 10 ? 0 : line + 1
            longest = max(longest, line)
        }
        return longest > 10_000 ? String(text.prefix(12_000)) + "…" : text
    }
}

/// A picture from the history. Unpacking a screenshot takes a good part of a tenth of a second, so it happens in
/// the background: a quiet stand-in until then, never a wait.
struct ClipPicture: View {
    let entry: ClipboardHistory.Entry
    let size: ClipImageCache.Size
    @State private var image: NSImage?

    var body: some View {
        // Rendered screenshots can't wait.
        let ready = image ?? ClipImageCache.ready(entry, size) ?? (SnapshotMode.isActive ? ClipImageCache.unpack(entry, size) : nil)
        Group {
            if let ready, size == .preview {
                Image(nsImage: ready).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else if let ready {
                Image(nsImage: ready).resizable().aspectRatio(contentMode: .fill)
            } else if size == .preview, let small = ClipImageCache.ready(entry, .thumbnail) {
                Image(nsImage: small).resizable().aspectRatio(contentMode: .fit)
                    .blur(radius: 6)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: size == .preview ? 8 : 4, style: .continuous).fill(Color.primary.opacity(0.07))
            }
        }
        .task(id: entry.id) {
            // Held here as well: the cache may be emptied when memory runs short.
            if let ready { image = ready } else { image = await ClipImageCache.load(entry, size).image }
        }
    }
}

// MARK: Menus

private struct ActionsMenu: View {
    @ObservedObject var state: ClipboardPanelState
    let actions: [ClipAction]
    var focus: FocusState<PanelField?>.Binding
    let run: (ClipAction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 1) {
                        if actions.isEmpty {
                            Text("No matching actions").foregroundStyle(.secondary).font(.system(size: 13)).padding(14)
                        }
                        ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                            if index > 0, action.destructive, !actions[index - 1].destructive {
                                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1).padding(.vertical, 4)
                            }
                            MenuRow(symbol: action.symbol, title: action.title, keys: action.keyLabel,
                                    highlighted: index == state.menuIndex, destructive: action.destructive,
                                    confirming: state.confirmID == action.id && Date() < state.confirmUntil)
                                .id(action.id)
                                .onTapGesture { run(action) }
                                .onHover { if $0 { state.menuIndex = index } }
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 300)
                .onChange(of: state.menuIndex) { value in
                    if actions.indices.contains(value) { proxy.scrollTo(actions[value].id) }
                }
            }
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
            TextField("Search for actions...", text: $state.actionQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .focused(focus, equals: .actions)
                .padding(.horizontal, 12)
                .frame(height: 38)
        }
        .frame(width: 330)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
    }
}

private struct TypesMenu: View {
    @ObservedObject var state: ClipboardPanelState
    let choose: (ClipboardHistory.Kind?) -> Void

    var body: some View {
        VStack(spacing: 1) {
            ForEach(Array(ClipboardPanelState.kindChoices.enumerated()), id: \.offset) { index, kind in
                MenuRow(symbol: kind?.symbol ?? "line.3.horizontal", title: kind?.title ?? "All Types",
                        keys: state.kind == kind ? "✓" : "", highlighted: index == state.menuIndex)
                    .onTapGesture { choose(kind) }
                    .onHover { if $0 { state.menuIndex = index } }
            }
        }
        .padding(6)
        .frame(width: 200)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
    }
}

private struct MenuRow: View {
    let symbol: String
    let title: String
    let keys: String
    let highlighted: Bool
    var destructive = false
    var confirming = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .frame(width: 18)
                .foregroundStyle(destructive ? Color.red : Color.primary.opacity(0.8))
            Text(confirming ? "Press again to confirm" : title)
                .font(.system(size: 13.5))
                .foregroundStyle(destructive ? Color.red : Color.primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if keys == "✓" {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            } else if !keys.isEmpty {
                Keycaps(label: keys)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(highlighted ? Color.primary.opacity(0.11) : Color.clear))
        .contentShape(Rectangle())
    }
}

/// Shown over the window while you press a new shortcut for opening Clipboard History.
private struct ShortcutRecorderCard: View {
    let current: HotKeySpec
    let reset: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "keyboard").font(.system(size: 26)).foregroundStyle(.secondary)
            Text("Press a new shortcut")
                .font(.system(size: 16, weight: .semibold))
            Text("It opens Clipboard History from any app. Use Control, Option or Command with a key. Esc cancels.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            HStack(spacing: 6) {
                Text("Now:").font(.system(size: 12.5)).foregroundStyle(.secondary)
                Keycaps(label: current.title)
            }
            HStack(spacing: 10) {
                Button("Cancel", action: cancel)
                if current != .clipboardDefault {
                    Button("Reset to \(HotKeySpec.clipboardDefault.title)", action: reset)
                }
            }
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.4), radius: 24, y: 10)
    }
}

// MARK: Rendered screenshots

extension ClipboardPanelController {
    /// The window's contents with sample state, for `--render-snapshots`.
    func snapshotView(target: String, selected: Int, actions: Bool = false) -> some View {
        state.reset()
        state.targetApp = target
        state.selected = selected
        if actions { state.openActions() }
        return ClipboardPanelView(clipboard: clipboard, state: state,
                                  actions: { [weak self] entry in self?.actions(for: entry) ?? [] },
                                  selectKind: { _ in }, startRecording: {}, stopRecording: {}, close: {})
            .background(Color(white: 0.11))
            .environment(\.colorScheme, .dark)
    }
}

/// The context menu's few items, built when it opens rather than with every row.
private struct RowMenu: View {
    let entry: ClipboardHistory.Entry
    let run: (String) -> Void

    var body: some View {
        Button("Paste") { run("paste") }
        Button("Copy to Clipboard") { run("copy") }
        if entry.kind != .image { Button("Paste as Plain Text") { run("plain") } }
        Button(entry.pinned ? "Unpin Entry" : "Pin Entry") { run("pin") }
        if entry.kind == .link || entry.kind == .file || entry.kind == .image { Button("Open") { run("open") } }
        if entry.kind == .file { Button("Show in Finder") { run("finder") } }
        if entry.kind == .image { Button("Copy Text from Image") { run("ocr") } }
        Divider()
        Button("Delete Entry") { run("delete") }
    }
}

/// Unpacked pictures and icons for the clipboard, kept so the same PNG isn't unpacked again. Thumbnails are scaled
/// down when first made.
enum ClipImageCache {
    enum Size {
        case thumbnail
        /// At most 1200 pixels across: plenty for a 470-point preview on a Retina screen.
        case preview
        var pixels: Int { self == .thumbnail ? 96 : 1200 }
    }

    private static func cache<Key: AnyObject>(_ limit: Int) -> NSCache<Key, NSImage> {
        let cache = NSCache<Key, NSImage>()
        cache.countLimit = limit
        return cache
    }
    private static let thumbnails: NSCache<NSUUID, NSImage> = cache(600)
    private static let previews: NSCache<NSUUID, NSImage> = cache(12)
    private static let icons: NSCache<NSString, NSImage> = cache(300)
    nonisolated(unsafe) private static var sizes: [UUID: (width: Int, height: Int)] = [:]

    /// One at a time each, so the big ones don't hold up the small ones. A row that has gone by isn't unpacked.
    private actor Unpacker {
        func unpack(_ entry: ClipboardHistory.Entry, _ size: Size) -> Unpacked {
            guard !Task.isCancelled else { return Unpacked(image: nil) }
            return Unpacked(image: ClipImageCache.ready(entry, size) ?? ClipImageCache.unpack(entry, size))
        }
    }
    private static let small = Unpacker()
    private static let large = Unpacker()

    static func ready(_ entry: ClipboardHistory.Entry, _ size: Size) -> NSImage? {
        (size == .thumbnail ? thumbnails : previews).object(forKey: entry.id as NSUUID)
    }

    /// A finished picture, which nothing changes any more, on its way to the main thread.
    struct Unpacked: @unchecked Sendable { let image: NSImage? }

    static func load(_ entry: ClipboardHistory.Entry, _ size: Size) async -> Unpacked {
        await (size == .thumbnail ? small : large).unpack(entry, size)
    }

    static func unpack(_ entry: ClipboardHistory.Entry, _ size: Size) -> NSImage? {
        guard let data = entry.imageData, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: size.pixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        (size == .thumbnail ? thumbnails : previews).setObject(image, forKey: entry.id as NSUUID)
        return image
    }

    static func pixelSize(_ entry: ClipboardHistory.Entry) -> (width: Int, height: Int)? {
        if let size = sizes[entry.id] { return size }
        guard let data = entry.imageData, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        sizes[entry.id] = (width, height)
        return (width, height)
    }

    static func icon(_ path: String) -> NSImage {
        if let image = icons.object(forKey: path as NSString) { return image }
        let image = NSWorkspace.shared.icon(forFile: path)
        icons.setObject(image, forKey: path as NSString)
        return image
    }

    /// An app's icon, by its bundle ID.
    static func icon(bundle: String) -> NSImage? {
        let key = "app " + bundle as NSString
        if let image = icons.object(forKey: key) { return image }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        icons.setObject(image, forKey: key)
        return image
    }
}
