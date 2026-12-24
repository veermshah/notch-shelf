import AppKit
import Carbon.HIToolbox

/// Simple things said to Buddy that need no AI: "scroll down", "open Safari", "next tab". They happen at
/// once, cost nothing and send nothing. Only a whole sentence that is exactly a command counts;
/// anything more goes to Claude.
enum QuickCommand: Equatable {
    case stop
    case stopListening
    case clearDrawings
    case open(String)
    case type(String)
    case scroll(String, Int)
    case key(String, String)
    case place(WindowSnapper.Layout)
    case media(Media)
    case volume(Volume)

    enum Media: Equatable { case play, pause, next, previous }
    enum Volume: Equatable { case up, down, mute, unmute }

    /// Needs "Let Buddy use the mouse and keyboard" and Accessibility.
    var usesInput: Bool {
        switch self {
        case .type, .scroll, .key, .place: return true
        default: return false
        }
    }

    private static let keys: [String: (press: String, said: String)] = [
        "next tab": ("ctrl+Tab", "Next tab"), "previous tab": ("ctrl+shift+Tab", "Previous tab"), "last tab": ("ctrl+shift+Tab", "Previous tab"),
        "new tab": ("cmd+t", "New tab"), "open a new tab": ("cmd+t", "New tab"), "close tab": ("cmd+w", "Closed the tab"),
        "close this tab": ("cmd+w", "Closed the tab"), "go back": ("cmd+[", "Back"), "go forward": ("cmd+]", "Forward"),
        "reload": ("cmd+r", "Reloaded"), "refresh": ("cmd+r", "Reloaded"), "reload the page": ("cmd+r", "Reloaded"),
        "refresh the page": ("cmd+r", "Reloaded"), "zoom in": ("cmd+=", "Zoomed in"), "zoom out": ("cmd+-", "Zoomed out"),
        "undo": ("cmd+z", "Undone"), "undo that": ("cmd+z", "Undone"), "redo": ("cmd+shift+z", "Redone"),
        "copy": ("cmd+c", "Copied"), "copy that": ("cmd+c", "Copied"), "copy this": ("cmd+c", "Copied"), "paste": ("cmd+v", "Pasted"),
        "select all": ("cmd+a", "Selected everything"), "save": ("cmd+s", "Saved"), "save this": ("cmd+s", "Saved"),
        "new window": ("cmd+n", "New window"), "scroll to the top": ("cmd+Up", "Top"), "scroll to the bottom": ("cmd+Down", "Bottom"),
        "go to the top": ("cmd+Up", "Top"), "go to the bottom": ("cmd+Down", "Bottom"),
        "page down": ("PageDown", "Page down"), "page up": ("PageUp", "Page up"),
    ]

    private static let others: [String: QuickCommand] = [
        "stop": .stop, "stop it": .stop, "stop that": .stop, "cancel": .stop, "cancel that": .stop, "never mind": .stop, "nevermind": .stop,
        "stop listening": .stopListening, "turn off hands free": .stopListening, "go to sleep": .stopListening, "that's all": .stopListening,
        "clear": .clearDrawings, "clear the screen": .clearDrawings, "clear the drawings": .clearDrawings, "clear drawings": .clearDrawings,
        "erase that": .clearDrawings, "erase the drawings": .clearDrawings, "remove the drawings": .clearDrawings,
        "scroll down": .scroll("down", 5), "scroll up": .scroll("up", 5), "scroll down a bit": .scroll("down", 2), "scroll up a bit": .scroll("up", 2),
        "scroll down a little": .scroll("down", 2), "scroll up a little": .scroll("up", 2), "scroll down a lot": .scroll("down", 15),
        "scroll up a lot": .scroll("up", 15), "scroll left": .scroll("left", 5), "scroll right": .scroll("right", 5),
        "left half": .place(.leftHalf), "right half": .place(.rightHalf), "maximize": .place(.maximize), "make it full screen": .place(.maximize),
        "maximize this window": .place(.maximize), "center this window": .place(.center), "center the window": .place(.center),
        "move this to the left": .place(.leftHalf), "move this to the right": .place(.rightHalf),
        "move this window to the left": .place(.leftHalf), "move this window to the right": .place(.rightHalf),
        "play": .media(.play), "play music": .media(.play), "pause": .media(.pause), "pause the music": .media(.pause), "pause music": .media(.pause),
        "next song": .media(.next), "skip": .media(.next), "skip this song": .media(.next), "previous song": .media(.previous),
        "volume up": .volume(.up), "turn it up": .volume(.up), "louder": .volume(.up), "volume down": .volume(.down), "turn it down": .volume(.down),
        "quieter": .volume(.down), "mute": .volume(.mute), "unmute": .volume(.unmute),
    ]

    static func parse(_ said: String) -> QuickCommand? {
        var text = said.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        var words = plain(text)
        // "Hey Buddy, scroll down please" is still "scroll down".
        for opener in ["hey buddy ", "ok buddy ", "okay buddy ", "buddy ", "please ", "can you ", "could you "] where words.hasPrefix(opener) {
            words = String(words.dropFirst(opener.count))
        }
        for closer in [" please", " buddy", " now"] where words.hasSuffix(closer) { words = String(words.dropLast(closer.count)) }
        if let command = others[words] { return command }
        if let key = keys[words] { return .key(key.press, key.said) }

        // "Type …" keeps the words as you said them, capitals and all.
        if let range = text.range(of: #"^(?:hey buddy,? |buddy,? )?type[: ]+"#, options: [.regularExpression, .caseInsensitive]) {
            text = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : .type(text)
        }
        for opener in ["open ", "launch ", "switch to ", "go to "] where words.hasPrefix(opener) {
            var name = String(words.dropFirst(opener.count))
            if name.hasPrefix("the ") { name = String(name.dropFirst(4)) }
            if name.hasSuffix(" app") { name = String(name.dropLast(4)) }
            // A name is a few words; "open the report Sam sent yesterday" is for Claude.
            return !name.isEmpty && name.split(separator: " ").count <= 4 ? .open(name) : nil
        }
        return nil
    }

    /// Lowercase words with the punctuation speech recognition adds taken out.
    static func plain(_ text: String) -> String {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).joined(separator: " ")
    }
}

/// Finds an installed app by the name you'd say.
enum AppFinder {
    private static let nicknames = [
        "chrome": "google chrome", "vs code": "visual studio code", "vscode": "visual studio code", "code": "visual studio code",
        "settings": "system settings", "preferences": "system settings", "word": "microsoft word", "excel": "microsoft excel",
        "powerpoint": "microsoft powerpoint", "outlook": "microsoft outlook", "teams": "microsoft teams", "edge": "microsoft edge",
        "calendar app": "calendar", "mail app": "mail", "figma app": "figma",
    ]

    /// The one name that means this app exactly; "safari" but never "saf". Nil when nothing or more than one thing fits.
    static func match(_ said: String, in names: [String]) -> String? {
        let wanted = QuickCommand.plain(said)
        let full = nicknames[wanted] ?? wanted
        let hits = names.filter { let name = QuickCommand.plain($0); return name == wanted || name == full }
        return hits.count == 1 ? hits[0] : hits.first { QuickCommand.plain($0) == wanted }
    }

    @MainActor private static var known: [(name: String, url: URL)] = []
    @MainActor private static var loaded = Date.distantPast

    /// Reads the app folders ahead of time, off the main thread.
    @MainActor static func warmUp() {
        guard Date().timeIntervalSince(loaded) > 300 else { return }
        loaded = Date()
        Task.detached(priority: .utility) {
            let apps = Launcher.installedApps()
            await MainActor.run { known = apps }
        }
    }

    @MainActor static func url(for said: String) -> URL? {
        if let running = NSWorkspace.shared.runningApplications.filter({ $0.activationPolicy == .regular })
            .first(where: { match(said, in: [$0.localizedName ?? ""]) != nil }) { return running.bundleURL }
        if known.isEmpty { known = Launcher.installedApps() }
        warmUp()
        guard let name = match(said, in: known.map(\.name)) else { return nil }
        return known.first { $0.name == name }?.url
    }

    /// Opens the app, or brings it forward. The name it has, or nil when there is no such app.
    @MainActor static func open(_ said: String) async -> String? {
        guard let url = url(for: said) else { return nil }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        guard let app = try? await NSWorkspace.shared.openApplication(at: url, configuration: options) else { return nil }
        return app.localizedName ?? said
    }
}
