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

    private var folder: URL?
    private var subscriber: Any?
    private var watcher: DispatchSourceFileSystemObject?
    private var published: [ObjectIdentifier: Published] = [:]
    /// Unfinished files seen in the folder, by their finished name.
    private var partial: Set<String> = []
    private var scanTimer: Timer?

    private final class Published {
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
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        folder = downloads
        subscriber = Progress.addSubscriber(forFileURL: downloads) { [weak self] progress in
            // Called once for each file that starts, on whatever thread the news arrived.
            guard let url = progress.fileURL else { return nil }
            DispatchQueue.main.async { self?.began(progress, url) }
            return { DispatchQueue.main.async { self?.ended(progress) } }
        }
        let handle = open(downloads.path, O_EVTONLY)
        if handle >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: .write, queue: .main)
            source.setEventHandler { [weak self] in self?.scanSoon() }
            source.setCancelHandler { close(handle) }
            source.resume()
            watcher = source
        }
        // What is already half downloaded isn't news.
        partial = Self.unfinished(in: names(in: downloads))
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
        partial = []
        folder = nil
        items = []
    }

    // MARK: Files that say how far along they are

    private func began(_ progress: Progress, _ url: URL) {
        guard folder != nil else { return }
        let entry = Published(name: Self.finishedName(url.lastPathComponent), url: url, fraction: progress.fractionCompleted)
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
        partial.remove(entry.name)
        if progress.isFinished || entry.fraction >= 0.999, !progress.isCancelled { finished(entry.name) }
        refresh()
    }

    /// Whole percents are all the notch can show, so smaller steps don't redraw anything.
    static func isWorthShowing(from old: Double, to new: Double) -> Bool {
        Int(old * 100) != Int(new * 100)
    }

    // MARK: Files that don't

    private func names(in folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    /// Several changes come at once when a download starts or ends; look once they have settled.
    private func scanSoon() {
        scanTimer?.invalidate()
        let timer = Timer(timeInterval: 0.4, repeats: false) { [weak self] _ in self?.scan() }
        RunLoop.main.add(timer, forMode: .common)
        scanTimer = timer
    }

    private func scan() {
        guard let folder else { return }
        let names = self.names(in: folder)
        let now = Self.unfinished(in: names)
        let told = Set(published.values.map(\.name))
        for name in partial.subtracting(now) where !told.contains(name) && names.contains(name) { finished(name) }
        if now != partial {
            partial = now
            refresh()
        }
    }

    /// The finished names of the files still being downloaded.
    static func unfinished(in names: [String]) -> Set<String> {
        Set(names.filter { finishedName($0) != $0 }.map(finishedName))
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
        var list = published.values.map { Item(name: $0.name, fraction: $0.fraction > 0 ? $0.fraction : nil) }
        let told = Set(list.map(\.name))
        list += partial.subtracting(told).map { Item(name: $0, fraction: nil) }
        list.sort { $0.name < $1.name }
        if items != list { items = list }
    }

    private func finished(_ name: String) {
        guard let folder else { return }
        let url = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        onFinish?(url)
    }

    /// The closed notch: how far along everything is together, or just that something is downloading.
    static func activity(for items: [Item]) -> NotchActivity? {
        guard !items.isEmpty else { return nil }
        let known = items.compactMap(\.fraction)
        let together = known.count == items.count ? known.reduce(0, +) / Double(known.count) : nil
        let text = together.map { "\(Int(($0 * 100).rounded(.down)))%" } ?? (items.count == 1 ? "Loading" : "\(items.count) files")
        return NotchActivity(symbol: "arrow.down.circle.fill", text: text, tint: .blue, wide: true, level: together, kind: .downloads)
    }
}

// MARK: Sample data for rendered screenshots

extension DownloadWatcher {
    func preview(_ list: [Item]) { items = list }
}
