import AppKit
import AVFoundation
import SwiftUI

// MARK: Notes

/// Quick notes, saved as plain text on this Mac as you type.
struct NotesTab: View {
    @ObservedObject var notes: NotesStore
    @ObservedObject var model: NotchViewModel
    let prompter: TeleprompterController
    @FocusState private var focused: Bool

    var body: some View {
        NotchCard(padding: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    CardTitle(text: "Notes", symbol: "square.and.pencil")
                    Spacer()
                    Button {
                        prompter.start(with: notes.text)
                    } label: {
                        Label("Prompter", systemImage: "text.aligncenter")
                    }
                    .buttonStyle(PillButtonStyle())
                    .help("Read this note as a teleprompter under the camera (Control-Option-P)")
                    .disabled(notes.text.isEmpty)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(notes.text, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(white: 0.55))
                    }
                    .buttonStyle(CircleIconButtonStyle(size: 22))
                    .help("Copy all")
                }
                .frame(height: 20)
                ZStack(alignment: .topLeading) {
                    if notes.text.isEmpty && !focused {
                        Text("Jot something down. It stays on your Mac. Press Prompter to read it under your camera.")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $notes.text)
                        .font(.system(size: 13))
                        .lineSpacing(3)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.never)
                        .focused($focused)
                }
            }
        }
        .onChange(of: focused) { value in model.isTyping = value }
        .onDisappear { model.isTyping = false }
    }
}

// MARK: Clipboard

struct ClipboardTab: View {
    @ObservedObject var clipboard: ClipboardHistory
    @ObservedObject var model: NotchViewModel
    var paste: (ClipboardHistory.Entry, Bool) -> Void = { _, _ in }
    @AppStorage(Prefs.Key.clipboardEnabled) private var enabled = false
    @State private var copiedID: UUID?
    @State private var canPaste = true
    @State private var query = ""
    @State private var kind: ClipboardHistory.Kind?
    @State private var selected = 0
    @FocusState private var searching: Bool

    var body: some View {
        NotchCard(padding: 12) { content }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                CardTitle(text: "Clipboard", symbol: "clipboard")
                if enabled {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.tertiary)
                        TextField("Search", text: $query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .focused($searching)
                            .onSubmit { pasteSelected(plain: false) }
                            .onReceive(NotificationCenter.default.publisher(for: .notchFieldEscape)) { _ in
                                if searching { query = "" }
                            }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .frame(maxWidth: 190)
                    HStack(spacing: 2) {
                        filterChip(nil, "All")
                        ForEach(ClipboardHistory.Kind.allCases, id: \.self) { item in
                            filterChip(item, item.title)
                        }
                    }
                }
                Spacer(minLength: 4)
                if enabled && clipboard.entries.contains(where: { !$0.pinned }) {
                    Button("Clear History") { clipboard.clear() }
                        .buttonStyle(QuietTextButtonStyle())
                        .help("Forgets everything you copied except pinned items.")
                }
            }
            if !enabled {
                HintText(text: "Keeps the last things you copy, text, links, images and files, so you can paste them again. Saved on this Mac only, so it's still here after a restart. Skips password managers and anything that looks like an API key or token.")
                Button("Turn On") { enabled = true }
                    .buttonStyle(PillButtonStyle(prominent: true))
            } else if clipboard.entries.isEmpty {
                HintText(text: "Copy something and it shows up here. \(Prefs.clipboardHotKey.title) opens this from anywhere; Return pastes, Shift-Return pastes as plain text.")
            } else {
                if !canPaste {
                    HStack(spacing: 8) {
                        HintText(text: "A click only copies for now. Allow Accessibility and one click pastes.")
                        Spacer(minLength: 4)
                        Button("Allow…") { ClipboardPaster.openAccessSettings() }.buttonStyle(PillButtonStyle())
                    }
                }
                ScrollViewReader { proxy in
                    FadingScroll(bottom: 16) {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { index, entry in
                                ClipRow(
                                    entry: entry,
                                    index: index,
                                    isSelected: index == selected,
                                    note: copiedID == entry.id ? (canPaste ? "Pasted" : "Copied") : nil,
                                    onPaste: { plain in
                                        copiedID = entry.id
                                        paste(entry, plain)
                                    },
                                    onCopy: {
                                        copiedID = nil
                                        clipboard.copy(entry)
                                        QuickTools.note("Copied", symbol: "doc.on.clipboard")
                                    },
                                    clipboard: clipboard
                                )
                                .id(entry.id)
                            }
                        }
                        .padding(.bottom, 18)
                    }
                    .onChange(of: selected) { value in
                        let list = filtered
                        if list.indices.contains(value) { proxy.scrollTo(list[value].id) }
                    }
                }
            }
        }
        .onChange(of: searching) { value in model.isTyping = value }
        .onChange(of: query) { _ in selected = 0 }
        .onChange(of: model.clipboardFocusRequest) { _ in
            searching = true
            selected = 0
        }
        .onAppear {
            if model.clipboardFocusRequest > 0 { searching = true }
            guard !SnapshotMode.isActive else { return }
            clipboard.refresh()
            canPaste = ClipboardPaster.isAllowed
        }
        .onReceive(model.$isExpanded) { open in
            guard open, !SnapshotMode.isActive else { return }
            copiedID = nil
            canPaste = ClipboardPaster.isAllowed
        }
        .onDisappear { model.isTyping = false }
        .background(ClipboardKeys(
            isActive: { searching },
            move: { delta in selected = max(0, min(filtered.count - 1, selected + delta)) },
            paste: { plain in pasteSelected(plain: plain) },
            number: { n in
                let list = filtered
                if list.indices.contains(n) { paste(list[n], false) }
            },
            pin: {
                let list = filtered
                if list.indices.contains(selected) { clipboard.togglePin(list[selected]) }
            }
        ))
    }

    private func filterChip(_ value: ClipboardHistory.Kind?, _ title: String) -> some View {
        Button(title) { kind = value; selected = 0 }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(kind == value ? 0.18 : 0)))
            .foregroundStyle(kind == value ? Color.white : Theme.secondary)
    }

    private func pasteSelected(plain: Bool) {
        let list = filtered
        guard list.indices.contains(selected) else { return }
        copiedID = list[selected].id
        paste(list[selected], plain)
    }

    private var filtered: [ClipboardHistory.Entry] {
        var list = clipboard.ordered
        if let kind { list = list.filter { $0.kind == kind } }
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return list }
        return list
            .compactMap { entry in ClipboardHistory.score(entry.searchText, needle).map { (entry, $0) } }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }
}

/// One copied item: badge or image thumbnail, the text, and on hover pin and remove.
private struct ClipRow: View {
    let entry: ClipboardHistory.Entry
    let index: Int
    let isSelected: Bool
    /// "Pasted" or "Copied", after a click.
    let note: String?
    var onPaste: (Bool) -> Void
    var onCopy: () -> Void
    @ObservedObject var clipboard: ClipboardHistory
    @State private var hover = false

    var body: some View {
        Button {
            let flags = NSEvent.modifierFlags
            if flags.contains(.command) { onCopy() } else { onPaste(flags.contains(.shift)) }
        } label: {
            HStack(spacing: 8) {
                if entry.kind == .image, let image = ClipImageCache.thumbnail(entry) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 28, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                } else if entry.kind == .file, let first = entry.fileURLs.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: first.path))
                        .resizable()
                        .frame(width: 18, height: 18)
                } else {
                    if entry.isSecret {
                        Image(systemName: "key").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color(white: 0.55)).frame(width: 16, height: 16)
                    } else {
                        ClipKindBadge(text: entry.text)
                    }
                }
                Text(entry.preview)
                    .font(ClipKind(entry.text) == .code && entry.kind == .text && !entry.isSecret ? .system(size: 12, design: .monospaced) : .system(size: 12.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                if hover {
                    Button { clipboard.togglePin(entry) } label: {
                        Image(systemName: entry.pinned ? "pin.slash" : "pin")
                    }
                    .buttonStyle(.plain)
                    .help(entry.pinned ? "Unpin" : "Pin, so it stays at the top and is kept after you quit")
                    Button { clipboard.remove(entry) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .help("Remove")
                } else if entry.pinned {
                    Image(systemName: "pin.fill").foregroundStyle(Theme.tertiary)
                }
                Text(note ?? (index < 9 ? "⌘\(index + 1)" : (entry.sourceApp ?? "")))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(note != nil ? ActivityTint.good.color() : Theme.tertiary)
                    .lineLimit(1)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.92))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(isSelected ? 0.14 : (hover ? 0.1 : 0.06))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Click to paste. Shift-click pastes as plain text, Command-click only copies.")
        .contextMenu {
            Button("Paste") { onPaste(false) }
            Button("Copy") { onCopy() }
            Button("Paste as Plain Text") { onPaste(true) }
            Button(entry.pinned ? "Unpin" : "Pin") { clipboard.togglePin(entry) }
            Divider()
            Button("Remove") { clipboard.remove(entry) }
        }
    }
}

/// Arrow keys, Return, Command-number and Command-P while the clipboard search is focused.
private struct ClipboardKeys: NSViewRepresentable {
    var isActive: () -> Bool
    var move: (Int) -> Void
    var paste: (Bool) -> Void
    var number: (Int) -> Void
    var pin: () -> Void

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
        var parent: ClipboardKeys?
        var monitor: Any?

        func handle(_ event: NSEvent) -> Bool {
            guard let parent, parent.isActive() else { return false }
            let command = event.modifierFlags.contains(.command)
            switch Int(event.keyCode) {
            case 125: parent.move(1); return true          // down
            case 126: parent.move(-1); return true         // up
            case 36, 76:                                   // return
                parent.paste(event.modifierFlags.contains(.shift)); return true
            default: break
            }
            if command, let chars = event.charactersIgnoringModifiers {
                if let n = Int(chars), (1...9).contains(n) { parent.number(n - 1); return true }
                if chars == "p" { parent.pin(); return true }
            }
            return false
        }
    }
}

// MARK: Timer, stopwatch, eye breaks and world clocks

struct TimerTab: View {
    @ObservedObject var timer: TimerService
    @ObservedObject var eyeBreak: EyeBreakService
    @AppStorage(Prefs.Key.eyeBreaks) private var eyeBreaks = false
    /// Which of the two each card shows, remembered between visits.
    @AppStorage("timerCard") private var clock = "timer"
    @AppStorage("timerSideCard") private var side = "eyes"

    private let presets: [Int] = [1, 3, 5, 10, 15, 25, 45, 60]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            NotchCard {
                if clock == "stopwatch" {
                    StopwatchCard(stopwatch: .shared, clock: $clock)
                } else {
                    countdown
                }
            }
            .frame(maxWidth: 410)

            NotchCard {
                if side == "world" {
                    WorldClockCard(side: $side)
                } else {
                    eyes
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var countdown: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                CardPicker(selection: $clock, options: [("timer", "Timer"), ("stopwatch", "Stopwatch")])
                ZStack {
                    Circle().stroke(Color.white.opacity(0.14), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: progress)
                    Text(timer.isRunning ? timer.displayText : "0:00")
                        .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                }
                .padding(3)
                .frame(width: 96, height: 96)
            }
            VStack(alignment: .leading, spacing: 8) {
                if timer.isRunning {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(timer.isPaused ? "Paused" : "Ends at \(TimeText.shortTime(Date().addingTimeInterval(timer.remaining)))")
                            .font(.system(size: 15, weight: .semibold))
                        Text(timer.pomodoro.map { "Pomodoro · \($0.title)" } ?? "\(Int((timer.total / 60).rounded())) minute timer")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.secondary)
                    }
                    .padding(.bottom, 6)
                    HStack(spacing: 6) {
                        Button(timer.isPaused ? "Resume" : "Pause") { timer.togglePause() }
                            .buttonStyle(PillButtonStyle(prominent: true, tint: Color.white, width: 84))
                        if timer.pomodoro != nil {
                            Button("Skip") { timer.skipStage() }
                                .buttonStyle(PillButtonStyle(width: 84))
                                .help("Go to the next break or focus block now")
                        } else {
                            Button("+1 min") { timer.addMinute() }
                                .buttonStyle(PillButtonStyle(width: 84))
                        }
                        Button(timer.pomodoro != nil ? "Stop" : "Cancel") { timer.cancel() }
                            .buttonStyle(PillButtonStyle(width: 84))
                    }
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(58), spacing: 6), count: 4), spacing: 6) {
                        ForEach(presets, id: \.self) { minutes in
                            Button("\(minutes)m") { timer.start(minutes: Double(minutes)) }
                                .buttonStyle(PillButtonStyle())
                        }
                    }
                    Button { timer.startPomodoro() } label: {
                        Label("Pomodoro", systemImage: "leaf.fill")
                    }
                    .buttonStyle(PillButtonStyle(prominent: true, tint: Color.white, width: 250))
                    .help("25 minutes of focus, 5 minute breaks, a 15 minute break after four")
                }
            }
            .padding(.top, 26)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private var eyes: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                CardPicker(selection: $side, options: [("eyes", "Eye Breaks"), ("world", "World Clock")])
                Spacer()
                Toggle("", isOn: $eyeBreaks)
                    .toggleStyle(NotchSwitchStyle())
                    .labelsHidden()
            }
            Text("20-20-20")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
            Text("Every 20 minutes at your Mac, look at something 20 feet away for 20 seconds.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if eyeBreaks {
                HStack {
                    if eyeBreak.isOnBreak {
                        Text("Break: \(eyeBreak.breakSecondsLeft)s")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                        Spacer()
                        Button("Skip") { eyeBreak.skipBreak() }
                            .buttonStyle(PillButtonStyle())
                    } else {
                        if let next = eyeBreak.nextBreak {
                            Text("Next in \(max(Int(next.timeIntervalSinceNow / 60), 0)) min")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Button("Break Now") { eyeBreak.startBreakNow() }
                            .buttonStyle(PillButtonStyle())
                    }
                }
            }
        }
    }

    private var progress: CGFloat {
        guard timer.isRunning, timer.total > 0 else { return 0 }
        return CGFloat(timer.remaining / timer.total)
    }
}

/// Two names in a card's corner; the lit one is what the card shows.
struct CardPicker: View {
    @Binding var selection: String
    let options: [(id: String, title: String)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.id) { option in
                let current = selection == option.id
                Button {
                    withAnimation(Motion.spring(response: 0.3, dampingFraction: 0.85)) { selection = option.id }
                } label: {
                    Text(option.title)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(Color.white.opacity(current ? 0.95 : 0.55))
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(Capsule().fill(Color.white.opacity(current ? 0.14 : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(current ? .isSelected : [])
            }
        }
        .padding(.leading, -8)
    }
}

private struct StopwatchCard: View {
    @ObservedObject var stopwatch: Stopwatch
    @Binding var clock: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                CardPicker(selection: $clock, options: [("timer", "Timer"), ("stopwatch", "Stopwatch")])
                Spacer(minLength: 0)
                // Only redrawn while it runs, and only while this card is on screen.
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !stopwatch.isRunning)) { context in
                    Text(Stopwatch.format(stopwatch.elapsed(at: stopwatch.isRunning ? context.date : Date())))
                        .font(.system(size: 38, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Button(stopwatch.isRunning ? "Stop" : (stopwatch.isActive ? "Resume" : "Start")) { stopwatch.toggle() }
                        .buttonStyle(PillButtonStyle(prominent: true, tint: Color.white, width: 84))
                    if stopwatch.isRunning {
                        Button("Lap") { stopwatch.lap() }.buttonStyle(PillButtonStyle(width: 84))
                    } else if stopwatch.isActive {
                        Button("Reset") { stopwatch.reset() }.buttonStyle(PillButtonStyle(width: 84))
                    }
                }
            }
            .frame(width: 200, alignment: .leading)
            if stopwatch.laps.isEmpty {
                Text(stopwatch.isRunning ? "Press Lap to note a time." : "Laps show up here.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                FadingScroll(bottom: 10) {
                    VStack(spacing: 6) {
                        ForEach(Array(stopwatch.laps.enumerated().reversed()), id: \.offset) { index, lap in
                            HStack {
                                Text("Lap \(index + 1)").foregroundStyle(Theme.secondary)
                                Spacer()
                                Text(Stopwatch.format(lap)).fontWeight(.semibold)
                            }
                            .font(.system(size: 12, design: .rounded).monospacedDigit())
                        }
                    }
                    .padding(.bottom, 8)
                }
                .padding(.top, 4)
            }
        }
    }
}

private struct WorldClockCard: View {
    @Binding var side: String
    @AppStorage(Prefs.Extra.worldClocks) private var stored = Prefs.Extra.worldClocksDefault

    private var zones: [String] { stored.split(separator: ",").map(String.init).filter { TimeZone(identifier: $0) != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CardPicker(selection: $side, options: [("eyes", "Eye Breaks"), ("world", "World Clock")])
                Spacer()
                Menu {
                    ForEach(WorldClock.choices.filter { !zones.contains($0) }.sorted { WorldClock.city($0) < WorldClock.city($1) }, id: \.self) { id in
                        Button(WorldClock.city(id)) { save(zones + [id]) }
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(zones.count >= WorldClock.limit)
                .help(zones.count >= WorldClock.limit ? "Remove a city to add another" : "Add a city")
            }
            if zones.isEmpty {
                Text("Add a city with the plus button.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
            }
            TimelineView(.everyMinute) { context in
                VStack(spacing: 7) {
                    ForEach(zones, id: \.self) { id in
                        if let zone = TimeZone(identifier: id) { row(id, zone, context.date) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ id: String, _ zone: TimeZone, _ now: Date) -> some View {
        HStack(spacing: 8) {
            Image(systemName: WorldClock.isDay(zone, at: now) ? "sun.max.fill" : "moon.fill")
                .font(.system(size: 11))
                .foregroundStyle(WorldClock.isDay(zone, at: now) ? ActivityTint.yellow.color() : Color(white: 0.6))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(WorldClock.city(id)).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Text(WorldClock.difference(zone, at: now)).font(.system(size: 10)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(WorldClock.time(zone, at: now))
                .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
        }
        .contentShape(Rectangle())
        .contextMenu { Button("Remove \(WorldClock.city(id))") { save(zones.filter { $0 != id }) } }
        .help("Right-click to remove")
    }

    private func save(_ list: [String]) { stored = list.prefix(WorldClock.limit).joined(separator: ",") }
}

// MARK: Mirror

struct MirrorTab: View {
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(text: "Camera check", symbol: "web.camera.fill")
                HintText(text: "A quick look at your camera before a call. The camera turns off as soon as you leave this tab. Nothing is recorded.")
                if status == .notDetermined {
                    Button("Turn On Camera") {
                        AVCaptureDevice.requestAccess(for: .video) { _ in
                            Task { @MainActor in
                                status = AVCaptureDevice.authorizationStatus(for: .video)
                            }
                        }
                    }
                    .buttonStyle(PillButtonStyle())
                } else if status != .authorized {
                    HintText(text: "Camera access is off. Allow it in System Settings, Privacy & Security, Camera.")
                }
            }
            .frame(width: 220, alignment: .leading)

            Group {
                if status == .authorized {
                    CameraPreview()
                } else {
                    Color.white.opacity(0.06)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        }
    }
}

private struct CameraPreview: NSViewRepresentable {
    func makeNSView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.startSession()
        return view
    }

    func updateNSView(_ nsView: CameraPreviewView, context: Context) {}

    static func dismantleNSView(_ nsView: CameraPreviewView, coordinator: ()) {
        nsView.stopSession()
    }
}

final class CameraPreviewView: NSView {
    private let session = AVCaptureSession()
    private let previewLayer: AVCaptureVideoPreviewLayer
    private let sessionQueue = DispatchQueue(label: "brimstash.camera")

    override init(frame frameRect: NSRect) {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: frameRect)
        layer = CALayer()
        wantsLayer = true
        previewLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(previewLayer)

        session.sessionPreset = .medium
        if let device = AVCaptureDevice.default(for: .video),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
        }
        if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
    }

    func startSession() {
        let session = self.session
        sessionQueue.async {
            if !session.isRunning { session.startRunning() }
        }
    }

    func stopSession() {
        let session = self.session
        sessionQueue.async {
            if session.isRunning { session.stopRunning() }
        }
    }
}

/// What a copied snippet looks like, for the small badge in front of it.
enum ClipKind: Equatable {
    case link, color, code, text

    init(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            self = .link
        } else if trimmed.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil {
            self = .color
        } else if trimmed.range(of: "[{}();=]|^(git|npm|cd|ls|swift|brew) ", options: .regularExpression) != nil {
            self = .code
        } else {
            self = .text
        }
    }
}

struct ClipKindBadge: View {
    let text: String

    var body: some View {
        Group {
            switch ClipKind(text) {
            case .color:
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Self.color(from: text))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5))
            case .link:
                Image(systemName: "link")
            case .code:
                Image(systemName: "chevron.left.forwardslash.chevron.right")
            case .text:
                Image(systemName: "text.alignleft")
            }
        }
        .font(.system(size: 9.5, weight: .semibold))
        .foregroundStyle(Color(white: 0.55))
        .frame(width: 16, height: 16)
    }

    private static func color(from hex: String) -> Color {
        let digits = hex.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst()
        let value = UInt32(digits, radix: 16) ?? 0
        return Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
