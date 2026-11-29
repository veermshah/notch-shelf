import AppKit
import UniformTypeIdentifiers

/// One file sitting on the shelf. The shelf holds a reference to the file, not a copy.
struct ShelfItem: Identifiable, Codable, Equatable {
    var id: UUID
    var path: String
    /// Bookmark data lets the shelf follow a file if it is renamed or moved.
    var bookmark: Data?
    var addedAt: Date

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
}

/// Keeps the shelf in ~/Library/Application Support/Brimstash/shelf.json. Nothing leaves the Mac.
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []
    /// Items picked with a click (Command-click adds more) for Quick Look, zipping or dragging out together.
    @Published var selection: Set<UUID> = []

    private let storeURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let folder = base.appendingPathComponent("Brimstash", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        storeURL = folder.appendingPathComponent("shelf.json")
        load()
        refresh()
    }

    var dataFolder: URL { storeURL.deletingLastPathComponent() }

    // MARK: Adding and removing

    func add(urls: [URL]) {
        var changed = false
        for raw in urls where raw.isFileURL {
            let url = raw.standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            if items.contains(where: { $0.path == url.path }) { continue }
            let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            items.append(ShelfItem(id: UUID(), path: url.path, bookmark: bookmark, addedAt: Date()))
            changed = true
        }
        if changed { save() }
    }

    /// Accepts files dropped from Finder or any other app that offers file URLs.
    func add(providers: [NSItemProvider]) {
        let type = UTType.fileURL.identifier
        for provider in providers where provider.hasItemConformingToTypeIdentifier(type) {
            provider.loadItem(forTypeIdentifier: type, options: nil) { [weak self] item, _ in
                var url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let fileURL = item as? URL {
                    url = fileURL
                } else if let string = item as? String {
                    url = URL(string: string)
                }
                guard let url else { return }
                DispatchQueue.main.async {
                    self?.add(urls: [url])
                }
            }
        }
    }

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func removeAll() {
        guard !items.isEmpty else { return }
        items.removeAll()
        save()
    }

    // MARK: Sharing

    func airDropAll() {
        airDrop(items)
    }

    func airDrop(_ selection: [ShelfItem]) {
        let urls = selection.map(\.url)
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            NSSound.beep()
            return
        }
        service.perform(withItems: urls)
    }

    /// Follows renamed or moved files, and drops ones that were deleted, moved to the Trash,
    /// or have been on the shelf longer than the "Keep files" setting.
    func refresh() {
        var updated: [ShelfItem] = []
        let cutoff = Prefs.shelfRetention.seconds.map { Date().addingTimeInterval(-$0) }
        for var item in items {
            if let cutoff, item.addedAt < cutoff { continue }
            if let bookmark = item.bookmark {
                var isStale = false
                if let resolved = try? URL(
                    resolvingBookmarkData: bookmark,
                    options: [.withoutUI, .withoutMounting],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                ) {
                    item.path = resolved.path
                    if isStale {
                        item.bookmark = try? resolved.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                    }
                }
            }
            let inTrash = item.path.contains("/.Trash/")
            if !inTrash && FileManager.default.fileExists(atPath: item.path) {
                updated.append(item)
            }
        }
        if updated != items {
            items = updated
            save()
        }
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([ShelfItem].self, from: data) else { return }
        items = decoded
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(items) {
            try? data.write(to: storeURL, options: .atomic)
        }
    }
}

// MARK: Sample data for rendered screenshots

extension ShelfStore {
    func preview(_ sample: [ShelfItem]) { items = sample }
}
