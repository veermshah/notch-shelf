import AppKit
import Carbon.HIToolbox
import ImageIO
import PDFKit
import Quartz
import SwiftUI
import UniformTypeIdentifiers

// Shelf power tools: Quick Look, paste to shelf, convert and resize images, compress PDFs, zip,
// and dragging several files out at once. Everything runs on this Mac. New files go in
// ~/Library/Application Support/GoldenNotch/Made on Shelf, never next to your originals.

extension ShelfStore {
    var selectedItems: [ShelfItem] {
        let picked = items.filter { selection.contains($0.id) }
        return picked
    }

    /// Where pasted and converted files are written.
    var madeFolder: URL {
        let folder = dataFolder.appendingPathComponent("Made on Shelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Turns what's on the clipboard into shelf items: files as they are, images as PNGs, text as a .txt file.
    @discardableResult
    func paste(from pasteboard: NSPasteboard = .general) -> Bool {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            add(urls: urls)
            return true
        }
        let stamp = Self.stamp()
        if let image = NSImage(pasteboard: pasteboard), let png = image.pngData() {
            let url = madeFolder.appendingPathComponent("Pasted image \(stamp).png")
            if (try? png.write(to: url)) != nil {
                add(urls: [url])
                return true
            }
        }
        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            let url = madeFolder.appendingPathComponent("Pasted text \(stamp).txt")
            if (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil {
                add(urls: [url])
                return true
            }
        }
        NSSound.beep()
        return false
    }

    static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return formatter.string(from: Date())
    }

    // MARK: Converting

    enum ImageFormat: String, CaseIterable {
        case png, jpeg, heic
        var title: String { rawValue.uppercased() }
        var type: UTType { self == .png ? .png : self == .jpeg ? .jpeg : .heic }
        var ext: String { self == .jpeg ? "jpg" : rawValue }
    }

    static func isImage(_ item: ShelfItem) -> Bool {
        (UTType(filenameExtension: item.url.pathExtension)?.conforms(to: .image)) ?? false
    }

    static func isPDF(_ item: ShelfItem) -> Bool {
        item.url.pathExtension.lowercased() == "pdf"
    }

    /// Converts an image, optionally scaling it so its longest side is at most `maxSide` pixels.
    func convert(_ item: ShelfItem, to format: ImageFormat, maxSide: Int? = nil) {
        let source = item.url
        let base = source.deletingPathExtension().lastPathComponent
        let suffix = maxSide.map { " \($0)px" } ?? ""
        let target = madeFolder.appendingPathComponent("\(base)\(suffix).\(format.ext)")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ok = Self.writeImage(from: source, to: target, type: format.type, maxSide: maxSide)
            DispatchQueue.main.async {
                if ok { self?.add(urls: [target]) } else { NSSound.beep() }
            }
        }
    }

    private static func writeImage(from source: URL, to target: URL, type: UTType, maxSide: Int?) -> Bool {
        guard let input = CGImageSourceCreateWithURL(source as CFURL, nil) else { return false }
        let image: CGImage?
        if let maxSide {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSide,
            ]
            image = CGImageSourceCreateThumbnailAtIndex(input, 0, options as CFDictionary)
        } else {
            image = CGImageSourceCreateImageAtIndex(input, 0, nil)
        }
        guard let image,
              let output = CGImageDestinationCreateWithURL(target as CFURL, type.identifier as CFString, 1, nil) else { return false }
        let properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(output, image, properties as CFDictionary)
        return CGImageDestinationFinalize(output)
    }

    /// Makes a smaller copy of a PDF by recompressing its images.
    func compressPDF(_ item: ShelfItem) {
        let source = item.url
        let target = madeFolder.appendingPathComponent("\(source.deletingPathExtension().lastPathComponent) smaller.pdf")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var ok = false
            if #available(macOS 13.4, *), let document = PDFDocument(url: source) {
                ok = document.write(to: target, withOptions: [
                    .saveImagesAsJPEGOption: true,
                    .optimizeImagesForScreenOption: true,
                ])
            }
            DispatchQueue.main.async {
                if ok { self?.add(urls: [target]) } else { NSSound.beep() }
            }
        }
    }

    /// Zips the given items (all selected ones, or the one right-clicked) into one archive.
    func zip(_ picked: [ShelfItem]) {
        guard !picked.isEmpty else { return }
        let name = picked.count == 1 ? picked[0].url.deletingPathExtension().lastPathComponent : "Archive \(Self.stamp())"
        let target = madeFolder.appendingPathComponent("\(name).zip")
        let sources = picked.map(\.url)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ok = Self.makeZip(of: sources, named: name, at: target)
            DispatchQueue.main.async {
                if ok { self?.add(urls: [target]) } else { NSSound.beep() }
            }
        }
    }

    private static func makeZip(of sources: [URL], named name: String, at target: URL) -> Bool {
        let fileManager = FileManager.default
        let staging = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent(name)
        defer { try? fileManager.removeItem(at: staging.deletingLastPathComponent()) }
        let source: URL
        if sources.count == 1 {
            source = sources[0]
        } else {
            do {
                try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
                for url in sources {
                    // Copies on APFS are clones, so this is quick and takes no extra space.
                    try fileManager.copyItem(at: url, to: staging.appendingPathComponent(url.lastPathComponent))
                }
            } catch {
                return false
            }
            source = staging
        }
        try? fileManager.removeItem(at: target)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", source.path, target.path]
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}

private extension NSImage {
    func pngData() -> Data? {
        guard let tiff = tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

// MARK: Quick Look

final class ShelfQuickLook: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = ShelfQuickLook()
    private var urls: [URL] = []

    func show(_ items: [ShelfItem]) {
        show(urls: items.map(\.url))
    }

    func show(urls newURLs: [URL]) {
        urls = newURLs
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        urls[index] as NSURL
    }
}

// MARK: Keys while the shelf is open

/// Space opens Quick Look for the selection, Command-V pastes to the shelf, Command-A selects everything.
final class ShelfKeys {
    private var monitor: Any?

    func start(shelf: ShelfStore, isShelfShowing: @escaping () -> Bool, window: @escaping () -> NSWindow?) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard isShelfShowing(), event.window === window(), !(event.window?.firstResponder is NSTextView) else { return event }
            let command = event.modifierFlags.contains(.command)
            switch Int(event.keyCode) {
            case kVK_Space where !command:
                ShelfQuickLook.shared.show(shelf.selectedItems.isEmpty ? Array(shelf.items.prefix(1)) : shelf.selectedItems)
                return nil
            case kVK_ANSI_V where command:
                shelf.paste()
                return nil
            case kVK_ANSI_A where command:
                shelf.selection = Set(shelf.items.map(\.id))
                return nil
            case kVK_Escape where !shelf.selection.isEmpty:
                shelf.selection = []
                return nil
            default:
                return event
            }
        }
    }
}

// MARK: Clicking and dragging tiles

/// Sits over a shelf tile: a click picks it (Command-click adds), a double-click opens it,
/// a right-click shows its menu, and a drag takes every picked file along.
struct ShelfTileInteraction: NSViewRepresentable {
    let item: ShelfItem
    let shelf: ShelfStore
    let menu: () -> NSMenu

    func makeNSView(context: Context) -> TileView {
        let view = TileView()
        view.update(item: item, shelf: shelf, menu: menu)
        return view
    }

    func updateNSView(_ view: TileView, context: Context) {
        view.update(item: item, shelf: shelf, menu: menu)
    }

    final class TileView: NSView, NSDraggingSource {
        private var item: ShelfItem?
        private weak var shelf: ShelfStore?
        private var makeMenu: (() -> NSMenu)?
        private var downEvent: NSEvent?

        func update(item: ShelfItem, shelf: ShelfStore, menu: @escaping () -> NSMenu) {
            self.item = item
            self.shelf = shelf
            makeMenu = menu
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            downEvent = event
            guard let item, let shelf else { return }
            if event.clickCount == 2 {
                NSWorkspace.shared.open(item.url)
                return
            }
            if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.shift) {
                if shelf.selection.contains(item.id) { shelf.selection.remove(item.id) } else { shelf.selection.insert(item.id) }
            } else if !shelf.selection.contains(item.id) {
                shelf.selection = [item.id]
            }
        }

        override func mouseUp(with event: NSEvent) {
            // A plain click on an already picked tile, without dragging, picks just that one.
            guard let item, let shelf, let down = downEvent, down.clickCount == 1,
                  !down.modifierFlags.contains(.command), !down.modifierFlags.contains(.shift) else { return }
            shelf.selection = [item.id]
        }

        override func mouseDragged(with event: NSEvent) {
            guard let item, let shelf, let down = downEvent else { return }
            let distance = hypot(event.locationInWindow.x - down.locationInWindow.x, event.locationInWindow.y - down.locationInWindow.y)
            guard distance > 3 else { return }
            downEvent = nil
            let picked = shelf.selection.contains(item.id) ? shelf.selectedItems : [item]
            let start = convert(down.locationInWindow, from: nil)
            let draggingItems = picked.enumerated().map { index, entry -> NSDraggingItem in
                let dragItem = NSDraggingItem(pasteboardWriter: entry.url as NSURL)
                let icon = NSWorkspace.shared.icon(forFile: entry.path)
                let offset = CGFloat(index) * 6
                dragItem.setDraggingFrame(NSRect(x: start.x - 28 + offset, y: start.y - 28 - offset, width: 56, height: 56), contents: icon)
                return dragItem
            }
            beginDraggingSession(with: draggingItems, event: event, source: self)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let item, let shelf else { return nil }
            if !shelf.selection.contains(item.id) { shelf.selection = [item.id] }
            return makeMenu?()
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy, .move, .link, .generic] : .copy
        }
    }
}

/// Builds the right-click menu for a tile, acting on every picked item where that makes sense.
@MainActor
final class ShelfMenuBuilder: NSObject {
    private let shelf: ShelfStore
    private let item: ShelfItem
    private var actions: [() -> Void] = []

    init(shelf: ShelfStore, item: ShelfItem) {
        self.shelf = shelf
        self.item = item
    }

    func build() -> NSMenu {
        let picked = shelf.selection.contains(item.id) ? shelf.selectedItems : [item]
        let menu = NSMenu()
        add(menu, picked.count > 1 ? "Quick Look \(picked.count) Items" : "Quick Look") { ShelfQuickLook.shared.show(picked) }
        add(menu, "Open") { picked.forEach { NSWorkspace.shared.open($0.url) } }
        add(menu, "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(picked.map(\.url)) }
        add(menu, "Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(picked.map(\.path).joined(separator: "\n"), forType: .string)
        }
        add(menu, "AirDrop") { [shelf] in shelf.airDrop(picked) }
        menu.addItem(.separator())

        if picked.count == 1, ShelfStore.isImage(item) {
            let convert = NSMenuItem(title: "Convert To", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for format in ShelfStore.ImageFormat.allCases {
                add(sub, format.title) { [shelf, item] in shelf.convert(item, to: format) }
            }
            convert.submenu = sub
            menu.addItem(convert)
            let resize = NSMenuItem(title: "Resize", action: nil, keyEquivalent: "")
            let sizes = NSMenu()
            let format: ShelfStore.ImageFormat = item.url.pathExtension.lowercased() == "png" ? .png : .jpeg
            for side in [2048, 1280, 800] {
                add(sizes, "Longest side \(side) px") { [shelf, item] in shelf.convert(item, to: format, maxSide: side) }
            }
            resize.submenu = sizes
            menu.addItem(resize)
        }
        if picked.count == 1, ShelfStore.isPDF(item) {
            add(menu, "Compress PDF") { [shelf, item] in shelf.compressPDF(item) }
        }
        add(menu, picked.count > 1 ? "Zip \(picked.count) Items" : "Zip") { [shelf] in shelf.zip(picked) }
        menu.addItem(.separator())
        add(menu, picked.count > 1 ? "Remove \(picked.count) from Shelf" : "Remove from Shelf") { [shelf] in
            withAnimation(Theme.spring) { picked.forEach { shelf.remove($0) } }
            shelf.selection = []
        }
        // The menu keeps this builder alive while it's open.
        objc_setAssociatedObject(menu, &Self.key, self, .OBJC_ASSOCIATION_RETAIN)
        return menu
    }

    private static var key = 0

    private func add(_ menu: NSMenu, _ title: String, _ action: @escaping () -> Void) {
        let entry = NSMenuItem(title: title, action: #selector(run(_:)), keyEquivalent: "")
        entry.target = self
        entry.tag = actions.count
        actions.append(action)
        menu.addItem(entry)
    }

    @objc private func run(_ sender: NSMenuItem) {
        actions[sender.tag]()
    }
}

// MARK: The stack: every file on the shelf as one tile

/// The first tile when the shelf holds two or more files: drag it to take everything at once
/// (like Dropover's stacks), click to select everything, right-click for actions on all of them.
struct ShelfStackTile: View {
    @ObservedObject var shelf: ShelfStore
    @State private var hover = false

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                ForEach(Array(shelf.items.suffix(3).enumerated()), id: \.element.id) { index, item in
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 50, height: 50)
                        .rotationEffect(.degrees(Double(index - 1) * 8))
                        .offset(x: CGFloat(index - 1) * 7)
                        .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
                }
            }
            .frame(width: 62, height: 62)
            Text("All \(shelf.items.count)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
        }
        .frame(width: 92)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(hover ? 0.12 : 0.06))
        )
        .overlay(StackInteraction(shelf: shelf))
        .onHover { hover = $0 }
        .help("Drag to move or copy every file at once. Right-click for AirDrop, Share, Zip and more.")
    }
}

private struct StackInteraction: NSViewRepresentable {
    let shelf: ShelfStore

    func makeNSView(context: Context) -> StackView {
        let view = StackView()
        view.shelf = shelf
        return view
    }

    func updateNSView(_ view: StackView, context: Context) { view.shelf = shelf }

    final class StackView: NSView, NSDraggingSource {
        weak var shelf: ShelfStore?
        private var downEvent: NSEvent?
        private var actions: [() -> Void] = []

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            downEvent = event
        }

        override func mouseUp(with event: NSEvent) {
            guard downEvent != nil, let shelf else { return }
            downEvent = nil
            shelf.selection = Set(shelf.items.map(\.id))
        }

        override func mouseDragged(with event: NSEvent) {
            guard let down = downEvent, let shelf, !shelf.items.isEmpty else { return }
            let distance = hypot(event.locationInWindow.x - down.locationInWindow.x, event.locationInWindow.y - down.locationInWindow.y)
            guard distance > 3 else { return }
            downEvent = nil
            let start = convert(down.locationInWindow, from: nil)
            let items = shelf.items.enumerated().map { index, entry -> NSDraggingItem in
                let item = NSDraggingItem(pasteboardWriter: entry.url as NSURL)
                let offset = CGFloat(min(index, 6)) * 5
                item.setDraggingFrame(NSRect(x: start.x - 28 + offset, y: start.y - 28 - offset, width: 56, height: 56),
                                      contents: NSWorkspace.shared.icon(forFile: entry.path))
                return item
            }
            let session = beginDraggingSession(with: items, event: event, source: self)
            session.draggingFormation = .stack
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy, .move, .link, .generic] : .copy
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let shelf else { return nil }
            actions = []
            let menu = NSMenu()
            let urls = shelf.items.map(\.url)
            add(menu, "Quick Look All") { ShelfQuickLook.shared.show(shelf.items) }
            add(menu, "AirDrop All") { shelf.airDropAll() }
            add(menu, "Share…") { [weak self] in
                guard let self else { return }
                NSSharingServicePicker(items: urls).show(relativeTo: self.bounds, of: self, preferredEdge: .minY)
            }
            add(menu, "Zip All") { shelf.zip(shelf.items) }
            add(menu, "Copy Paths") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
            }
            add(menu, "Show All in Finder") { NSWorkspace.shared.activateFileViewerSelecting(urls) }
            menu.addItem(.separator())
            add(menu, "Clear Shelf") { shelf.removeAll() }
            return menu
        }

        private func add(_ menu: NSMenu, _ title: String, _ action: @escaping () -> Void) {
            let entry = NSMenuItem(title: title, action: #selector(run(_:)), keyEquivalent: "")
            entry.target = self
            entry.tag = actions.count
            actions.append(action)
            menu.addItem(entry)
        }

        @objc private func run(_ sender: NSMenuItem) { actions[sender.tag]() }
    }
}

// MARK: Shake to open the shelf

/// Optional: give a file a quick shake while dragging it and the shelf opens to catch it.
/// Watches mouse drags only while the setting is on, and only acts while something is being dragged.
final class ShakeDetector {
    var onShake: (() -> Void)?
    private var monitor: Any?
    private var points: [(x: CGFloat, time: TimeInterval)] = []
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var lastShake: TimeInterval = 0

    func update() {
        if Prefs.shelfShake, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseDown]) { [weak self] event in
                self?.handle(event)
            }
        } else if !Prefs.shelfShake, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func handle(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            points.removeAll()
            dragChangeCount = NSPasteboard(name: .drag).changeCount
            return
        }
        // Only a real drag of something (the drag pasteboard changed) counts, not selecting text.
        guard NSPasteboard(name: .drag).changeCount != dragChangeCount else { return }
        let now = event.timestamp
        points.append((NSEvent.mouseLocation.x, now))
        points.removeAll { now - $0.time > 0.6 }
        guard points.count >= 6, now - lastShake > 1.5 else { return }
        var turns = 0
        var lastDirection: CGFloat = 0
        var travel: CGFloat = 0
        for pair in zip(points, points.dropFirst()) {
            let dx = pair.1.x - pair.0.x
            guard abs(dx) > 2 else { continue }
            travel += abs(dx)
            let direction: CGFloat = dx > 0 ? 1 : -1
            if lastDirection != 0, direction != lastDirection { turns += 1 }
            lastDirection = direction
        }
        if turns >= 4, travel > 180 {
            lastShake = now
            points.removeAll()
            DispatchQueue.main.async { self.onShake?() }
        }
    }
}
