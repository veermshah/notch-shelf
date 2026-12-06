import AppKit
import SwiftUI

/// The Search tab: type, arrow to a row, Return to run it.
struct SearchTab: View {
    @ObservedObject var launcher: Launcher
    @ObservedObject var model: NotchViewModel
    let services: NotchServices
    var openSettings: () -> Void
    var showTab: (NotchTab) -> Void
    var close: () -> Void

    @State private var selected = 0
    @State private var copied = false
    @FocusState private var typing: Bool

    var body: some View {
        NotchCard(padding: 9) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                    TextField("Search apps, files, commands, or type a sum", text: $launcher.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .medium))
                        .focused($typing)
                        .onReceive(NotificationCenter.default.publisher(for: .notchFieldEscape)) { _ in
                            if typing { launcher.query = "" }
                        }
                    if copied {
                        Text("Copied")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ActivityTint.good.color())
                            .transition(.opacity)
                    }
                    KeyHint(text: "↑↓ pick")
                    KeyHint(text: "↩ open")
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.08)))

                ScrollViewReader { proxy in
                    FadingScroll(bottom: 10) {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(launcher.results.enumerated()), id: \.element.id) { index, result in
                                SearchRow(result: result, isSelected: index == selected)
                                    .id(result.id)
                                    .onTapGesture { run(result) }
                                    .onHover { inside in if inside { selected = index } }
                            }
                        }
                        .padding(.bottom, 8)
                    }
                    .onChange(of: selected) { value in
                        if launcher.results.indices.contains(value) {
                            proxy.scrollTo(launcher.results[value].id)
                        }
                    }
                }
            }
        }
        .onChange(of: typing) { value in model.isTyping = value }
        .onChange(of: launcher.query) { _ in selected = 0 }
        .onChange(of: model.searchFocusRequest) { _ in typing = true }
        .onAppear {
            launcher.refreshApps()
            typing = true
        }
        .onDisappear { model.isTyping = false }
        .background(SearchKeys(
            isActive: { typing },
            move: { delta in selected = max(0, min(launcher.results.count - 1, selected + delta)) },
            run: { reveal in
                guard launcher.results.indices.contains(selected) else { return }
                run(launcher.results[selected], reveal: reveal)
            }
        ))
    }

    private func run(_ result: LauncherResult, reveal: Bool = false) {
        launcher.recordUse(result)
        switch result.action {
        case .open(let url):
            if reveal {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } else {
                NSWorkspace.shared.open(url)
            }
            finish()
        case .web(let url):
            NSWorkspace.shared.open(url)
            finish()
        case .tab(let tab):
            launcher.reset()
            showTab(tab)
        case .copy(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            withAnimation(.easeOut(duration: 0.15)) { copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                withAnimation(.easeOut(duration: 0.25)) { copied = false }
            }
        case .command(let id):
            runCommand(id)
        }
    }

    private func finish() {
        launcher.reset()
        close()
    }

    private func runCommand(_ id: String) {
        switch id {
        case "awake":
            services.caffeinate.toggle()
            finish()
        case "timer5":
            services.timer.start(minutes: 5)
            finish()
        case "timer25":
            services.timer.start(minutes: 25)
            finish()
        case "timerStop":
            services.timer.cancel()
            finish()
        case "copyText":
            finish()
            QuickTools.copyTextFromScreen()
        case "pickColor":
            finish()
            QuickTools.pickColor()
        case "mirror":
            finish()
            QuickTools.setMirroring(true)
        case "extend":
            finish()
            QuickTools.setMirroring(false)
        case "noop":
            break
        case let id where id.hasPrefix("snippet:"):
            finish()
            if let snippet = SnippetStore.shared.snippets.first(where: { $0.id.uuidString == id.dropFirst("snippet:".count) }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { SnippetService.shared.insert(snippet) }
            }
        case let id where id.hasPrefix("freeport:"):
            finish()
            if let port = Int(id.dropFirst("freeport:".count)) { QuickTools.freePort(port) }
        case "shot":
            launcher.reset()
            ScreenshotTaker.take(.area)
        case "shotCopy":
            launcher.reset()
            ScreenshotTaker.take(.areaToClipboard)
        case "shotWindow":
            launcher.reset()
            ScreenshotTaker.take(.window)
        case "shotOptions":
            launcher.reset()
            ScreenshotTaker.take(.options)
        case "settings":
            finish()
            openSettings()
        case "displaySleep":
            finish()
            Self.launch("/usr/bin/pmset", ["displaysleepnow"])
        case "screenSaver":
            finish()
            Self.launch("/usr/bin/open", ["-a", "ScreenSaverEngine"])
        case "trash":
            finish()
            NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
        case "downloads":
            finish()
            if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first { NSWorkspace.shared.open(url) }
        case "systemSettings":
            finish()
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        case "diagnostics":
            finish()
            Log.exportDiagnostics()
        case "graphCalc":
            finish()
            GraphCalcController.shared.show()
        case "cleanup":
            finish()
            CleanupWindow.show()
        case "cleanLink":
            finish()
            QuickToggles.cleanCopiedLink()
        case "pastePlain":
            finish()
            // After the panel has closed and the app you were in is in front again.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { QuickToggles.pastePlain() }
        case "darkMode":
            finish()
            QuickToggles.toggleDarkMode()
        case "desktopIcons":
            finish()
            QuickToggles.toggleDesktopIcons()
        case "hiddenFiles":
            finish()
            QuickToggles.toggleHiddenFiles()
        case "emptyTrash":
            finish()
            QuickToggles.emptyTrash()
        case "lock":
            finish()
            QuickToggles.lockScreen()
        case "quitAll":
            finish()
            QuickToggles.quitAllApps()
        default:
            break
        }
    }

    /// Fixed system tools with fixed arguments; nothing typed ever reaches a command line.
    private static func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
    }
}

private struct KeyHint: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.tertiary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(0.07)))
            .fixedSize()
    }
}

private struct SearchRow: View {
    let result: LauncherResult
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 9) {
            icon
                .frame(width: 22, height: 22)
            Text(result.title)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
            Text(result.subtitle)
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            Text(result.kind.rawValue)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.tertiary)
        }
        .padding(.horizontal, 8)
        .frame(height: 25)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.white.opacity(isSelected ? 0.14 : 0))
        )
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.1), value: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var icon: some View {
        if let path = result.iconPath {
            Image(nsImage: IconCache.icon(for: path))
                .resizable()
                .interpolation(.high)
        } else {
            Image(systemName: result.symbol ?? "circle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(result.kind == .sum ? ActivityTint.good.color() : Color.white.opacity(0.85))
        }
    }
}

/// Finder icons are slow to make; keep the ones already shown.
private enum IconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 300
        return cache
    }()

    static func icon(for path: String) -> NSImage {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = NSSize(width: 44, height: 44)
        cache.setObject(image, forKey: path as NSString)
        return image
    }
}

/// Arrow keys and Return while the search field has focus. Command-Return shows a file in Finder.
private struct SearchKeys: NSViewRepresentable {
    var isActive: () -> Bool
    var move: (Int) -> Void
    var run: (Bool) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.parent = self
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            context.coordinator.handle(event) ? nil : event
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) { context.coordinator.parent = self }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var parent: SearchKeys?
        var monitor: Any?

        func handle(_ event: NSEvent) -> Bool {
            guard let parent, parent.isActive() else { return false }
            switch Int(event.keyCode) {
            case 125: parent.move(1); return true
            case 126: parent.move(-1); return true
            case 36, 76: parent.run(event.modifierFlags.contains(.command)); return true
            default: return false
            }
        }
    }
}
