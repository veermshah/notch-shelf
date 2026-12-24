import AppKit

/// Shows files as they download. Browsers, the App Store and AirDrop publish how far along a file is, the
/// same way Finder gets the little bar on its icon; files that don't publish anything (Firefox) are spotted by the
/// temporary name they have until they are finished. Only the Downloads folder is watched, only on this Mac,
/// and only if you turn it on, because macOS asks for your permission to look in that folder.
final class DownloadWatcher: ObservableObject {
    static let shared = DownloadWatcher()

    struct Item: Equatable, Identifiable {
        /// The finished file's name, which stays the same while the temporary file is renamed.
        var name: String
        /// 0 to 1, or nil when the app doesn't say how big the file is.
        var fraction: Double?
        var id: String { name }
    }

    @Published private(set) var items: [Item] = []
    /// Called on the main thread when a file has finished downloading.
    var onFinish: ((URL) -> Void)?

    /// macOS (or you) said no to looking in the folder.
    @Published private(set) var isDenied = false

    private var folder: URL?
    private var isStarting = false
    private var subscriber: Any?
    private var watcher: DispatchSourceFileSystemObject?
    private var published: [ObjectIdentifier: Told] = [:]
    /// Unfinished files seen in the folder, by their finished name, and when each last grew.
    private var partial: [String: Date] = [:]
    /// What was just announced, because a browser's own word and the folder can both say so.
    private var announced: [String: Date] = [:]
    private var scanTimer: Timer?
    private let queue = DispatchQueue(label: "com.goldennotch.downloads", qos: .utility)

    /// A file nothing has been written to for this long was paused or given up on, so it isn't shown.
    static let quiet: TimeInterval = 60

    private final class Told {
        let name: String
        let url: URL
        var fraction: Double
        var observation: NSKeyValueObservation?
        init(name: String, url: URL, fraction: Double) {
            self.name = name
            self.url = url
            self.fraction = fraction
        }
    }

    func update() {
        let wanted = Prefs.downloads && !SnapshotMode.isActive
        if wanted, folder == nil { start() } else if !wanted, folder != nil { stop() }
    }

    private func start() {
        guard !isStarting, let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        isStarting = true
        // The first look makes macOS ask for permission and waits for your answer, so it can't be on the main thread.
        queue.async { [weak self] in
            let seen = Self.look(in: downloads)
            let handle = seen == nil ? -1 : open(downloads.path, O_EVTONLY)
            DispatchQueue.main.async {
                guard let self else {
                    if handle >= 0 { close(handle) }
                    return
                }
                self.isStarting = false
                if self.isDenied != (seen == nil) { self.isDenied = seen == nil }
                guard let seen, Prefs.downloads else {
                    if handle >= 0 { close(handle) }
                    return
                }
                self.watch(downloads, handle: handle, seen: seen)
            }
        }
    }

    private func watch(_ downloads: URL, handle: Int32, seen: Seen) {
        folder = downloads
        subscriber = Progress.addSubscriber(forFileURL: downloads) { [weak self] progress in
            // Called once for each file that starts, on whatever thread the news arrived.
            guard let url = progress.fileURL else { return nil }
            DispatchQueue.main.async { self?.began(progress, url) }
            return { DispatchQueue.main.async { self?.ended(progress) } }
        }
        if handle >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: .write, queue: .main)
            source.setEventHandler { [weak self] in self?.scan(after: 0.4) }
            source.setCancelHandler { close(handle) }
            source.resume()
            watcher = source
        }
        partial = seen.unfinished
        refresh()
        Log.info("downloads", "Watching the Downloads folder")
    }

    private func stop() {
        if let subscriber { Progress.removeSubscriber(subscriber) }
        subscriber = nil
        watcher?.cancel()
        watcher = nil
        scanTimer?.invalidate()
        scanTimer = nil
        published = [:]
        partial = [:]
        announced = [:]
        folder = nil
        items = []
    }

    // MARK: Files that say how far along they are

    private func began(_ progress: Progress, _ url: URL) {
        guard folder != nil else { return }
        let entry = Told(name: Self.finishedName(url.lastPathComponent), url: url, fraction: progress.fractionCompleted)
        published[ObjectIdentifier(progress)] = entry
        entry.observation = progress.observe(\.fractionCompleted) { [weak self, weak entry] progress, _ in
            let fraction = progress.fractionCompleted
            DispatchQueue.main.async {
                guard let self, let entry, Self.isWorthShowing(from: entry.fraction, to: fraction) else { return }
                entry.fraction = fraction
                self.refresh()
            }
        }
        refresh()
    }

    private func ended(_ progress: Progress) {
        guard let entry = published.removeValue(forKey: ObjectIdentifier(progress)) else { return }
        entry.observation?.invalidate()
        // The file may only get its final name a moment after the browser stops talking about it.
        if progress.isFinished || entry.fraction >= 0.999, !progress.isCancelled, !finished(entry.name) { partial[entry.name] = Date() }
        refresh()
        scan(after: 0.4)
    }

    /// Whole percents are all the notch can show, so smaller steps don't redraw anything.
    static func isWorthShowing(from old: Double, to new: Double) -> Bool {
        Int(old * 100) != Int(new * 100)
    }

    // MARK: Files that don't

    struct Seen {
        var names: Set<String>
        var unfinished: [String: Date]
    }

    /// What is in the folder, or nil if macOS doesn't allow looking.
    private static func look(in folder: URL) -> Seen? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        var unfinished: [String: Date] = [:]
        for name in names where finishedName(name) != name {
            let grew = (try? folder.appendingPathComponent(name).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            unfinished[finishedName(name)] = max(grew, unfinished[finishedName(name)] ?? .distantPast)
        }
        return Seen(names: Set(names), unfinished: unfinished)
    }

    /// Several changes come at once when a download starts or ends; look once they have settled.
    private func scan(after delay: TimeInterval) {
        scanTimer?.invalidate()
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.scan() }
        timer.tolerance = delay / 4
        RunLoop.main.add(timer, forMode: .common)
        scanTimer = timer
    }

    private func scan() {
        scanTimer = nil
        guard let folder else { return }
        queue.async { [weak self] in
            guard let seen = Self.look(in: folder) else { return }
            DispatchQueue.main.async { self?.compare(with: seen) }
        }
    }

    private func compare(with seen: Seen) {
        guard folder != nil else { return }
        let told = Set(published.values.map(\.name))
        var next = seen.unfinished
        for (name, grew) in partial where next[name] == nil {
            // Still being reported on: its own report says when it is done.
            if told.contains(name) { next[name] = grew } else { finished(name) }
        }
        partial = next
        refresh()
    }

    private static let temporaryEndings = ["crdownload", "download", "part", "partial", "opdownload", "fdmdownload", "aria2"]

    /// "Film.mp4.crdownload" becomes "Film.mp4". Chrome's "Unconfirmed 81234.crdownload" has no name yet.
    static func finishedName(_ name: String) -> String {
        let parts = name as NSString
        guard temporaryEndings.contains(parts.pathExtension.lowercased()) else { return name }
        let base = parts.deletingPathExtension
        return base.hasPrefix("Unconfirmed ") || base.isEmpty ? "Download" : base
    }

    // MARK: Showing them

    private func refresh() {
        let told = published.values.map { Item(name: $0.name, fraction: $0.fraction > 0 ? $0.fraction : nil) }
        let growing = Self.growing(partial, now: Date()).subtracting(told.map(\.name))
        let list = (told + growing.map { Item(name: $0, fraction: nil) }).sorted { $0.name < $1.name }
        if items != list { items = list }
        // Nothing says when a file stops growing, so look again now and then while one is shown.
        if !growing.isEmpty, scanTimer == nil { scan(after: 20) }
    }

    /// The unfinished files something was written to lately. Old leftovers and paused downloads aren't news.
    static func growing(_ partial: [String: Date], now: Date) -> Set<String> {
        Set(partial.filter { now.timeIntervalSince($0.value) < quiet }.keys)
    }

    /// Announces the finished file. False when it isn't there (yet).
    @discardableResult
    private func finished(_ name: String) -> Bool {
        guard let folder else { return false }
        let now = Date()
        announced = announced.filter { now.timeIntervalSince($0.value) < 10 }
        for candidate in Self.finalNames(name) where announced[candidate] == nil {
            let url = folder.appendingPathComponent(candidate)
            guard let values = try? url.resourceValues(forKeys: [.attributeModificationDateKey]) else { continue }
            // A guessed name could be an older file's; the one that just arrived changed just now.
            if candidate != name, now.timeIntervalSince(values.attributeModificationDate ?? .distantPast) > 60 { continue }
            announced[candidate] = now
            partial[name] = nil
            onFinish?(url)
            return true
        }
        return false
    }

    /// What the finished file may be called. Firefox puts eight random characters in the temporary name:
    /// "Film.Xy12AbCd.mp4.part" becomes "Film.mp4".
    static func finalNames(_ name: String) -> [String] {
        let plain = name.replacingOccurrences(of: #"^(.+)\.[A-Za-z0-9_-]{8}(\.[^.]+)$"#, with: "$1$2", options: .regularExpression)
        return plain == name ? [name] : [name, plain]
    }

    /// The closed notch: how far along everything is together, or just that something is downloading.
    static func activity(for items: [Item]) -> NotchActivity? {
        guard !items.isEmpty else { return nil }
        let known = items.compactMap(\.fraction)
        let together = known.count == items.count ? known.reduce(0, +) / Double(known.count) : nil
        let text = together.map { "\(Int(($0 * 100).rounded(.down)))%" } ?? (items.count == 1 ? "Loading" : "\(items.count) files")
        return NotchActivity(symbol: "arrow.down.to.line", text: text, tint: .blue, wide: true, level: together, kind: .downloads)
    }
}

// MARK: Sample data for rendered screenshots

extension DownloadWatcher {
    func preview(_ list: [Item]) { items = list }
}
