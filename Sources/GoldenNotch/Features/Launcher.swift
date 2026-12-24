import AppKit
import SwiftUI

/// Search: one field that opens apps, finds files, does sums, runs commands and jumps to any part of
/// GoldenNotch by name. Everything is looked up on this Mac; only "Search the web" opens the browser.
struct LauncherResult: Identifiable, Equatable {
    enum Kind: String { case app = "App", command = "Command", tab = "GoldenNotch", sum = "Calculator", file = "File", web = "Web" }
    enum Action: Equatable {
        case open(URL)
        case tab(NotchTab)
        case command(String)
        case copy(String)
        case web(URL)
    }

    var id: String
    var title: String
    var subtitle: String
    var kind: Kind
    var symbol: String?
    /// A file whose Finder icon to show (apps and files).
    var iconPath: String?
    var action: Action
    var score: Int = 0
}

final class Launcher: ObservableObject {
    @Published private(set) var results: [LauncherResult] = []
    @Published var query = "" { didSet { if query != oldValue { search() } } }

    /// Commands that act on GoldenNotch or the Mac. The id is what `run` is told.
    struct Command {
        var id: String
        var title: String
        var subtitle: String
        var symbol: String
        var words: String
    }

    static let commands: [Command] = [
        .init(id: "awake", title: "Keep Mac Awake", subtitle: "Turn on or off", symbol: "mug", words: "caffeinate sleep prevent coffee"),
        .init(id: "timer5", title: "Start 5-Minute Timer", subtitle: "Timer", symbol: "timer", words: "countdown break"),
        .init(id: "timer25", title: "Start 25-Minute Timer", subtitle: "Timer", symbol: "timer", words: "pomodoro focus countdown"),
        .init(id: "timerStop", title: "Stop Timer", subtitle: "Timer", symbol: "stop.circle", words: "cancel countdown"),
        .init(id: "copyText", title: "Copy Text from Screen", subtitle: "Drag over anything; its text is copied", symbol: "text.viewfinder", words: "ocr extract read text image grab"),
        .init(id: "pickColor", title: "Pick a Color", subtitle: "Click any pixel; copies its hex code", symbol: "eyedropper", words: "eyedropper colour hex rgb sample"),
        .init(id: "mirror", title: "Mirror Displays", subtitle: "Show the same thing on every display", symbol: "rectangle.on.rectangle", words: "projector duplicate project display screen second monitor"),
        .init(id: "extend", title: "Extend Displays", subtitle: "Use each display separately", symbol: "rectangle.split.2x1", words: "projector separate project display screen second monitor"),
        .init(id: "shot", title: "Take Screenshot", subtitle: "Drag over an area; saved with your screenshots", symbol: "camera.viewfinder", words: "screenshot capture snip area"),
        .init(id: "shotCopy", title: "Screenshot to Clipboard", subtitle: "Drag over an area; copied, not saved", symbol: "doc.on.clipboard", words: "screenshot capture snip copy"),
        .init(id: "shotWindow", title: "Screenshot a Window", subtitle: "Click the window to capture", symbol: "macwindow", words: "screenshot capture window"),
        .init(id: "shotOptions", title: "Screenshot and Recording Options", subtitle: "macOS's Screenshot toolbar", symbol: "record.circle", words: "screen recording video capture"),
        .init(id: "settings", title: "GoldenNotch Settings", subtitle: "Open Settings", symbol: "gearshape", words: "preferences options"),
        .init(id: "displaySleep", title: "Sleep Display", subtitle: "Turns the screen off now", symbol: "moon", words: "screen off lock"),
        .init(id: "screenSaver", title: "Start Screen Saver", subtitle: "System", symbol: "sparkles.tv", words: "screensaver lock away"),
        .init(id: "trash", title: "Open Trash", subtitle: "Finder", symbol: "trash", words: "bin deleted"),
        .init(id: "downloads", title: "Open Downloads", subtitle: "Finder", symbol: "arrow.down.circle", words: "folder files"),
        .init(id: "systemSettings", title: "System Settings", subtitle: "macOS", symbol: "gear", words: "preferences control panel"),
        .init(id: "cleanLink", title: "Clean Copied Link", subtitle: "Removes tracking tags from the link on the clipboard", symbol: "link", words: "url utm tracking strip clean"),
        .init(id: "pastePlain", title: "Paste as Plain Text", subtitle: "Pastes the clipboard without formatting", symbol: "textformat", words: "paste plain unformatted match style"),
        .init(id: "darkMode", title: "Switch Dark or Light Mode", subtitle: "macOS appearance", symbol: "circle.lefthalf.filled", words: "dark light appearance theme night"),
        .init(id: "desktopIcons", title: "Hide or Show Desktop Icons", subtitle: "Finder", symbol: "menubar.dock.rectangle", words: "desktop icons clean screen share presentation"),
        .init(id: "hiddenFiles", title: "Show or Hide Hidden Files", subtitle: "Finder", symbol: "eye", words: "hidden dotfiles invisible finder"),
        .init(id: "emptyTrash", title: "Empty Trash", subtitle: "Asks first", symbol: "trash.slash", words: "bin delete empty"),
        .init(id: "lock", title: "Lock Screen", subtitle: "System", symbol: "lock", words: "lock away password"),
        .init(id: "quitAll", title: "Quit All Apps", subtitle: "Asks first; Finder and GoldenNotch stay", symbol: "xmark.circle", words: "close everything quit apps"),
        .init(id: "graphCalc", title: "Graphing Calculator", subtitle: "Floats over your screen (Command-Shift-J)", symbol: "function", words: "calculator graph plot ti 84 math trig function scientific"),
        .init(id: "cleanup", title: "Uninstall an App or Clean Up", subtitle: "Remove an app with its leftover files, or clear caches and logs", symbol: "trash.square", words: "uninstall remove delete app cleaner caches logs junk free space leftovers"),
        .init(id: "diagnostics", title: "Export Diagnostics", subtitle: "Logs and crash reports to the Desktop", symbol: "stethoscope", words: "log bug crash report"),
    ]

    private struct AppEntry {
        var name: String
        var url: URL
    }

    private var apps: [AppEntry] = []
    private var appsLoadedAt = Date.distantPast
    private let work = DispatchQueue(label: "GoldenNotch.launcher", qos: .userInitiated)
    private var fileQuery: NSMetadataQuery?
    private var fileObserver: NSObjectProtocol?
    private var files: [LauncherResult] = []
    private var generation = 0

    /// Which tabs can be jumped to (the ones showing in the tab row).
    var tabs: () -> [NotchTab] = { Prefs.visibleTabs }

    // MARK: Apps

    /// Reads the app folders again if it's been a while. Cheap: names only, icons load per row.
    func refreshApps() {
        guard Date().timeIntervalSince(appsLoadedAt) > 300 else { return }
        appsLoadedAt = Date()
        work.async { [weak self] in
            let found = Self.scanApps()
            DispatchQueue.main.async {
                guard let self else { return }
                self.apps = found
                self.search()
            }
        }
    }

    /// Every installed app, for Buddy's "open Notes".
    static func installedApps() -> [(name: String, url: URL)] { scanApps().map { ($0.name, $0.url) } }

    private static func scanApps() -> [AppEntry] {
        let manager = FileManager.default
        let home = manager.homeDirectoryForCurrentUser
        let roots = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Applications/Utilities"),
            URL(fileURLWithPath: "/System/Library/CoreServices/Applications"),
            home.appendingPathComponent("Applications"),
        ]
        var seen = Set<String>()
        var found: [AppEntry] = []
        func add(_ url: URL) {
            let path = url.resolvingSymlinksInPath().path
            guard seen.insert(path).inserted else { return }
            found.append(AppEntry(name: manager.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""), url: url))
        }
        for root in roots {
            guard let items = try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for item in items {
                if item.pathExtension == "app" {
                    add(item)
                } else if item.hasDirectoryPath, item.pathExtension.isEmpty,
                          let inner = try? manager.contentsOfDirectory(at: item, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    // One level of folders, like /Applications/Utilities or a vendor's folder.
                    for app in inner where app.pathExtension == "app" { add(app) }
                }
            }
        }
        return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Search

    /// How often each result was chosen, so favorites rise to the top.
    private var uses: [String: Int] {
        get { (UserDefaults.standard.dictionary(forKey: "launcherUses") as? [String: Int]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "launcherUses") }
    }

    func recordUse(_ result: LauncherResult) {
        guard result.kind == .app || result.kind == .command || result.kind == .tab else { return }
        var all = uses
        all[result.id, default: 0] += 1
        // Keep the list small.
        if all.count > 200 {
            all = Dictionary(uniqueKeysWithValues: all.sorted { $0.value > $1.value }.prefix(120).map { ($0.key, $0.value) })
        }
        uses = all
    }

    private func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        generation += 1
        guard !text.isEmpty else {
            stopFileSearch()
            files = []
            results = suggestions()
            return
        }
        startFileSearch(text)
        results = rank(text)
    }

    /// With nothing typed: what you open most, then every part of GoldenNotch.
    private func suggestions() -> [LauncherResult] {
        let counts = uses
        var list: [LauncherResult] = []
        let favorites = apps
            .compactMap { app -> (AppEntry, Int)? in counts["app:\(app.url.path)"].map { (app, $0) } }
            .sorted { $0.1 > $1.1 }
            .prefix(4)
        list += favorites.map { appResult($0.0, score: 0) }
        list += tabs().filter { $0 != .search }.map(tabResult)
        list += Self.commands.prefix(3).map { commandResult($0, score: 0) }
        return list
    }

    private func rank(_ text: String) -> [LauncherResult] {
        let counts = uses
        var list: [LauncherResult] = []

        if let value = Calculator.evaluate(text) {
            let shown = Calculator.format(value)
            list.append(LauncherResult(id: "sum", title: shown, subtitle: "Return copies the answer", kind: .sum,
                                       symbol: "equal.circle.fill", action: .copy(shown), score: 10_000))
        }
        for snippet in SnippetStore.shared.snippets where !snippet.text.isEmpty {
            guard let best = [Self.match(snippet.trigger, text), Self.match(snippet.text, text).map({ $0 - 200 })].compactMap({ $0 }).max() else { continue }
            list.append(LauncherResult(id: "snippet:\(snippet.id.uuidString)", title: String(snippet.text.prefix(60)), subtitle: "Snippet \(snippet.trigger): Return types it", kind: .command,
                                       symbol: "text.badge.plus", action: .command("snippet:\(snippet.id.uuidString)"), score: best))
        }
        if let port = QuickTools.portQuery(text) {
            if let found = QuickTools.listener(on: port) {
                list.append(LauncherResult(id: "port", title: "Stop \(found.name) on port \(port)", subtitle: "Asks process \(found.pid) to quit", kind: .command,
                                           symbol: "xmark.octagon", action: .command("freeport:\(port)"), score: 9_500))
            } else {
                list.append(LauncherResult(id: "port", title: "Port \(port) is free", subtitle: "Nothing of yours is listening on it", kind: .command,
                                           symbol: "network", action: .command("noop"), score: 9_500))
            }
        }
        for app in apps {
            guard var score = Self.match(app.name, text) else { continue }
            score += min(counts["app:\(app.url.path)", default: 0], 30) * 12
            list.append(appResult(app, score: score + 40))
        }
        for tab in tabs() where tab != .search {
            let best = [tab.title, tab.shortTitle, tab.searchWords].compactMap { Self.match($0, text) }.max()
            guard let best else { continue }
            var result = tabResult(tab)
            result.score = best + 20 + min(counts[result.id, default: 0], 30) * 12
            list.append(result)
        }
        for command in Self.commands {
            // Mirror and Extend only make sense with a second display connected.
            if command.id == "mirror" || command.id == "extend" {
                guard QuickTools.hasSecondDisplay, QuickTools.isMirroring != (command.id == "mirror") else { continue }
            }
            let best = [Self.match(command.title, text), Self.match(command.words, text).map { $0 - 200 }].compactMap { $0 }.max()
            guard let best else { continue }
            list.append(commandResult(command, score: best + min(counts["command:\(command.id)", default: 0], 30) * 12))
        }
        list += files
        list.sort { $0.score == $1.score ? $0.title.count < $1.title.count : $0.score > $1.score }
        list = Array(list.prefix(24))

        if let url = Self.webAddress(text) {
            list.insert(LauncherResult(id: "url", title: "Open \(url.host ?? text)", subtitle: url.absoluteString, kind: .web,
                                       symbol: "safari", action: .web(url), score: 9_000), at: min(list.count, list.first?.kind == .sum ? 1 : 0))
        }
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: text)]
        if let url = components?.url {
            list.append(LauncherResult(id: "web", title: "Search the web for “\(text)”", subtitle: "Opens your browser", kind: .web,
                                       symbol: "magnifyingglass", action: .web(url), score: -1))
        }
        return list
    }

    private func appResult(_ app: AppEntry, score: Int) -> LauncherResult {
        LauncherResult(id: "app:\(app.url.path)", title: app.name, subtitle: "Application", kind: .app,
                       iconPath: app.url.path, action: .open(app.url), score: score)
    }

    private func tabResult(_ tab: NotchTab) -> LauncherResult {
        LauncherResult(id: "tab:\(tab.rawValue)", title: tab.title, subtitle: tab.summary, kind: .tab,
                       symbol: tab.symbol, action: .tab(tab))
    }

    private func commandResult(_ command: Command, score: Int) -> LauncherResult {
        LauncherResult(id: "command:\(command.id)", title: command.title, subtitle: command.subtitle, kind: .command,
                       symbol: command.symbol, action: .command(command.id), score: score)
    }

    /// Ranks a name against what was typed: exact, then prefix, then word starts ("vsc" for Visual Studio Code),
    /// then anywhere, then letters in order.
    static func match(_ name: String, _ typed: String) -> Int? {
        let hay = name.lowercased()
        let needle = typed.lowercased().trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty, !hay.isEmpty else { return nil }
        if hay == needle { return 2_000 }
        if hay.hasPrefix(needle) { return 1_500 - min(hay.count, 200) }
        let words = hay.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if words.contains(where: { $0.hasPrefix(needle) }) { return 1_100 - min(hay.count, 200) }
        let initials = String(words.compactMap(\.first))
        if needle.count >= 2, initials.hasPrefix(needle) { return 1_000 - min(hay.count, 200) }
        if let range = hay.range(of: needle) {
            return 800 - min(hay.distance(from: hay.startIndex, to: range.lowerBound), 300)
        }
        // Letters in order, and only for short typos' worth of gaps, so "xyz" doesn't match everything.
        guard needle.count >= 3 else { return nil }
        var index = hay.startIndex
        var gaps = 0
        for char in needle where !char.isWhitespace {
            guard let found = hay[index...].firstIndex(of: char) else { return nil }
            gaps += hay.distance(from: index, to: found)
            index = hay.index(after: found)
        }
        guard gaps <= needle.count * 2 else { return nil }
        return 300 - gaps * 10
    }

    /// "github.com" or "https://…": something to open rather than search for.
    static func webAddress(_ text: String) -> URL? {
        guard !text.contains(" "), text.count < 2_000 else { return nil }
        if text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://") {
            guard let url = URL(string: text), url.host != nil else { return nil }
            return url
        }
        let parts = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard let host = parts.first, host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."),
              host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }),
              let tld = host.split(separator: ".").last, tld.count >= 2, tld.allSatisfy(\.isLetter) else { return nil }
        return URL(string: "https://" + text)
    }

    // MARK: Files (Spotlight, by name)

    private func startFileSearch(_ text: String) {
        stopFileSearch()
        // Short queries match half the disk; a sum isn't a file name.
        guard text.count >= 3, Calculator.evaluate(text) == nil else {
            files = []
            return
        }
        let wanted = generation
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        query.predicate = NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, text)
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        fileObserver = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main
        ) { [weak self] _ in
            guard let self, wanted == self.generation else { return }
            query.disableUpdates()
            var found: [LauncherResult] = []
            for index in 0..<min(query.resultCount, 200) {
                guard let item = query.result(at: index) as? NSMetadataItem,
                      let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
                // Apps are already listed; skip the Library and anything hidden.
                if path.hasSuffix(".app") || path.contains("/Library/") || path.contains("/.") || path.contains("/node_modules/") { continue }
                let url = URL(fileURLWithPath: path)
                let folder = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
                let score = (Self.match(url.lastPathComponent, text) ?? 0) - 500
                found.append(LauncherResult(id: "file:\(path)", title: url.lastPathComponent, subtitle: folder, kind: .file,
                                            iconPath: path, action: .open(url), score: score))
                if found.count >= 6 { break }
            }
            self.stopFileSearch()
            self.files = found
            self.results = self.rank(self.query.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        fileQuery = query
        query.start()
    }

    private func stopFileSearch() {
        fileQuery?.stop()
        fileQuery = nil
        if let fileObserver { NotificationCenter.default.removeObserver(fileObserver) }
        fileObserver = nil
    }

    /// Clears what was typed (after running something, or when the panel closes).
    func reset() {
        query = ""
        stopFileSearch()
    }
}

extension NotchTab {
    /// Other words people type when looking for a tab.
    var searchWords: String {
        switch self {
        case .home: return "weather battery today"
        case .music: return "song spotify lyrics now playing audio"
        case .shelf: return "files drop airdrop stash"
        case .screenshots: return "screenshots captures images"
        case .calendar: return "events meetings schedule date"
        case .notes: return "write text teleprompter"
        case .todos: return "tasks reminders checklist"
        case .clipboard: return "paste copy history"
        case .timer: return "countdown pomodoro eye break"
        case .controls: return "volume bluetooth shortcuts awake output"
        case .system: return "cpu gpu memory ram network speed upload download temperature heat monitor stats"
        case .agents: return "claude code permission agents"
        case .mirror: return "camera webcam check"
        case .buddy: return "ask claude ai assistant question"
        case .usage: return "claude openai codex chatgpt limits tokens plan quota session week"
        case .search: return "find launch"
        }
    }

    /// One line on what a tab is for, shown in Search.
    var summary: String {
        switch self {
        case .home: return "What's playing, weather, today and battery"
        case .music: return "Album art, lyrics and sound output"
        case .shelf: return "Files you dropped on the notch"
        case .screenshots: return "Your latest screenshots"
        case .calendar: return "Month and the day's events"
        case .notes: return "Quick notes and the teleprompter"
        case .todos: return "Things to do"
        case .clipboard: return "What you copied, to paste again"
        case .timer: return "Timers and eye breaks"
        case .controls: return "Keep awake, volume, Bluetooth, Shortcuts"
        case .system: return "Processor, graphics, memory, network speed and heat"
        case .agents: return "Claude Code sessions and requests"
        case .mirror: return "Check your camera before a call"
        case .buddy: return "Ask Claude about your screen"
        case .usage: return "Claude and OpenAI plan limits and the week's tokens"
        case .search: return "Apps, files, sums and commands"
        }
    }
}

/// A small, safe calculator: + - * / ^ %, parentheses, decimals, and "15% of 240".
/// Written by hand because NSExpression throws Objective-C exceptions on text it doesn't like.
enum Calculator {
    static func evaluate(_ text: String) -> Double? {
        var cleaned = text.lowercased()
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "% of ", with: "%*")
        cleaned.removeAll { $0 == " " || $0 == "=" }
        // Needs a digit and an operator, so "2024" or "notes" stay ordinary searches.
        guard cleaned.count <= 120, cleaned.contains(where: \.isNumber),
              cleaned.contains(where: { "+-*/^%(".contains($0) }),
              cleaned.allSatisfy({ $0.isNumber || "+-*/^%().".contains($0) }) else { return nil }
        var parser = Parser(chars: Array(cleaned))
        guard let value = parser.expression(), parser.index == parser.chars.count, value.isFinite else { return nil }
        return value
    }

    static func format(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = abs(value) >= 1_000_000 ? 2 : 8
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private struct Parser {
        let chars: [Character]
        var index = 0
        var depth = 0

        var peek: Character? { index < chars.count ? chars[index] : nil }

        mutating func expression() -> Double? {
            guard var value = term() else { return nil }
            while let op = peek, op == "+" || op == "-" {
                index += 1
                guard let next = term() else { return nil }
                value = op == "+" ? value + next : value - next
            }
            return value
        }

        mutating func term() -> Double? {
            guard var value = power() else { return nil }
            while let op = peek, op == "*" || op == "/" {
                index += 1
                guard let next = power() else { return nil }
                if op == "/" {
                    guard next != 0 else { return nil }
                    value /= next
                } else {
                    value *= next
                }
            }
            return value
        }

        mutating func power() -> Double? {
            guard let base = unary() else { return nil }
            if peek == "^" {
                index += 1
                depth += 1
                defer { depth -= 1 }
                guard depth < 32, let exponent = power() else { return nil }
                return pow(base, exponent)
            }
            return base
        }

        mutating func unary() -> Double? {
            if peek == "-" {
                index += 1
                depth += 1
                defer { depth -= 1 }
                guard depth < 32 else { return nil }
                return unary().map { -$0 }
            }
            if peek == "+" { index += 1 }
            return percent()
        }

        mutating func percent() -> Double? {
            guard var value = atom() else { return nil }
            while peek == "%" {
                index += 1
                value /= 100
            }
            return value
        }

        mutating func atom() -> Double? {
            if peek == "(" {
                index += 1
                depth += 1
                defer { depth -= 1 }
                guard depth < 32, let value = expression(), peek == ")" else { return nil }
                index += 1
                return value
            }
            let start = index
            while let char = peek, char.isNumber || char == "." { index += 1 }
            guard index > start else { return nil }
            return Double(String(chars[start..<index]))
        }
    }
}
