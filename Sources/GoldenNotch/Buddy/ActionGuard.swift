import AppKit
import ApplicationServices

/// Which of Buddy's actions wait for your OK: anything that sends, pays, posts or deletes.
/// Claude is told to ask first, but what's on screen can talk a model out of its instructions, so
/// this looks at the button under the click or the key about to be pressed, whatever Claude says.
enum ActionGuard {
    /// What Buddy is about to touch.
    struct Target: Equatable {
        var role: String
        var label: String
    }

    /// Where a key press would land.
    struct Place: Equatable {
        var bundleID: String?
        var appName: String = "this app"
        var windowTitle: String?
    }

    struct Question: Equatable {
        /// "send", "pay", "delete"…: matched against what you already said yes to.
        let verb: String
        let text: String
        /// The button's own word for it ("buy"), when there is one.
        var cue = ""
    }

    /// First words of a button that does something you can't take back, and what they come down to.
    private static let verbs: [(start: String, verb: String)] = [
        ("send", "send"), ("post", "post"), ("publish", "post"), ("tweet", "post"), ("share now", "post"), ("invite", "send"),
        ("submit", "submit"), ("pay", "pay"), ("buy", "pay"), ("purchase", "pay"), ("place order", "pay"), ("place your order", "pay"),
        ("order now", "pay"), ("checkout", "pay"), ("check out", "pay"), ("subscribe", "pay"), ("donate", "pay"), ("transfer", "pay"),
        ("confirm", "confirm"), ("delete", "delete"), ("erase", "delete"), ("empty trash", "delete"), ("empty bin", "delete"),
        ("move to trash", "delete"), ("move to bin", "delete"), ("remove", "delete"), ("uninstall", "delete"), ("discard", "delete"),
        ("sign out", "sign out"), ("log out", "sign out"), ("call", "call"),
    ]
    /// Harmless commands that start the same way.
    private static let harmless = ["send to back", "send backward", "post code", "remove filter", "remove link", "call out"]

    /// The question for clicking `target`, or nil when the click can go ahead.
    static func question(clicking target: Target?) -> Question? {
        guard let target, !["AXTextField", "AXTextArea", "AXWindow", "AXScrollArea"].contains(target.role) else { return nil }
        let words = target.label.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        // A long label is somebody's message or a file name, not a button.
        guard (1...5).contains(words.count) else { return nil }
        let plain = words.joined(separator: " ")
        func starts(_ phrase: String) -> Bool { plain == phrase || plain.hasPrefix(phrase + " ") }
        guard !harmless.contains(where: starts), let hit = verbs.first(where: { starts($0.start) }) else { return nil }
        return Question(verb: hit.verb, text: "Click “\(target.label.prefix(40))”?", cue: words[0])
    }

    private static let messagingApps: Set<String> = [
        "com.apple.MobileSMS", "com.tinyspeck.slackmacgap", "net.whatsapp.WhatsApp", "com.hnc.Discord", "ru.keepcoder.Telegram",
        "org.telegram.desktop", "com.microsoft.teams", "com.microsoft.teams2", "org.whispersystems.signal-desktop", "com.facebook.archon",
    ]
    /// The same services in a browser tab, seen in the window's title.
    private static let messagingTitles = ["whatsapp", "messenger", "slack", "discord", "telegram", "microsoft teams", "google chat", "instagram"]

    static func isMessaging(_ place: Place) -> Bool {
        if let id = place.bundleID, messagingApps.contains(id) { return true }
        let title = (place.windowTitle ?? "").lowercased()
        return messagingTitles.contains { title.contains($0) }
    }

    /// The question for pressing `text` ("Return", "cmd+shift+d") in `place`.
    static func question(pressing text: String, in place: Place) -> Question? {
        guard let key = ComputerInput.keyPress(text) else { return nil }
        let isReturn = key.code == 36
        if isReturn, key.flags.isEmpty, isMessaging(place) { return Question(verb: "send", text: "Send this message in \(place.appName)?") }
        // Command-Return sends in mail and chat apps, and posts on most sites.
        if isReturn, key.flags == .maskCommand { return Question(verb: "send", text: "Press ⌘Return in \(place.appName)? It usually sends.") }
        if place.bundleID == "com.apple.mail", key.code == 2, key.flags == [.maskCommand, .maskShift] {
            return Question(verb: "send", text: "Send this email?")
        }
        if place.bundleID == "com.apple.finder", key.code == 51 || key.code == 117 {
            if key.flags == .maskCommand { return Question(verb: "delete", text: "Move what's selected in Finder to the Trash?") }
            if key.flags == [.maskCommand, .maskAlternate] { return Question(verb: "delete", text: "Delete what's selected in Finder for good?") }
            if key.flags.contains([.maskCommand, .maskShift]) { return Question(verb: "delete", text: "Empty the Trash?") }
        }
        return nil
    }

    /// Typing a line break into a chat sends what's before it.
    static func question(typing text: String, in place: Place) -> Question? {
        text.contains("\n") && isMessaging(place) ? Question(verb: "send", text: "Send this message in \(place.appName)?") : nil
    }

    /// Dropping something on the Dock's Trash.
    static func question(droppingOn target: Target?) -> Question? {
        guard let target, target.role == "AXDockItem", ["trash", "bin"].contains(target.label.lowercased()) else { return nil }
        return Question(verb: "delete", text: "Move this to the Trash?")
    }

    // MARK: Your answer

    private static let noes: Set<String> = ["no", "nope", "nah", "not", "don't", "dont", "stop", "wait", "cancel", "never", "hold"]
    private static let yeses: Set<String> = ["yes", "allow", "ahead", "send", "do", "go", "confirm", "yeah", "yep", "yup", "sure", "ok", "okay", "fine", "good"]
    /// Said in passing all day long, so they don't count when Buddy only overheard them.
    private static let casual: Set<String> = ["go", "do", "yeah", "yep", "yup", "sure", "ok", "okay", "fine", "good"]
    private static let fillers: Set<String> = ["please", "it", "that", "this", "that's", "is", "but", "yet", "now", "on", "mind", "buddy", "thanks", "sounds", "for"]

    /// "Yes, go ahead" and "no, don't", said or typed. Nil for anything that says more than that: it isn't
    /// a yes, and the rest of it matters. Any "no", "wait" or "stop" in it wins over a "yes".
    static func answer(_ text: String, overheard: Bool = false) -> Bool? {
        let words = text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
        guard !words.isEmpty, words.allSatisfy({ noes.contains($0) || yeses.contains($0) || fillers.contains($0) }) else { return nil }
        if words.contains(where: noes.contains) { return false }
        return words.contains { yeses.contains($0) && !(overheard && casual.contains($0)) } ? true : nil
    }

    // MARK: Looking

    /// What a click on the innermost of these would press: the nearest button, link or menu item around it, named by
    /// itself or by the words or picture inside it. `chain` runs from the thing under the pointer outward.
    static func pressed(in chain: [Target]) -> Target? {
        guard let first = chain.first else { return nil }
        let buttons: Set<String> = ["AXButton", "AXMenuItem", "AXLink", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXDockItem"]
        guard let index = chain.firstIndex(where: { buttons.contains($0.role) }) else { return first }
        let label = chain[index].label.isEmpty ? chain[..<index].first { !$0.label.isEmpty }?.label ?? "" : chain[index].label
        return Target(role: chain[index].role, label: label)
    }

    @MainActor private static func text(_ element: AXUIElement, _ name: String) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return "" }
        return ((value as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @MainActor private static func element(_ from: AXUIElement, _ name: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(from, name as CFString, &value) == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    @MainActor private static func target(of start: AXUIElement) -> Target? {
        var chain: [Target] = []
        var current: AXUIElement? = start
        while let element = current, chain.count < 5 {
            let role = text(element, kAXRoleAttribute)
            var label = text(element, kAXTitleAttribute)
            if label.isEmpty { label = text(element, kAXDescriptionAttribute) }
            // The words of a plain text are its value. Read here to recognize a button, never sent or kept.
            if label.isEmpty, role == "AXStaticText" { label = text(element, kAXValueAttribute) }
            chain.append(Target(role: role, label: label))
            if ["AXWindow", "AXApplication", "AXWebArea"].contains(role) { break }
            current = Self.element(element, kAXParentAttribute)
        }
        return pressed(in: chain)
    }

    /// The control under a point (Core Graphics coordinates, origin top left). A busy app gets a quarter of a second.
    @MainActor static func target(at point: CGPoint) -> Target? {
        guard AXIsProcessTrusted() else { return nil }
        func hit(_ root: AXUIElement) -> AXUIElement? {
            AXUIElementSetMessagingTimeout(root, 0.25)
            var found: AXUIElement?
            return AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &found) == .success ? found : nil
        }
        var found = hit(AXUIElementCreateSystemWide())
        // GoldenNotch's own drawings lie over everything but let clicks through: look at what is under them.
        var pid: pid_t = 0
        if let element = found, AXUIElementGetPid(element, &pid) == .success, pid == ProcessInfo.processInfo.processIdentifier,
           let app = AppContext.frontApp() {
            found = hit(AXUIElementCreateApplication(app.processIdentifier))
        }
        return found.flatMap { target(of: $0) }
    }

    /// What Return or Space would press: the control with the keyboard, or for Return the dialog's highlighted button.
    @MainActor static func question(confirming key: String) -> Question? {
        guard AXIsProcessTrusted(), let press = ComputerInput.keyPress(key), press.flags.isEmpty, press.code == 36 || press.code == 49,
              let app = AppContext.frontApp() else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.25)
        if let focused = element(root, kAXFocusedUIElementAttribute) {
            let role = text(focused, kAXRoleAttribute)
            // Return makes a new line there, and Space a space.
            if role == "AXTextArea" { return nil }
            if role != "AXTextField", let question = question(clicking: target(of: focused)) { return question }
        }
        guard press.code == 36, let window = element(root, kAXFocusedWindowAttribute),
              let button = element(window, kAXDefaultButtonAttribute) else { return nil }
        return question(clicking: target(of: button))
    }

    @MainActor static func place() -> Place {
        let app = AppContext.current(includeTitle: true)
        return Place(bundleID: app?.bundleID, appName: app?.name ?? "this app", windowTitle: app?.windowTitle)
    }
}
