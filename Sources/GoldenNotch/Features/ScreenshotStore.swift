import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Your recent screenshots, read from the folder macOS saves them to (Screenshot app, Options, Save to;
/// the Desktop unless you changed it). Finds them whether or not they were also copied to the clipboard.
/// Only looks at that folder, and only on this Mac. Starts at launch while the Screenshots tab is shown,
/// so a new screenshot can pop up in the notch.
final class ScreenshotStore: ObservableObject {
    static let shared = ScreenshotStore()

    struct Shot: Identifiable, Equatable {
        let url: URL
        let date: Date
        var id: URL { url }
        var name: String { url.deletingPathExtension().lastPathComponent }
    }

    @Published private(set) var shots: [Shot] = []
    @Published private(set) var folder: URL = ScreenshotStore.saveFolder()
    @Published private(set) var cantRead = false
    /// The Screenshot app is set to put screenshots on the clipboard instead of saving files.
    @Published private(set) var savesToClipboard = false

    /// Called on the main thread for a screenshot taken while GoldenNotch is running.
    var onNewShot: ((Shot) -> Void)?
    private var newestSeen: Date?

    private let queue = DispatchQueue(label: "goldennotch.screenshots", qos: .utility)
    private var watcher: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private let thumbnails = NSCache<NSURL, NSImage>()
    private var started = false

    static let limit = 30
    private static let imageTypes: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "gif", "pdf"]

    /// Starts watching, or looks again (the save folder may have changed in the Screenshot app).
    func start() {
        thumbnails.countLimit = 60
        savesToClipboard = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "target") == "clipboard"
        let current = Self.saveFolder()
        if started, current == folder { scan(); return }
        started = true
        Self.cleanRedactedCopies()
        Self.cleanOriginals()
        folder = current
        watch(current)
        scan()
    }

    // MARK: Actions

    func copy(_ shot: Shot) {
        let board = NSPasteboard.general
        board.clearContents()
        var objects: [NSPasteboardWriting] = []
        if let image = NSImage(contentsOf: shot.url) { objects.append(image) }
        objects.append(shot.url as NSURL)
        board.writeObjects(objects)
    }

    func reveal(_ shot: Shot) {
        NSWorkspace.shared.activateFileViewerSelecting([shot.url])
    }

    func open(_ shot: Shot) {
        NSWorkspace.shared.open(shot.url)
    }

    func openFolder() {
        NSWorkspace.shared.open(folder)
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Looks again after the person allowed access in System Settings.
    func retry() {
        watch(folder)
        scan()
    }

    func thumbnail(for shot: Shot, completion: @escaping (NSImage?) -> Void) {
        if let cached = thumbnails.object(forKey: shot.url as NSURL) { completion(cached); return }
        queue.async { [weak self] in
            let image = Self.makeThumbnail(shot.url, maxPixels: 360)
            if let image { self?.thumbnails.setObject(image, forKey: shot.url as NSURL) }
            DispatchQueue.main.async { completion(image) }
        }
    }

    func forgetThumbnail(_ shot: Shot) {
        thumbnails.removeObject(forKey: shot.url as NSURL)
        objectWillChange.send()
    }

    // MARK: Finding them

    /// Where macOS saves screenshots: the screencapture "location" setting, or the Desktop.
    static func saveFolder() -> URL {
        let fm = FileManager.default
        if let stored = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !stored.isEmpty {
            let url = URL(fileURLWithPath: (stored as NSString).expandingTildeInPath, isDirectory: true)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { return url }
        }
        return fm.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    /// The name screenshots start with ("Screenshot" unless changed with `defaults write com.apple.screencapture name`).
    private static func namePrefixes() -> [String] {
        var prefixes = ["Screenshot", "Screen Shot", "CleanShot"]
        if let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "name"), !custom.isEmpty {
            prefixes.insert(custom, at: 0)
        }
        return prefixes
    }

    private func watch(_ folder: URL) {
        watcher?.cancel()
        watcher = nil
        let fd = Darwin.open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: queue)
        source.setEventHandler { [weak self] in
            DispatchQueue.main.async { self?.scheduleScan() }
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        watcher = source
    }

    /// Screenshots are written under a hidden name and renamed when done, so wait a moment.
    private func scheduleScan() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func scan() {
        let folder = self.folder
        queue.async { [weak self] in
            let fm = FileManager.default
            let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey, .isRegularFileKey]
            guard let urls = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
                DispatchQueue.main.async { self?.cantRead = true; self?.shots = [] }
                return
            }
            let prefixes = Self.namePrefixes()
            let found: [Shot] = urls.compactMap { url in
                guard Self.imageTypes.contains(url.pathExtension.lowercased()) else { return nil }
                let values = try? url.resourceValues(forKeys: Set(keys))
                guard values?.isRegularFile == true else { return nil }
                let name = url.lastPathComponent
                guard Self.isScreenCapture(url) || prefixes.contains(where: { name.hasPrefix($0) }) else { return nil }
                return Shot(url: url, date: values?.creationDate ?? values?.contentModificationDate ?? .distantPast)
            }
            let recent = Array(found.sorted { $0.date > $1.date }.prefix(Self.limit))
            DispatchQueue.main.async {
                guard let self else { return }
                self.cantRead = false
                if self.shots != recent { self.shots = recent }
                // Pop up the newest one if it was just taken (not on the first look at the folder).
                if let newest = recent.first {
                    if let seen = self.newestSeen, newest.date > seen, Date().timeIntervalSince(newest.date) < 60 {
                        // Cover private text in the new file first, so what pops up is already safe.
                        self.redactOnCapture(newest) { [weak self] changed in
                            if changed { self?.forgetThumbnail(newest) }
                            self?.onNewShot?(newest)
                        }
                    }
                    self.newestSeen = max(self.newestSeen ?? .distantPast, newest.date)
                } else if self.newestSeen == nil {
                    self.newestSeen = Date()
                }
            }
        }
    }

    /// macOS tags its screenshots with this Spotlight attribute, whatever the file is called.
    private static func isScreenCapture(_ url: URL) -> Bool {
        url.withUnsafeFileSystemRepresentation { path -> Bool in
            guard let path else { return false }
            return getxattr(path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
        }
    }

    private static func makeThumbnail(_ url: URL, maxPixels: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}

// MARK: Taking a screenshot

/// One-click screenshots with macOS's own tool, so there's no shortcut to remember.
enum ScreenshotTaker {
    enum Mode { case area, areaToClipboard, window, options }

    /// Starts macOS's capture. The picture is saved where your screenshots normally go
    /// (or copied, for the clipboard mode), exactly as with Command-Shift-4.
    static func take(_ mode: Mode) {
        // Let the notch close first, so it isn't in the way of the crosshair.
        NotificationCenter.default.post(name: .notchDismiss, object: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if mode == .options {
                // The Screenshot toolbar (Command-Shift-5): record, timer, where to save.
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"))
                return
            }
            var arguments = ["-i"]
            if mode == .window { arguments.append("-W") }
            if mode == .areaToClipboard {
                arguments.append("-c")
            } else {
                let stamp = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash))
                    + " at " + Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits)).replacingOccurrences(of: ":", with: ".")
                let file = ScreenshotStore.saveFolder().appendingPathComponent("Screenshot \(stamp).png")
                arguments.append(file.path)
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = arguments
            do {
                try process.run()
                Log.info("screenshot", "Capture started")
            } catch {
                Log.error("screenshot", "Couldn't start screencapture: \(error.localizedDescription)")
            }
        }
    }
}
