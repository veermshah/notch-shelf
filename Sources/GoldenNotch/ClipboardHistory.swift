import AppKit
import Carbon.HIToolbox
import ImageIO
import Security
import Vision

/// Remembers recently copied text, links, images and files. Off by default.
/// Skips anything password managers mark as concealed, apps on the ignore list, and API keys or tokens.
/// Saved on this Mac only, in Application Support/GoldenNotch (clipboard-history.json plus a folder of copied
/// images, readable by your user account only), so it survives quitting, restarts and updates. With
/// "Keep history after quitting" off, only pinned items are saved, as before.
final class ClipboardHistory: ObservableObject {
    enum Kind: String, Codable, CaseIterable {
        // Same order as Raycast's type filter.
        case text, image, file, link, color
        var title: String {
            switch self {
            case .text: return "Text"
            case .link: return "Links"
            case .image: return "Images"
            case .file: return "Files"
            case .color: return "Colors"
            }
        }
        /// One item of this kind, for the details list.
        var singular: String {
            switch self {
            case .text: return "Text"
            case .link: return "Link"
            case .image: return "Image"
            case .file: return "File"
            case .color: return "Color"
            }
        }
        var symbol: String {
            switch self {
            case .text: return "text.alignleft"
            case .link: return "link"
            case .image: return "photo"
            case .file: return "doc"
            case .color: return "paintpalette"
            }
        }
    }

    /// The formatted versions that came with copied text, so pasting it keeps bold, links and tables.
    struct Rich: Codable, Equatable {
        var rtf: Data?
        var html: Data?

        /// Formatting bigger than this (a whole web page) isn't kept; the text still is.
        static let limit = 256 * 1024

        init?(rtf: Data?, html: Data?) {
            func fits(_ data: Data?) -> Data? { data.flatMap { !$0.isEmpty && $0.count <= Self.limit ? $0 : nil } }
            self.rtf = fits(rtf)
            self.html = fits(html)
            if self.rtf == nil, self.html == nil { return nil }
        }
    }

    struct Entry: Identifiable, Equatable {
        var id = UUID()
        var kind: Kind = .text
        /// The text, the link, or the file paths one per line.
        let text: String
        /// When it was last copied.
        var date: Date
        let sourceApp: String?
        /// The app's bundle ID, for its icon.
        var sourceBundle: String? = nil
        /// PNG data for copied images (kept in memory, at most a few MB each).
        var imageData: Data? = nil
        /// The picture is still as it was copied (a TIFF, usually) and being packed as a PNG. Not saved until then.
        var isRaw = false
        /// The text's formatting, when it had any. Never kept for keys and tokens.
        var rich: Rich? = nil
        var pinned = false
        /// How many times the same thing was copied, and when it was first.
        var copies = 1
        var firstDate: Date? = nil
        /// Text found in a copied image, read on this Mac, so images can be searched and their text copied.
        var imageText: String? = nil
        /// An API key, token or secret line: shown masked, and its text is kept in the Keychain, not the history file.
        var isSecret = false

        init(text: String, date: Date, sourceApp: String?, kind: Kind? = nil, imageData: Data? = nil, pinned: Bool = false) {
            self.text = text
            self.date = date
            self.sourceApp = sourceApp
            self.imageData = imageData
            self.pinned = pinned
            if let kind {
                self.kind = kind
            } else if ClipKind(text) == .link {
                self.kind = .link
            } else if ClipboardColor(text) != nil {
                self.kind = .color
            } else {
                self.kind = .text
            }
        }

        /// What search matches: the text, file names, and the words in an image.
        var searchText: String {
            if isSecret { return preview + " api key token secret" }
            switch kind {
            case .image: return [preview, imageText ?? ""].joined(separator: " ")
            case .file: return preview + " " + text
            // Enough to find it by; matching every letter of a huge copy would make typing lag.
            default: return String(text.prefix(20_000)).replacingOccurrences(of: "\n", with: " ")
            }
        }

        var preview: String {
            if isSecret { return ClipboardHistory.mask(text) }
            switch kind {
            case .file:
                let names = firstPaths(3).map { ($0 as NSString).lastPathComponent }
                return fileCount == 1 ? names.first ?? "" : "\(fileCount) files: " + names.joined(separator: ", ")
            case .image:
                return text.isEmpty ? "Image" : text
            default:
                // A row shows one line, so only the start of a long copy is needed.
                return String(text.drop(while: \.isWhitespace).prefix(400))
                    .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            }
        }

        /// Enough to show, without taking a list of a thousand files apart each time.
        func firstPaths(_ count: Int) -> [String] {
            kind == .file ? text.split(separator: "\n", maxSplits: count).prefix(count).map(String.init) : []
        }

        var fileCount: Int { kind == .file ? text.utf8.reduce(1) { $1 == 10 ? $0 + 1 : $0 } : 0 }

        var fileURLs: [URL] {
            kind == .file ? text.split(separator: "\n").map { URL(fileURLWithPath: String($0)) } : []
        }

        static func == (a: Entry, b: Entry) -> Bool {
            a.id == b.id && a.pinned == b.pinned && a.date == b.date && a.copies == b.copies && a.imageText == b.imageText && a.isSecret == b.isSecret
        }
    }

    @Published private(set) var entries: [Entry] = [] { didSet { version &+= 1 } }
    /// Goes up with every change, so what is worked out from the history is worked out once.
    private(set) var version = 0

    private let pasteboard = NSPasteboard.general
    private var lastChangeCount: Int
    private var timer: Timer?
    static let limit = 200
    /// Longer copies than this (about 200 KB of text) aren't kept.
    static let longestText = 200_000
    private var maxEntries: Int { Prefs.clipboardLimit }
    private let pinsURL: URL
    private let historyURL: URL
    private let imagesFolder: URL
    private var pendingSave: DispatchWorkItem?
    private var quitObserver: Any?
    private var defaultsObserver: Any?
    private var lastPersist = true

    private static let skippedTypes: Set<String> = [
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.TransientType",
        "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword",
    ]

    /// Password managers and other apps whose copies are never kept (more can be added in Settings).
    static let defaultIgnoredApps = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword-osx",
        "com.bitwarden.desktop", "com.lastpass.LastPass", "com.dashlane.Dashlane", "com.apple.keychainaccess",
        "com.apple.Passwords", "org.keepassxc.keepassxc", "com.nordpass.macos.NordPass", "in.sinew.Enpass-Desktop",
    ]

    /// `folder`: where it's saved, for tests; normally the app's own folder.
    init(folder: URL? = nil) {
        lastChangeCount = NSPasteboard.general.changeCount
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let folder = folder ?? base.appendingPathComponent("GoldenNotch", isDirectory: true)
        pinsURL = folder.appendingPathComponent("clipboard-pins.json")
        historyURL = folder.appendingPathComponent("clipboard-history.json")
        imagesFolder = folder.appendingPathComponent("clipboard-images", isDirectory: true)
        if !loadHistory() { loadPins() }
        if !Prefs.clipboardEnabled { entries.removeAll { !$0.pinned } }
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.saveNow(wait: true) }
        // Turning "Keep history after quitting" off removes the saved history right away.
        lastPersist = Prefs.clipboardPersist
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.pruneOld()
            guard Prefs.clipboardPersist != self.lastPersist else { return }
            self.lastPersist = Prefs.clipboardPersist
            self.saveNow()
        }
    }

    func start() {
        let poll = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
            self?.poll()
        }
        poll.tolerance = 0.25
        RunLoop.main.add(poll, forMode: .common)
        timer = poll
        pruneOld()
        // With "Empty the clipboard" on, locking the screen empties it too.
        DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            if Prefs.clipboardAutoClear > 0 { self?.clearSystemClipboard() }
        }
        let hourly = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in self?.pruneOld() }
        hourly.tolerance = 300
        RunLoop.main.add(hourly, forMode: .common)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.recognizeMissingText() }
    }

    /// Looks at the clipboard right now, so something copied a moment ago is already in the list.
    func refresh() {
        guard !SnapshotMode.isActive else { return }
        poll()
    }

    /// Puts an entry back on the clipboard. Plain text drops any formatting.
    func copy(_ entry: Entry, plainText: Bool = false) {
        // Anything copied since the last look goes into the history before it's replaced.
        refresh()
        pasteboard.clearContents()
        switch entry.kind {
        case .image:
            if let data = entry.imageData { pasteboard.setData(data, forType: entry.isRaw ? .tiff : .png) }
        case .file:
            if plainText {
                pasteboard.setString(entry.text, forType: .string)
            } else {
                pasteboard.writeObjects(entry.fileURLs as [NSURL])
            }
        default:
            if !plainText, !Prefs.clipboardPlain, let rich = entry.rich {
                let item = NSPasteboardItem()
                if let rtf = rich.rtf { item.setData(rtf, forType: .rtf) }
                if let html = rich.html { item.setData(html, forType: .html) }
                item.setString(entry.text, forType: .string)
                pasteboard.writeObjects([item])
            } else {
                pasteboard.setString(entry.text, forType: .string)
            }
            if entry.isSecret {
                // Tells other clipboard managers not to keep their own copy.
                pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            }
        }
        lastChangeCount = pasteboard.changeCount
        // Move it to the top (pinned ones stay where they are).
        if !entry.pinned, let index = entries.firstIndex(where: { $0.id == entry.id }) {
            var moved = entries.remove(at: index)
            moved.date = Date()
            let firstUnpinned = entries.firstIndex { !$0.pinned } ?? entries.count
            entries.insert(moved, at: firstUnpinned)
            scheduleSave()
        }
    }

    func togglePin(_ entry: Entry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].pinned.toggle()
        scheduleSave()
    }

    func remove(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
        scheduleSave()
    }

    /// Forgets everything except pinned items.
    func clear() {
        entries.removeAll { !$0.pinned }
        scheduleSave()
    }

    /// Forgets everything copied from one app, except pinned items.
    func clear(fromApp app: String) {
        entries.removeAll { !$0.pinned && $0.sourceApp == app }
        scheduleSave()
    }

    /// Drops unpinned items older than the "Keep items for" setting.
    func pruneOld() {
        let days = Prefs.clipboardKeepDays
        guard days > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        let before = entries.count
        entries.removeAll { !$0.pinned && $0.date < cutoff && $0.date > .distantPast }
        if entries.count != before { scheduleSave() }
    }

    /// The text in a copied image, read with macOS's own text recognition on this Mac.
    func recognizeText(_ entry: Entry, completion: ((String?) -> Void)? = nil) {
        if let known = entry.imageText { completion?(known.isEmpty ? nil : known); return }
        guard entry.kind == .image, let data = entry.imageData else { completion?(nil); return }
        let id = entry.id
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = Self.readText(data) ?? ""
            DispatchQueue.main.async {
                guard let self else { return }
                if let index = self.entries.firstIndex(where: { $0.id == id }) {
                    self.entries[index].imageText = found
                    self.scheduleSave()
                }
                completion?(found.isEmpty ? nil : found)
            }
        }
    }

    private static func readText(_ data: Data) -> String? {
        guard let image = NSImage(data: data),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Reads the text in saved images that haven't been read yet, one at a time.
    private func recognizeMissingText() {
        guard let next = entries.first(where: { $0.kind == .image && $0.imageText == nil && $0.imageData != nil }) else { return }
        recognizeText(next) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.recognizeMissingText() }
        }
    }

    /// Pinned first, then newest first.
    var ordered: [Entry] {
        entries.filter(\.pinned) + entries.filter { !$0.pinned }
    }

    // MARK: Search

    /// How well a text matches what was typed; higher is better, nil is not at all.
    static func score(_ text: String, _ query: String) -> Int? {
        ClipSearch.score(ClipSearch.Prepared(text), ClipSearch.Query(query))
    }

    // MARK: Saving (on this Mac only)

    /// Saved keys and tokens whose text hasn't been read from the Keychain (yet).
    private var unreadSecrets: [Saved] = []

    private struct Saved: Codable {
        var id: UUID
        var kind: Kind
        var text: String
        var date: Date
        var sourceApp: String?
        var pinned: Bool
        var hasImage: Bool
        var sourceBundle: String?
        var copies: Int?
        var firstDate: Date?
        var imageText: String?
        /// The text is in the Keychain; `text` is empty.
        var secret: Bool?
        /// Its formatting is in a file beside the images.
        var hasRich: Bool?
    }

    /// Formatting already written to disk, so a save only rewrites what changed.
    /// This and what is in the Keychain are only touched on `disk`.
    private var savedRich: [UUID: Rich] = [:]
    /// Saving a full history takes a while, so never on the main thread.
    private let disk = DispatchQueue(label: "com.goldennotch.clipboard", qos: .utility)

    private static let keychainService = "GoldenNotch clipboard secrets"
    /// Ids whose text is in the Keychain right now.
    private var secretsInKeychain = Set<UUID>()

    private static func keychainQuery(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: keychainService,
         kSecAttrAccount as String: id.uuidString]
    }

    private static func keychainWrite(_ text: String, id: UUID) -> Bool {
        SecItemDelete(keychainQuery(id) as CFDictionary)
        var item = keychainQuery(id)
        item[kSecValueData as String] = Data(text.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrLabel as String] = "GoldenNotch clipboard item"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    private static func keychainRead(_ id: UUID) -> String? {
        var query = keychainQuery(id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func keychainDelete(_ id: UUID) {
        SecItemDelete(keychainQuery(id) as CFDictionary)
    }

    /// Saves a second after the last change, so a burst of copies writes once.
    private func scheduleSave() {
        guard !SnapshotMode.isActive else { return }
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// `wait`: until it's on disk, when the app quits.
    private func saveNow(wait: Bool = false) {
        guard !SnapshotMode.isActive else { return }
        pendingSave?.cancel()
        pendingSave = nil
        if wait {
            // Quitting: a picture that is still being packed is finished now, or it would be lost.
            for entry in entries where entry.isRaw { packed(entry.id, entry.imageData.flatMap(Self.picture(from:))) }
            pendingSave?.cancel()
            pendingSave = nil
        }
        let keep = (Prefs.clipboardPersist ? entries : entries.filter(\.pinned)).filter { !$0.isRaw }
        // Keys still waiting in the Keychain (not read yet, or macOS wouldn't hand them over) stay saved.
        let waiting = unreadSecrets.filter { Prefs.clipboardPersist || $0.pinned }
        if wait {
            disk.sync { write(keep, waiting: waiting) }
        } else {
            disk.async { self.write(keep, waiting: waiting) }
        }
    }

    /// Once a picture is on disk, hold the file mapped instead of a second copy in memory.
    private func useSavedPictures(_ ids: [UUID]) {
        for id in ids {
            guard let index = entries.firstIndex(where: { $0.id == id }),
                  let mapped = try? Data(contentsOf: imageURL(id), options: .alwaysMapped),
                  mapped.count == entries[index].imageData?.count else { continue }
            entries[index].imageData = mapped
        }
    }

    private func write(_ keep: [Entry], waiting: [Saved]) {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: imagesFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var wanted = Set<String>()
            var newlySaved: [UUID] = []
            defer {
                if !newlySaved.isEmpty { DispatchQueue.main.async { [newlySaved] in self.useSavedPictures(newlySaved) } }
            }
            let saved: [Saved] = keep.map { entry in
                var hasImage = false
                if entry.kind == .image, let data = entry.imageData {
                    let file = imageURL(entry.id)
                    wanted.insert(file.lastPathComponent)
                    if !fm.fileExists(atPath: file.path) {
                        fm.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600])
                        newlySaved.append(entry.id)
                    }
                    hasImage = true
                }
                var hasRich: Bool?
                if let rich = entry.rich, !entry.isSecret {
                    let file = richURL(entry.id)
                    if savedRich[entry.id] == rich || Self.write(rich, to: file) {
                        savedRich[entry.id] = rich
                        wanted.insert(file.lastPathComponent)
                        hasRich = true
                    }
                }
                return Saved(id: entry.id, kind: entry.kind, text: entry.isSecret ? "" : entry.text, date: entry.date,
                             sourceApp: entry.sourceApp, pinned: entry.pinned, hasImage: hasImage,
                             sourceBundle: entry.sourceBundle, copies: entry.copies, firstDate: entry.firstDate,
                             imageText: entry.imageText, secret: entry.isSecret ? true : nil, hasRich: hasRich)
            }
            // Secrets go to the Keychain; a secret whose write fails isn't saved at all.
            var keptSecrets = Set<UUID>()
            for entry in keep where entry.isSecret {
                if secretsInKeychain.contains(entry.id) || Self.keychainWrite(entry.text, id: entry.id) {
                    keptSecrets.insert(entry.id)
                }
            }
            let saved2 = saved.filter { $0.secret != true || keptSecrets.contains($0.id) } + waiting
            for id in secretsInKeychain.subtracting(keptSecrets) { Self.keychainDelete(id) }
            secretsInKeychain = keptSecrets
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            try encoder.encode(saved2).write(to: historyURL, options: [.atomic])
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyURL.path)
            let keptIDs = Set(keep.map(\.id))
            savedRich = savedRich.filter { keptIDs.contains($0.key) }
            // Images and formatting of items that are gone are deleted.
            for name in (try? fm.contentsOfDirectory(atPath: imagesFolder.path)) ?? [] where !wanted.contains(name) {
                try? fm.removeItem(at: imagesFolder.appendingPathComponent(name))
            }
            // The old pins-only file isn't needed once everything is in the new one.
            try? fm.removeItem(at: pinsURL)
        } catch {
            NSLog("GoldenNotch: couldn't save clipboard history: \(error.localizedDescription)")
        }
    }

    private func imageURL(_ id: UUID) -> URL {
        imagesFolder.appendingPathComponent(id.uuidString + ".png")
    }

    private func richURL(_ id: UUID) -> URL {
        imagesFolder.appendingPathComponent(id.uuidString + ".rich")
    }

    private static func write(_ rich: Rich, to file: URL) -> Bool {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(rich) else { return false }
        try? FileManager.default.removeItem(at: file)
        return FileManager.default.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600])
    }

    /// Returns false when there's no saved history yet (then pins from older versions are loaded).
    private func loadHistory() -> Bool {
        guard !SnapshotMode.isActive, let data = try? Data(contentsOf: historyURL) else { return false }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let saved = try? decoder.decode([Saved].self, from: data) else { return false }
        entries = saved.compactMap { item in
            var entry = Entry(text: item.text, date: item.date, sourceApp: item.sourceApp, kind: item.kind, pinned: item.pinned)
            entry.id = item.id
            entry.sourceBundle = item.sourceBundle
            entry.copies = item.copies ?? 1
            entry.firstDate = item.firstDate
            entry.imageText = item.imageText
            if item.secret == true {
                // Read after launch, off the main thread: macOS can stop to ask before handing a
                // Keychain item over, and that must never hold up the app.
                unreadSecrets.append(item)
                return nil
            }
            if item.hasImage {
                // Mapped, not read: the picture stays on disk and macOS pages it in only when it is shown.
                guard let image = try? Data(contentsOf: imageURL(item.id), options: .alwaysMapped) else { return nil }
                entry.imageData = image
            }
            if item.hasRich == true, let data = try? Data(contentsOf: richURL(item.id)),
               let rich = try? PropertyListDecoder().decode(Rich.self, from: data) {
                entry.rich = rich
                savedRich[item.id] = rich
            }
            return entry
        }
        if !unreadSecrets.isEmpty { loadSecrets(order: saved.map(\.id)) }
        return true
    }

    /// Fills in the keys and tokens kept in the Keychain. One that can't be read (you said no when
    /// macOS asked, or the Mac is locked) stays saved and is tried again next launch.
    private func loadSecrets(order: [UUID]) {
        let wanted = unreadSecrets
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var loaded: [Entry] = []
            for item in wanted {
                guard let text = Self.keychainRead(item.id) else { continue }
                var secret = Entry(text: text, date: item.date, sourceApp: item.sourceApp, kind: .text, pinned: item.pinned)
                secret.id = item.id
                secret.sourceBundle = item.sourceBundle
                secret.copies = item.copies ?? 1
                secret.firstDate = item.firstDate
                secret.isSecret = true
                loaded.append(secret)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                let ids = Set(loaded.map(\.id))
                self.unreadSecrets.removeAll { ids.contains($0.id) }
                self.disk.async { self.secretsInKeychain.formUnion(ids) }
                if !self.unreadSecrets.isEmpty {
                    Log.warn("clipboard", "\(self.unreadSecrets.count) saved key(s) couldn't be read from the Keychain; kept for next time")
                }
                guard !loaded.isEmpty, Prefs.clipboardEnabled || loaded.contains(where: \.pinned) else { return }
                let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
                let merged = self.entries + loaded.filter { Prefs.clipboardEnabled || $0.pinned }
                // Saved items go back in their saved order; anything copied since launch stays on top.
                self.entries = merged.enumerated().sorted { a, b in
                    let pa = place[a.element.id] ?? -1, pb = place[b.element.id] ?? -1
                    return pa != pb ? pa < pb : a.offset < b.offset
                }.map(\.element)
            }
        }
    }

    /// Pins saved by versions before 0.9.1.
    private func loadPins() {
        guard !SnapshotMode.isActive, let data = try? Data(contentsOf: pinsURL),
              let pins = try? JSONSerialization.jsonObject(with: data) as? [[String: String]] else { return }
        entries = pins.compactMap { pin in
            guard let text = pin["text"] else { return nil }
            return Entry(text: text, date: Date.distantPast, sourceApp: nil, kind: Kind(rawValue: pin["kind"] ?? "") ?? .text, pinned: true)
        }
    }

    /// API keys, tokens and secret lines copied from a terminal or a dashboard. Kept only with
    /// "Save API keys and tokens" on, masked, with their text in the Keychain.
    static func looksSecret(_ text: String) -> Bool {
        if text.contains("-----BEGIN") { return true }
        let oneLine = !text.contains("\n")
        if oneLine, !text.contains(" ") {
            let prefixes = ["sk-", "ghp_", "gho_", "ghu_", "ghs_", "github_pat_", "glpat-", "xoxb-", "xoxp-", "xoxa-", "AKIA", "ASIA", "AIza", "eyJ", "npm_", "pypi-",
                            "sk_live_", "sk_test_", "rk_live_", "rk_test_", "whsec_", "xapp-", "xoxe-", "xoxr-", "hf_", "ghr_", "shpat_", "shpss_", "dop_v1_", "SG."]
            if prefixes.contains(where: { text.hasPrefix($0) }) { return true }
            // One long unbroken run of mixed letters and digits is a generated key or password more often than not.
            let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-+/=.~")
            if text.count >= 32, text.count <= 512, text.unicodeScalars.allSatisfy(allowed.contains),
               !text.contains("://"), !text.hasPrefix("/"), !text.hasPrefix("~"),
               text.contains(where: \.isNumber), text.contains(where: \.isUppercase), text.contains(where: \.isLowercase),
               text.filter({ $0 == "." || $0 == "/" }).count <= 3 {
                return true
            }
        }
        // "Bearer …" headers and addresses with a password in them (postgres://user:pass@host).
        if oneLine {
            let lowered = text.lowercased()
            if lowered.hasPrefix("bearer ") || lowered.hasPrefix("authorization: ") { return true }
            if let scheme = text.range(of: "://"), let at = text.range(of: "@"), scheme.upperBound < at.lowerBound,
               text[scheme.upperBound..<at.lowerBound].contains(":"), !text[scheme.upperBound..<at.lowerBound].contains("/") {
                return true
            }
        }
        // NAME=value lines, like an .env file, where the name says it's secret.
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces).uppercased().replacingOccurrences(of: "EXPORT ", with: "")
            guard !name.contains(" "), !parts[1].trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if ["KEY", "TOKEN", "SECRET", "PASSWORD", "PASSWD"].contains(where: { name.contains($0) }) { return true }
        }
        return false
    }

    /// A copied link was just cleaned (the notch shows a small note).
    var onLinkCleaned: (() -> Void)?

    private var autoClear: DispatchWorkItem?

    /// "Empty the clipboard" setting: clears it a while after a copy, unless something newer was copied.
    private func scheduleAutoClear(after count: Int) {
        autoClear?.cancel()
        autoClear = nil
        let delay = Prefs.clipboardAutoClear
        guard delay > 0 else { return }
        let work = DispatchWorkItem { [weak self] in
            guard NSPasteboard.general.changeCount == count else { return }
            self?.clearSystemClipboard()
        }
        autoClear = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Empties the system clipboard without recording that as a new copy.
    func clearSystemClipboard() {
        NSPasteboard.general.clearContents()
        lastChangeCount = NSPasteboard.general.changeCount
    }

    private func poll() {
        let count = pasteboard.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        scheduleAutoClear(after: count)

        // "Clean copied links": a link you just copied loses its tracking tags before you paste it.
        // Skips password managers and anything they mark as concealed, like the history does.
        if Prefs.cleanLinks,
           Set((pasteboard.types ?? []).map(\.rawValue)).isDisjoint(with: Self.skippedTypes),
           !(NSWorkspace.shared.frontmostApplication?.bundleIdentifier).map(Prefs.clipboardIgnoredApps.contains).unwrapped,
           let text = pasteboard.string(forType: .string), let cleaned = LinkCleaner.clean(text) {
            pasteboard.clearContents()
            pasteboard.setString(cleaned, forType: .string)
            onLinkCleaned?()
            // The cleaned link arrives as a new copy on the next look, and goes into the history then.
            return
        }

        // Only reads the clipboard's contents when you have turned history on.
        guard Prefs.clipboardEnabled else {
            if entries.contains(where: { !$0.pinned }) {
                entries.removeAll { !$0.pinned }
                scheduleSave()
            }
            return
        }

        let types = Set((pasteboard.types ?? []).map(\.rawValue))
        guard types.isDisjoint(with: Self.skippedTypes) else { return }
        let front = NSWorkspace.shared.frontmostApplication
        if let id = front?.bundleIdentifier, Prefs.clipboardIgnoredApps.contains(id) { return }
        let app = front?.localizedName

        var entry: Entry
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            entry = Entry(text: urls.map(\.path).joined(separator: "\n"), date: Date(), sourceApp: app, kind: .file)
        } else if pasteboard.canReadItem(withDataConformingToTypes: [NSPasteboard.PasteboardType.png.rawValue, NSPasteboard.PasteboardType.tiff.rawValue]),
                  pasteboard.string(forType: .string) == nil, let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff),
                  let size = Self.pictureSize(data) {
            entry = Entry(text: "Image, \(Int(size.width)) by \(Int(size.height))", date: Date(), sourceApp: app, kind: .image, imageData: data)
            entry.isRaw = !Self.isPackedPicture(data)
        } else if let text = pasteboard.string(forType: .string) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, text.utf8.count <= Self.longestText else { return }
            let secret = Self.looksSecret(trimmed)
            if secret, !Prefs.clipboardSaveSecrets { return }
            entry = Entry(text: text, date: Date(), sourceApp: app, kind: secret ? .text : nil)
            entry.isSecret = secret
            if !secret {
                entry.rich = Rich(rtf: pasteboard.data(forType: .rtf), html: pasteboard.data(forType: .html))
            }
        } else {
            return
        }

        entry.sourceBundle = front?.bundleIdentifier
        add(entry)
        if entry.isRaw, let data = entry.imageData {
            // Packing a big screenshot takes a good part of a second. It's in the list already.
            let id = entry.id
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Self.picture(from: data)
                DispatchQueue.main.async { [weak self] in self?.packed(id, result) }
            }
        }
    }

    /// A copied picture is a PNG now, or turned out to be too big to keep.
    private func packed(_ id: UUID, _ png: Data?) {
        guard let index = entries.firstIndex(where: { $0.id == id && $0.isRaw }) else { return }
        guard let png else {
            entries.remove(at: index)
            return
        }
        var entry = entries[index]
        entry.imageData = png
        entry.isRaw = false
        // Only now does it show that it's the same as an earlier one.
        if let old = entries.firstIndex(where: { $0.id != id && $0.kind == .image && !$0.isRaw && $0.imageData?.count == png.count && $0.imageData == png }) {
            if entries[old].pinned {
                entries[old].copies += entry.copies
                entries[old].firstDate = entries[old].firstDate ?? entries[old].date
                entries[old].date = entry.date
                entries.remove(at: index)
                scheduleSave()
                return
            }
            entry.copies += entries[old].copies
            entry.firstDate = entries[old].firstDate ?? entries[old].date
            entry.imageText = entries[old].imageText
            entries[index] = entry
            entries.remove(at: old)
        } else {
            entries[index] = entry
        }
        scheduleSave()
        if entry.imageText == nil { recognizeText(entry) }
    }

    /// Something was copied: on top, or counted when it was there already.
    private func add(_ new: Entry) {
        var entry = new
        // Copying the same thing again moves it to the top and counts it, like Raycast.
        func same(_ old: Entry) -> Bool {
            guard old.kind == entry.kind else { return false }
            if entry.kind == .image { return old.imageData?.count == entry.imageData?.count && old.imageData == entry.imageData }
            return old.text == entry.text
        }
        if let index = entries.firstIndex(where: { $0.pinned && same($0) }) {
            entries[index].copies += 1
            entries[index].firstDate = entries[index].firstDate ?? entries[index].date
            entries[index].date = entry.date
            entries[index].rich = entry.rich
            scheduleSave()
            return
        }
        if let old = entries.first(where: { !$0.pinned && same($0) }) {
            entry.id = old.id
            entry.copies = old.copies + 1
            entry.firstDate = old.firstDate ?? old.date
            entry.imageText = old.imageText
            entries.removeAll { $0.id == old.id }
        }
        let isNewImage = entry.kind == .image && entry.imageText == nil && !entry.isRaw
        let firstUnpinned = entries.firstIndex { !$0.pinned } ?? entries.count
        entries.insert(entry, at: firstUnpinned)
        let unpinned = entries.filter { !$0.pinned }
        if unpinned.count > maxEntries, let last = unpinned.last {
            entries.removeAll { $0.id == last.id }
        }
        scheduleSave()
        if isNewImage { recognizeText(entry) }
    }

    /// The most a copied picture may take, as a PNG.
    private static let largestPicture = 8_000_000

    static func isPackedPicture(_ data: Data) -> Bool { data.count <= largestPicture && data.starts(with: [0x89, 0x50, 0x4E, 0x47]) }

    /// A copied picture as a PNG; nil when that is too big to keep.
    static func picture(from data: Data) -> Data? {
        if isPackedPicture(data) { return data }
        guard let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]), png.count <= largestPicture else { return nil }
        return png
    }

    /// In points, read from the first few bytes.
    static func pictureSize(_ data: Data) -> NSSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = about[kCGImagePropertyPixelWidth] as? Double, let height = about[kCGImagePropertyPixelHeight] as? Double else { return nil }
        let dpi = about[kCGImagePropertyDPIWidth] as? Double ?? 72, scale = dpi > 0 ? 72 / dpi : 1
        return NSSize(width: (width * scale).rounded(), height: (height * scale).rounded())
    }
}

/// Finds copies while you type. Texts are prepared once and searched as plain bytes, so a letter takes a moment
/// however long the history is.
enum ClipSearch {
    struct Prepared {
        let bytes: [UInt8]
        /// Letters in any order fit almost any long text, so that is only tried on the start: what a row shows.
        let start: Int

        init(_ text: String) {
            bytes = Array(ClipSearch.plain(text).utf8)
            start = min(bytes.count, 400)
        }
    }

    struct Query {
        let whole: [UInt8]
        /// The bytes of each letter: one in English, three in Chinese.
        let letters: [[UInt8]]

        init(_ text: String) {
            let plain = ClipSearch.plain(text)
            whole = Array(plain.utf8)
            letters = plain.filter { !$0.isWhitespace }.map { Array(String($0).utf8) }
        }
    }

    /// Small letters, and one way of writing accents: file names have "é" as e and an accent, the keyboard types it as one.
    private static func plain(_ text: String) -> String {
        let small = text.lowercased()
        return small.utf8.allSatisfy { $0 < 128 } ? small : small.precomposedStringWithCanonicalMapping
    }

    /// What was typed as it stands, the earlier the better; otherwise its letters in order, better side by side.
    static func score(_ text: Prepared, _ query: Query) -> Int? {
        guard !query.letters.isEmpty else { return 0 }
        return text.bytes.withUnsafeBufferPointer { hay in
            query.whole.withUnsafeBufferPointer { needle -> Int? in
                if let base = hay.baseAddress, let first = needle.baseAddress, let found = memmem(base, hay.count, first, needle.count) {
                    return 1_000 - UnsafeRawPointer(base).distance(to: UnsafeRawPointer(found))
                }
                var score = 0, at = 0, last = -1
                for letter in query.letters {
                    let size = letter.count
                    while at + size <= text.start, !(0..<size).allSatisfy({ hay[at + $0] == letter[$0] }) { at += 1 }
                    guard at + size <= text.start else { return nil }
                    score += last == at ? 5 : 1
                    at += size
                    last = at
                }
                return score
            }
        }
    }
}

/// The list for what is typed and picked. Worked out once, until that or the history changes.
@MainActor
final class ClipFilter {
    private var prepared: [UUID: (imageText: Int, text: ClipSearch.Prepared)] = [:]
    private var key: (version: Int, query: String, kind: ClipboardHistory.Kind?)?
    private var result: [ClipboardHistory.Entry] = []
    /// Goes up when the list is another one.
    private(set) var version = 0

    func list(_ clipboard: ClipboardHistory, query: String, kind: ClipboardHistory.Kind?) -> [ClipboardHistory.Entry] {
        let typed = query.trimmingCharacters(in: .whitespaces)
        if let key, key.version == clipboard.version, key.query == typed, key.kind == kind { return result }
        key = (clipboard.version, typed, kind)
        version += 1
        // What was deleted is forgotten here too.
        if prepared.count > clipboard.entries.count {
            let ids = Set(clipboard.entries.map(\.id))
            prepared = prepared.filter { ids.contains($0.key) }
        }
        var list = clipboard.ordered
        if let kind { list = list.filter { $0.kind == kind } }
        guard !typed.isEmpty else {
            result = list
            return result
        }
        let wanted = ClipSearch.Query(typed)
        var found: [(entry: ClipboardHistory.Entry, score: Int)] = []
        for entry in list {
            if let score = ClipSearch.score(text(of: entry), wanted) { found.append((entry, score)) }
        }
        result = found.enumerated().sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }.map(\.element.entry)
        return result
    }

    private func text(of entry: ClipboardHistory.Entry) -> ClipSearch.Prepared {
        let imageText = entry.imageText?.utf8.count ?? 0
        if let known = prepared[entry.id], known.imageText == imageText { return known.text }
        let text = ClipSearch.Prepared(entry.searchText)
        prepared[entry.id] = (imageText, text)
        return text
    }

    /// Gets the texts ready while the window opens, so the first letter is as quick as the rest.
    func warmUp(_ clipboard: ClipboardHistory) {
        let entries = clipboard.entries, known = Set(prepared.keys)
        let gone = known.subtracting(entries.map(\.id))
        gone.forEach { prepared[$0] = nil }
        let missing = entries.filter { !known.contains($0.id) }
        guard !missing.isEmpty else { return }
        Task.detached(priority: .userInitiated) { [weak self] in
            let ready = missing.map { ($0.id, $0.imageText?.utf8.count ?? 0, ClipSearch.Prepared($0.searchText)) }
            await self?.keep(ready)
        }
    }

    private func keep(_ ready: [(UUID, Int, ClipSearch.Prepared)]) {
        for (id, imageText, text) in ready where prepared[id] == nil { prepared[id] = (imageText, text) }
    }
}

// MARK: Sample data for rendered screenshots

extension ClipboardHistory {
    func preview(_ sample: [Entry]) { entries = sample }
}

/// A global shortcut stored as "keyCode:carbonModifiers".
struct HotKeySpec: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    var title: String {
        var parts = ""
        if modifiers & UInt32(controlKey) != 0 { parts += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { parts += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { parts += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { parts += "⌘" }
        return parts + Self.keyName(keyCode)
    }

    var stored: String { "\(keyCode):\(modifiers)" }

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init?(stored: String) {
        let parts = stored.split(separator: ":").compactMap { UInt32($0) }
        guard parts.count == 2 else { return nil }
        self.init(keyCode: parts[0], modifiers: parts[1])
    }

    /// From a key press in the recorder; needs at least one of Control, Option or Command.
    init?(event: NSEvent) {
        let flags = event.modifierFlags
        var mods: UInt32 = 0
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        guard mods & UInt32(controlKey | optionKey | cmdKey) != 0 else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: mods)
    }

    static let clipboardDefault = HotKeySpec(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey))

    private static func keyName(_ code: UInt32) -> String {
        let names: [Int: String] = [
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E", kVK_ANSI_F: "F",
            kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
            kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R",
            kVK_ANSI_S: "S", kVK_ANSI_T: "T", kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
            kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z", kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
            kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
            kVK_Space: "Space", kVK_Return: "Return", kVK_ANSI_Grave: "`", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
            kVK_ANSI_Slash: "/", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_LeftBracket: "[",
            kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
        ]
        return names[Int(code)] ?? "Key \(code)"
    }
}

/// A color copied as text: #RGB, #RRGGBB, #RRGGBBAA, or rgb()/rgba() with 0 to 255 values.
struct ClipboardColor {
    let red: Double, green: Double, blue: Double, alpha: Double

    init?(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasPrefix("#") {
            var hex = String(text.dropFirst())
            guard [3, 6, 8].contains(hex.count), hex.allSatisfy(\.isHexDigit) else { return nil }
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard let value = UInt64(hex, radix: 16) else { return nil }
            if hex.count == 8 {
                red = Double((value >> 24) & 0xFF) / 255; green = Double((value >> 16) & 0xFF) / 255
                blue = Double((value >> 8) & 0xFF) / 255; alpha = Double(value & 0xFF) / 255
            } else {
                red = Double((value >> 16) & 0xFF) / 255; green = Double((value >> 8) & 0xFF) / 255
                blue = Double(value & 0xFF) / 255; alpha = 1
            }
            return
        }
        guard text.hasPrefix("rgb"), let open = text.firstIndex(of: "("), text.hasSuffix(")") else { return nil }
        let inner = text[text.index(after: open)..<text.index(before: text.endIndex)]
        let parts = inner.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" }).compactMap { Double($0) }
        guard parts.count == 3 || parts.count == 4, parts.prefix(3).allSatisfy({ (0...255).contains($0) }) else { return nil }
        red = parts[0] / 255; green = parts[1] / 255; blue = parts[2] / 255
        alpha = parts.count == 4 ? min(max(parts[3] > 1 ? parts[3] / 100 : parts[3], 0), 1) : 1
    }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

    var hex: String {
        String(format: "#%02X%02X%02X", Int(round(red * 255)), Int(round(green * 255)), Int(round(blue * 255)))
    }

    var rgb: String { "rgb(\(Int(round(red * 255))), \(Int(round(green * 255))), \(Int(round(blue * 255))))" }

    var hsl: String {
        let maxV = max(red, green, blue), minV = min(red, green, blue)
        let l = (maxV + minV) / 2
        var h = 0.0, sat = 0.0
        if maxV != minV {
            let d = maxV - minV
            sat = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
            if maxV == red { h = (green - blue) / d + (green < blue ? 6 : 0) }
            else if maxV == green { h = (blue - red) / d + 2 }
            else { h = (red - green) / d + 4 }
            h /= 6
        }
        return "hsl(\(Int(round(h * 360))), \(Int(round(sat * 100)))%, \(Int(round(l * 100)))%)"
    }
}

extension HotKeySpec {
    /// Posted while a shortcut is being recorded (object: true) and when it's done (false), so the
    /// current shortcut doesn't fire while you press the new one.
    static let recording = Notification.Name("GoldenNotchHotKeyRecording")
}

extension ClipboardHistory {
    /// "sk-ant-••••••••3f9Q" for a key, "OPENAI_API_KEY=••••••••" for an .env line, "Private key" for a PEM block.
    static func mask(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("-----BEGIN") { return "Private key" }
        let lines = trimmed.split(separator: "\n")
        if lines.contains(where: { $0.contains("=") }) {
            let shown = lines.prefix(3).map { line -> String in
                let parts = line.split(separator: "=", maxSplits: 1)
                return parts.count == 2 ? "\(parts[0].trimmingCharacters(in: .whitespaces))=••••••••" : "••••••••"
            }
            return shown.joined(separator: "  ") + (lines.count > 3 ? "  +\(lines.count - 3) more" : "")
        }
        guard trimmed.count >= 16 else { return "••••••••" }
        let head = trimmed.prefix(min(7, trimmed.count / 5))
        return "\(head)••••••••\(trimmed.suffix(4))"
    }
}
