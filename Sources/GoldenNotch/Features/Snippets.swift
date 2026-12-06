import AppKit
import SwiftUI

/// Text snippets: type a short trigger like ";email" anywhere and it becomes the text you saved.
/// Off until you turn it on; needs Accessibility. To spot a trigger GoldenNotch keeps only the last few
/// characters you typed, in memory, never on disk. macOS shows it nothing while a password field is in use.
struct Snippet: Codable, Identifiable, Equatable {
    var id = UUID()
    var trigger: String
    var text: String
}

enum SnippetEngine {
    /// The longest trigger the typed characters end with. Triggers shorter than two characters never fire.
    static func match(typed: String, snippets: [Snippet]) -> Snippet? {
        snippets
            .filter { $0.trigger.count >= 2 && !$0.text.isEmpty && typed.hasSuffix($0.trigger) }
            .max { $0.trigger.count < $1.trigger.count }
    }

    /// Fills in {{date}}, {{time}} and {{clipboard}}.
    static func expand(_ text: String, now: Date = Date(), clipboard: String? = nil, locale: Locale = .current) -> String {
        guard text.contains("{{") else { return text }
        let date = DateFormatter()
        date.locale = locale
        date.dateStyle = .medium
        date.timeStyle = .none
        let time = DateFormatter()
        time.locale = locale
        time.dateStyle = .none
        time.timeStyle = .short
        return text
            .replacingOccurrences(of: "{{date}}", with: date.string(from: now))
            .replacingOccurrences(of: "{{time}}", with: time.string(from: now))
            .replacingOccurrences(of: "{{clipboard}}", with: clipboard ?? "")
    }

    /// What the typed characters become after one more key: appended, or cleared by anything that moves the cursor.
    static func typed(_ soFar: String, adding characters: String?, isCommand: Bool, limit: Int = 40) -> String {
        guard !isCommand, let characters, characters.count == 1, let scalar = characters.unicodeScalars.first else { return "" }
        // Delete takes one back; arrows, Return, Tab, Escape and function keys start over.
        if scalar.value == 0x7F || scalar.value == 0x08 { return String(soFar.dropLast()) }
        if scalar.value < 0x20 || (0xF700...0xF8FF).contains(scalar.value) { return "" }
        return String((soFar + characters).suffix(limit))
    }
}

final class SnippetStore: ObservableObject {
    static let shared = SnippetStore()
    @Published var snippets: [Snippet] = [] { didSet { if loaded { save() } } }
    private var loaded = false

    private var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("GoldenNotch/snippets.json")
    }

    private init() {
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([Snippet].self, from: data) { snippets = saved }
        loaded = true
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(snippets) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// Watches typing for triggers while the feature is on.
@MainActor
final class SnippetService {
    static let shared = SnippetService()
    private var keyMonitor: Any?
    private var mouseMonitor: Any?
    private var typed = ""
    private var expanding = false

    func update() {
        let wanted = Prefs.snippetsEnabled && AXIsProcessTrusted()
        if wanted, keyMonitor == nil {
            keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let characters = event.characters
                let command = !event.modifierFlags.intersection([.command, .control]).isEmpty
                let ours = event.cgEvent?.getIntegerValueField(.eventSourceUserData) == ComputerInput.marker
                Task { @MainActor in self?.key(characters, command: command, ours: ours) }
            }
            // A click moves the cursor: what was typed before no longer sits in front of it.
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in self?.typed = "" }
            }
            Log.info("snippets", "Watching for triggers")
        } else if !wanted, let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
            keyMonitor = nil
            mouseMonitor = nil
            typed = ""
        }
    }

    private func key(_ characters: String?, command: Bool, ours: Bool) {
        // Our own typing (the expansion itself, or Buddy at the keyboard) never counts.
        guard !ours, !expanding else { return }
        typed = SnippetEngine.typed(typed, adding: characters, isCommand: command)
        guard let snippet = SnippetEngine.match(typed: typed, snippets: SnippetStore.shared.snippets) else { return }
        // Not inside password managers and the other apps the clipboard ignores.
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, Prefs.clipboardIgnoredApps.contains(front) { return }
        typed = ""
        expanding = true
        let text = SnippetEngine.expand(snippet.text, clipboard: NSPasteboard.general.string(forType: .string))
        let erase = snippet.trigger.count
        Task {
            for _ in 0..<erase { await ComputerInput.press(code: 51, flags: []) }
            await ComputerInput.type(text)
            self.expanding = false
        }
    }

    /// From Search: types a snippet into the app in front, or copies it when typing isn't allowed.
    func insert(_ snippet: Snippet) {
        let text = SnippetEngine.expand(snippet.text, clipboard: NSPasteboard.general.string(forType: .string))
        guard AXIsProcessTrusted() else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            QuickTools.note("Snippet copied", symbol: "text.badge.plus")
            return
        }
        expanding = true
        Task {
            await ComputerInput.type(text)
            self.expanding = false
        }
    }
}

/// Settings: turn snippets on and edit the list.
struct SnippetsSection: View {
    @AppStorage(Prefs.Extra.snippetsEnabled) private var enabled = false
    @ObservedObject private var store = SnippetStore.shared
    @AppStorage(Prefs.Extra.quitGuard) private var quitGuard = false
    @AppStorage(Prefs.Extra.typeAhead) private var typeAhead = false
    @AppStorage(Prefs.Extra.graphCalcHotKey) private var calcHotKey = Prefs.graphCalcHotKeyDefault

    var body: some View {
        Section {
            Toggle("Expand text snippets as you type", isOn: $enabled)
            if enabled, !AXIsProcessTrusted() {
                Caption("This needs Accessibility: turn on GoldenNotch in System Settings, Privacy & Security, Accessibility.")
            }
            ForEach($store.snippets) { $snippet in
                HStack(alignment: .top) {
                    TextField("Trigger", text: $snippet.trigger, prompt: Text(";email"))
                        .frame(width: 110)
                    TextField("Text", text: $snippet.text, prompt: Text("What it becomes"), axis: .vertical)
                        .lineLimit(1...4)
                    Button {
                        store.snippets.removeAll { $0.id == snippet.id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .help("Remove this snippet")
                }
                .labelsHidden()
            }
            Button("Add Snippet") { store.snippets.append(Snippet(trigger: "", text: "")) }
            Caption("Type the trigger anywhere and it becomes the text. Start triggers with a mark like ; so they never fire by accident. {{date}}, {{time}} and {{clipboard}} are filled in. Snippets also show in Search. Only the last few characters you type are kept, in memory, to spot a trigger.")
        } header: {
            Text("Text snippets")
        }
        Section {
            HotKeyRow(title: "Shortcut for the graphing calculator", stored: $calcHotKey)
            Toggle("Hold Command-Q to quit an app", isOn: $quitGuard)
            Caption("A quick tap of Command-Q does nothing, so a slip doesn't close an app; hold it for half a second to quit. Needs Accessibility.")
        } header: {
            Text("Keyboard")
        }
        Section {
            Toggle("Suggest the next words as you type", isOn: $typeAhead)
            Caption("When you pause, a grey suggestion appears beside the cursor: Tab takes it, keep typing to ignore it. To make it, the text just before your cursor (up to about 1,500 characters) is sent to Claude with your Buddy key, a small charge each time. Never from password fields or the apps the clipboard ignores; nothing is kept. Needs Accessibility and a Buddy key.")
        } header: {
            Text("Autocomplete")
        }
    }
}
