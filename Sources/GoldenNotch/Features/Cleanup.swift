import AppKit
import SwiftUI

/// Uninstall an app with the files it left behind, and clear out caches and logs. Nothing is deleted
/// outright: what you tick is moved to the Trash, so it can be put back until you empty it.
enum Cleanup {
    struct Item: Identifiable, Equatable {
        var id: String { url.path }
        let url: URL
        let kind: String
        var bytes: Int64 = 0
        var picked = false
    }

    /// Why an app can't be uninstalled here, or nil when it can.
    static func refusal(appURL: URL, bundleID: String?, ownBundleID: String? = Bundle.main.bundleIdentifier) -> String? {
        if appURL.path.hasPrefix("/System/") { return "This app is part of macOS." }
        guard let bundleID, !bundleID.isEmpty else { return "This app has no identifier, so its files can't be matched safely." }
        if bundleID.hasPrefix("com.apple.") { return "This is an Apple app; macOS manages it." }
        if bundleID == ownBundleID { return "That's GoldenNotch itself." }
        return nil
    }

    /// Files and folders in the Library that belong to an app, matched by its exact identifier (and, in two
    /// places apps name by hand, its exact name). Never a partial match, so another app's files can't be caught.
    static func leftovers(bundleID: String, appName: String, library: URL) -> [Item] {
        var candidates: [(String, String)] = [
            ("Application Support/\(bundleID)", "Support files"),
            ("Caches/\(bundleID)", "Cache"),
            ("HTTPStorages/\(bundleID)", "Cache"),
            ("WebKit/\(bundleID)", "Cache"),
            ("Preferences/\(bundleID).plist", "Preferences"),
            ("Containers/\(bundleID)", "Container"),
            ("Saved Application State/\(bundleID).savedState", "Window state"),
            ("Cookies/\(bundleID).binarycookies", "Cookies"),
            ("Logs/\(bundleID)", "Logs"),
            ("LaunchAgents/\(bundleID).plist", "Startup item"),
        ]
        // A plain name is only trusted when it is specific enough not to be a shared folder.
        if appName.count >= 4, !appName.contains("/"), !appName.hasPrefix(".") {
            candidates += [("Application Support/\(appName)", "Support files"), ("Logs/\(appName)", "Logs")]
        }
        let fm = FileManager.default
        return candidates.compactMap { path, kind in
            let url = library.appendingPathComponent(path)
            return fm.fileExists(atPath: url.path) ? Item(url: url, kind: kind) : nil
        }
    }

    /// Cache and log folders, one entry each, biggest first once sized. Apple's own are left out.
    static func junk(library: URL) -> [Item] {
        let fm = FileManager.default
        var items: [Item] = []
        for (folder, kind) in [("Caches", "Cache"), ("Logs", "Logs")] {
            let base = library.appendingPathComponent(folder)
            for name in (try? fm.contentsOfDirectory(atPath: base.path)) ?? [] where !name.hasPrefix(".") && !name.hasPrefix("com.apple.") && name != "GoldenNotch" {
                items.append(Item(url: base.appendingPathComponent(name), kind: kind))
            }
        }
        return items
    }

    static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isFolder) else { return 0 }
        if !isFolder.boolValue {
            return Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
        }
        var total: Int64 = 0
        let walker = fm.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey], options: [], errorHandler: { _, _ in true })
        while let file = walker?.nextObject() as? URL {
            let values = try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true { total += Int64(values?.totalFileAllocatedSize ?? 0) }
        }
        return total
    }

    /// Moves each item to the Trash. Returns how many went and the first problem, if any.
    static func trash(_ urls: [URL]) -> (moved: Int, problem: String?) {
        var moved = 0
        var problem: String?
        for url in urls {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                moved += 1
            } catch {
                if problem == nil { problem = "\(url.lastPathComponent): \(error.localizedDescription)" }
            }
        }
        return (moved, problem)
    }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static var library: URL { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library") }

    /// Apps you could uninstall: /Applications and ~/Applications, one level deep.
    static func installedApps() -> [(name: String, url: URL, bundleID: String?)] {
        let folders = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications")]
        var found: [(String, URL, String?)] = []
        for folder in folders {
            for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "app" {
                found.append((url.deletingPathExtension().lastPathComponent, url, Bundle(url: url)?.bundleIdentifier))
            }
        }
        return found.sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
    }
}

@MainActor
final class CleanupModel: ObservableObject {
    enum Mode: String, CaseIterable { case uninstall = "Uninstall an App", junk = "Caches and Logs" }

    @Published var mode: Mode = .uninstall
    @Published var apps: [(name: String, url: URL, bundleID: String?)] = []
    @Published var filter = ""
    @Published var picked: URL?
    @Published var items: [Cleanup.Item] = []
    @Published var message: String?
    @Published var busy = false
    private var generation = 0

    var pickedBytes: Int64 { items.filter(\.picked).reduce(0) { $0 + $1.bytes } }
    var shownApps: [(name: String, url: URL, bundleID: String?)] {
        filter.isEmpty ? apps : apps.filter { $0.name.localizedCaseInsensitiveContains(filter) }
    }

    func load() {
        apps = Cleanup.installedApps()
        if mode == .junk { showJunk() }
    }

    func choose(_ app: (name: String, url: URL, bundleID: String?)) {
        picked = app.url
        message = Cleanup.refusal(appURL: app.url, bundleID: app.bundleID)
        guard message == nil, let bundleID = app.bundleID else {
            items = []
            return
        }
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty == false {
            message = "\(app.name) is open. Quit it first."
            items = []
            return
        }
        // The app itself is ticked; what it left behind is yours to choose.
        var list = [Cleanup.Item(url: app.url, kind: "The app", picked: true)]
        list += Cleanup.leftovers(bundleID: bundleID, appName: app.name, library: Cleanup.library)
        measure(list)
    }

    func showJunk() {
        picked = nil
        message = nil
        measure(Cleanup.junk(library: Cleanup.library), sortBySize: true)
    }

    private func measure(_ list: [Cleanup.Item], sortBySize: Bool = false) {
        generation += 1
        let mine = generation
        items = list
        busy = true
        Task.detached(priority: .userInitiated) {
            var sized = list
            for index in sized.indices { sized[index].bytes = Cleanup.size(of: sized[index].url) }
            if sortBySize { sized.sort { $0.bytes > $1.bytes } }
            let result = sized
            await MainActor.run {
                guard self.generation == mine else { return }
                // Keep any ticks made while sizes were being worked out.
                let ticked = Set(self.items.filter(\.picked).map(\.id))
                self.items = result.map { item in
                    var copy = item
                    copy.picked = ticked.contains(item.id)
                    return copy
                }
                self.busy = false
            }
        }
    }

    func moveToTrash() {
        let chosen = items.filter(\.picked)
        guard !chosen.isEmpty else { return }
        let result = Cleanup.trash(chosen.map(\.url))
        Log.info("cleanup", "Moved \(result.moved) of \(chosen.count) items to the Trash (\(Cleanup.format(chosen.reduce(0) { $0 + $1.bytes })))")
        items.removeAll { item in chosen.contains(item) && !FileManager.default.fileExists(atPath: item.url.path) }
        message = result.problem.map { "Some items couldn't be moved. \($0)" } ?? "Moved \(result.moved) to the Trash. Empty the Trash to free the space."
        if mode == .uninstall { apps = Cleanup.installedApps() }
    }
}

struct CleanupView: View {
    @StateObject private var model = CleanupModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $model.mode) {
                ForEach(CleanupModel.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: model.mode) { mode in
                if mode == .junk { model.showJunk() } else {
                    model.items = []
                    model.message = nil
                }
            }

            HStack(alignment: .top, spacing: 12) {
                if model.mode == .uninstall {
                    VStack(spacing: 6) {
                        TextField("Find an app", text: $model.filter)
                            .textFieldStyle(.roundedBorder)
                        List(model.shownApps, id: \.url) { app in
                            Button { model.choose(app) } label: {
                                HStack(spacing: 8) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                        .resizable()
                                        .frame(width: 20, height: 20)
                                    Text(app.name).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(model.picked == app.url ? Color.accentColor.opacity(0.25) : Color.clear)
                        }
                    }
                    .frame(width: 220)
                }
                VStack(alignment: .leading, spacing: 8) {
                    if model.items.isEmpty {
                        Text(model.message ?? (model.mode == .uninstall ? "Pick an app to see what it would remove." : "Nothing found."))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List($model.items) { $item in
                            Toggle(isOn: $item.picked) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.url.lastPathComponent).lineLimit(1)
                                        Text("\(item.kind) · \(item.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text(model.busy && item.bytes == 0 ? "…" : Cleanup.format(item.bytes))
                                        .font(.callout.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .contextMenu {
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                            }
                        }
                        if let message = model.message {
                            Text(message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Text(model.mode == .junk
                             ? "Apps rebuild caches as they need them; the first launch after may be slower."
                             : "Only files named exactly after the app are listed.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Move \(Cleanup.format(model.pickedBytes)) to Trash") { model.moveToTrash() }
                            .disabled(model.items.allSatisfy { !$0.picked } || model.busy)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 720, height: 460)
        .onAppear { model.load() }
    }
}

@MainActor
enum CleanupWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let created = NSWindow(contentViewController: NSHostingController(rootView: CleanupView()))
            created.title = "Uninstall and Clean Up"
            created.styleMask = [.titled, .closable]
            created.isReleasedWhenClosed = false
            created.center()
            window = created
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
