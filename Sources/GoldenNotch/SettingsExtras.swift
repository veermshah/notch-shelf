import AppKit
import SwiftUI

// The newer Settings tabs: Layout ("make it yours"), Displays, and Coding agents.

/// Two-way binding to a comma-separated list stored in UserDefaults, as a set of members.
private func listMember(_ storage: Binding<String>, _ member: String, present: Bool = true) -> Binding<Bool> {
    Binding(
        get: {
            let has = storage.wrappedValue.split(separator: ",").map(String.init).contains(member)
            return present ? has : !has
        },
        set: { on in
            var items = storage.wrappedValue.split(separator: ",").map(String.init).filter { !$0.isEmpty && $0 != member }
            if on == present { items.append(member) }
            storage.wrappedValue = items.joined(separator: ",")
        }
    )
}

// MARK: Layout

struct LayoutSettings: View {
    @AppStorage(Prefs.Extra.tabOrder) private var tabOrder = ""
    @AppStorage(Prefs.Extra.hiddenTabs) private var hiddenTabs = ""
    @AppStorage(Prefs.Extra.hiddenHomeCards) private var hiddenHomeCards = ""
    @AppStorage(Prefs.Extra.claudeLimits) private var claudeLimits = true
    @AppStorage(Prefs.Extra.panelWidth) private var panelWidth = Prefs.PanelWidth.standard.rawValue
    @AppStorage(Prefs.Extra.reduceMotion) private var motion = Prefs.MotionChoice.system.rawValue
    @AppStorage(Prefs.Extra.blockedActivities) private var blockedActivities = ""

    private var orderedTabs: [NotchTab] {
        let stored = tabOrder.split(separator: ",").compactMap { NotchTab(rawValue: String($0)) }.filter { $0 != .home }
        var order = stored
        order = Prefs.completeTabOrder(order)
        return order
    }

    var body: some View {
        Form {
            Section {
                List {
                    ForEach(orderedTabs) { tab in
                        HStack(spacing: 10) {
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.tertiary)
                            Image(systemName: tab.symbol)
                                .frame(width: 18)
                            Text(tab.title)
                            Spacer()
                            Toggle("", isOn: listMember($hiddenTabs, tab.rawValue, present: false))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                        }
                    }
                    .onMove { from, to in
                        var order = orderedTabs
                        order.move(fromOffsets: from, toOffset: to)
                        tabOrder = order.map(\.rawValue).joined(separator: ",")
                    }
                }
                .frame(height: CGFloat(orderedTabs.count) * 30)
            } header: {
                Text("Tabs")
            } footer: {
                Caption("Drag to reorder. Home always comes first. Buddy and Claude Code show up once you turn them on.")
            }

            Section("Home") {
                ForEach(HomeCard.allCases) { card in
                    Toggle(card.title, isOn: listMember($hiddenHomeCards, card.rawValue, present: false))
                }
            }

            Section("Look and feel") {
                Picker("Panel width", selection: $panelWidth) {
                    ForEach(Prefs.PanelWidth.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("Motion", selection: $motion) {
                    ForEach(Prefs.MotionChoice.allCases) { Text($0.title).tag($0.rawValue) }
                }
            }

            Section {
                ForEach(ActivityKind.choosable) { kind in
                    Toggle(kind.title, isOn: listMember($blockedActivities, kind.rawValue, present: false))
                }
                Toggle("Claude usage: show plan limits", isOn: $claudeLimits)
            } header: {
                Text("Show in the closed notch")
            } footer: {
                Caption("Turn off anything you'd rather not see while the notch is closed. Claude usage shows your plan's session and weekly limits (shared by the Claude app, Cowork, Claude in Chrome and Claude Code) beside the notch, or today's Claude Code tokens if the limits can't be read. The limits are read every few minutes from api.anthropic.com with the sign-in Claude Code saved on this Mac, the same way Claude Code's /usage reads them. That isn't documented by Anthropic, so it may stop working after an update. The sign-in is never stored or sent anywhere else.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Displays

struct DisplaySettings: View {
    @AppStorage(Prefs.Extra.showOn) private var showOn = Prefs.ShowOn.builtIn.rawValue
    @AppStorage(Prefs.Extra.fullScreenMode) private var fullScreen = Prefs.FullScreenMode.hide.rawValue
    @AppStorage(Prefs.Extra.hiddenApps) private var hiddenApps = ""
    @AppStorage(Prefs.Extra.ignoredPlayers) private var ignoredPlayers = ""
    @AppStorage(Prefs.Extra.hideFromCapture) private var hideFromCapture = true
    @AppStorage(Prefs.Extra.agentsEnabled) private var agentsEnabled = false
    @AppStorage(Prefs.Extra.agentsFollowPointer) private var followPointer = true

    private var apps: [String] { hiddenApps.split(separator: ",").map(String.init) }

    var body: some View {
        Form {
            Section {
                Toggle("Hide GoldenNotch when you share or record your screen", isOn: $hideFromCapture)
            } header: {
                Text("Screen sharing")
            } footer: {
                Caption("Calls and screenshots won't show the notch, clipboard or notes. A few capture tools ignore this; add those apps below.")
            }

            Section {
                Picker("Show on", selection: $showOn) {
                    ForEach(Prefs.ShowOn.allCases) { Text($0.title).tag($0.rawValue) }
                }
                if agentsEnabled {
                    Toggle("Claude Code requests follow your pointer", isOn: $followPointer)
                }
                Picker("In full screen apps", selection: $fullScreen) {
                    ForEach(Prefs.FullScreenMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
            } header: {
                Text("Where")
            } footer: {
                if agentsEnabled && followPointer {
                    Caption("Requests show on the display you're using, even over full screen apps. Apps in the list below still hide them. Hidden from screen shares like the rest of GoldenNotch.")
                }
            }

            Section {
                ForEach(apps, id: \.self) { bundleID in
                    HStack {
                        AppLabel(bundleID: bundleID)
                        Spacer()
                        Button {
                            hiddenApps = apps.filter { $0 != bundleID }.joined(separator: ",")
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Show GoldenNotch again in this app")
                    }
                }
                Button("Add App…", action: addApp)
            } header: {
                Text("Hide while these apps are in front")
            } footer: {
                Caption("Handy for presentations, games and screen sharing.")
            }

            Section {
                Toggle("Show Apple Music", isOn: listMember($ignoredPlayers, "music", present: false))
                Toggle("Show Spotify", isOn: listMember($ignoredPlayers, "spotify", present: false))
                Toggle("Show other apps, like YouTube in your browser", isOn: listMember($ignoredPlayers, "other", present: false))
            } header: {
                Text("Music")
            } footer: {
                Caption("Other apps are read from macOS's own Now Playing info, the same as Control Center, on this Mac only.")
            }
        }
        .formStyle(.grouped)
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = "Hide GoldenNotch"
        guard panel.runModal() == .OK else { return }
        let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        hiddenApps = Array(Set(apps + ids)).sorted().joined(separator: ",")
    }
}

private struct AppLabel: View {
    let bundleID: String

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        HStack(spacing: 8) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 18, height: 18)
            }
            Text(url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID)
        }
    }
}

// MARK: Coding agents

struct AgentSettings: View {
    @ObservedObject var agents: AgentCenter
    @AppStorage(Prefs.Extra.agentsEnabled) private var enabled = false
    @AppStorage(Prefs.Extra.agentsTimeout) private var timeout = 60.0
    @State private var installed = ClaudeHooksInstaller.isInstalled
    @State private var stale = ClaudeHooksInstaller.pointsElsewhere
    @State private var showPreview = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Toggle("Show Claude Code in the notch", isOn: $enabled)
                if enabled && !installed {
                    Label("Not connected yet, so nothing reaches the notch. Use Review and Connect below.", systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("When Claude Code wants to run something, Allow Once or Deny right from the notch. Nothing is ever allowed for you, and GoldenNotch only talks to Claude Code on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                HStack {
                    Label(installed ? "Connected to Claude Code" : "Not connected to Claude Code", systemImage: installed ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(installed ? .green : .secondary)
                    Spacer()
                    if installed {
                        if stale {
                            Button("Review and Reconnect…") { showPreview = true }
                        }
                        Button("Disconnect", action: uninstall)
                    } else {
                        Button("Review and Connect…") { showPreview = true }
                            .disabled(!enabled)
                    }
                }
                if installed && stale {
                    Label("Connected to an older copy of the app (it was called Brimstash). Reconnect so requests reach this one.", systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Picker("If you don't answer", selection: $timeout) {
                    Text("Move to the terminal after 30 seconds").tag(30.0)
                    Text("Move to the terminal after 1 minute").tag(60.0)
                    Text("Move to the terminal after 2 minutes").tag(110.0)
                }
                if let message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Claude Code")
            } footer: {
                Caption("Connect shows the exact lines first, then adds them to your user settings, ~/.claude/settings.json, next to any hooks you already have. Nothing is replaced and a backup is saved first. Project settings aren't touched. Disconnect removes only GoldenNotch's lines.")
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showPreview) {
            HookPreview(onInstall: install, onCancel: { showPreview = false })
        }
    }

    private func install() {
        showPreview = false
        do {
            let backup = try ClaudeHooksInstaller.install()
            installed = true
            stale = false
            message = backup.map { "Backed up your settings to \($0.lastPathComponent)." } ?? "Created ~/.claude/settings.json."
            agents.update()
        } catch {
            message = error.localizedDescription
        }
    }

    private func uninstall() {
        do {
            try ClaudeHooksInstaller.uninstall()
            installed = false
            stale = false
            message = "Disconnected. Everything else in Claude Code's settings is untouched."
        } catch {
            message = error.localizedDescription
        }
    }
}

struct HookPreview: View {
    var onInstall: () -> Void
    var onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect GoldenNotch to Claude Code?")
                .font(.headline)
            Text("GoldenNotch adds exactly this to ~/.claude/settings.json, keeps everything already there, and saves a backup first.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(ClaudeHooksInstaller.previewText())
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Connect", action: onInstall)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 440)
    }
}

// MARK: Updates

/// Always at the top of Settings, on every tab: the version you have and a button to update.
struct UpdateBar: View {
    @ObservedObject var updates: UpdateService

    private var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        HStack(spacing: 10) {
            if let version = updates.readyVersion {
                Circle().fill(Color.accentColor).frame(width: 8, height: 8)
                Text("GoldenNotch \(version) is ready")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Button("Restart to Update") { updates.restartToUpdate() }
                    .buttonStyle(.borderedProminent)
            } else {
                Text(current.isEmpty ? "GoldenNotch" : "GoldenNotch \(current)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if updates.isAvailable {
                    Button("Check for Updates") { updates.checkNow() }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

struct UpdateSection: View {
    @ObservedObject var updates: UpdateService
    @AppStorage(Prefs.Extra.autoUpdate) private var autoUpdate = true

    var body: some View {
        Section("Updates") {
            if let version = updates.readyVersion {
                HStack {
                    Circle().fill(Color.accentColor).frame(width: 8, height: 8)
                    Text("GoldenNotch \(version) is ready")
                    Spacer()
                    Button("Restart to Update") { updates.restartToUpdate() }
                        .buttonStyle(.borderedProminent)
                }
            }
            if updates.isAvailable {
                Toggle("Check for updates automatically", isOn: $autoUpdate)
                HStack {
                    Text("Every 3 hours and when GoldenNotch opens, sending only the app version. Updates install when you quit, or use Restart to Update.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Check Now") { updates.checkNow() }
                }
            } else {
                Text("This build doesn't check for updates. Download new versions from goldennotch.veermickey.com.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Meeting, privacy dot and device batteries (on the General tab)

struct FeatureToggles: View {
    @AppStorage(Prefs.Extra.meetingMode) private var meetingMode = true
    @AppStorage(Prefs.Extra.meetingLead) private var meetingLead = 5.0
    @AppStorage(Prefs.Extra.privacyDot) private var privacyDot = true
    @AppStorage(Prefs.Extra.deviceBatteries) private var deviceBatteries = true
    @AppStorage(Prefs.Extra.lowDeviceBattery) private var lowDeviceBattery = 20.0

    var body: some View {
        Section("Meetings and devices") {
            Toggle("Count down to video calls", isOn: $meetingMode)
            if meetingMode {
                Picker("Start counting", selection: $meetingLead) {
                    Text("2 minutes before").tag(2.0)
                    Text("5 minutes before").tag(5.0)
                    Text("10 minutes before").tag(10.0)
                }
            }
            Toggle("Show when the mic or camera is on", isOn: $privacyDot)
            Toggle("Show AirPods and keyboard battery", isOn: $deviceBatteries)
            if deviceBatteries {
                Picker("Warn when below", selection: $lowDeviceBattery) {
                    Text("10%").tag(10.0)
                    Text("20%").tag(20.0)
                    Text("30%").tag(30.0)
                }
            }
            Text("Meeting countdowns use events already on your calendar and work with Zoom, Google Meet, Teams and Webex links.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A Settings footer: small, gray, and left-aligned under its section.
struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Clipboard

struct ClipboardSection: View {
    @AppStorage(Prefs.Key.clipboardEnabled) private var enabled = false
    @AppStorage(Prefs.Extra.clipboardLimit) private var limit = 200
    @AppStorage(Prefs.Extra.clipboardHotKey) private var hotKey = HotKeySpec.clipboardDefault.stored
    @AppStorage(Prefs.Extra.clipboardPersist) private var persist = true
    @AppStorage(Prefs.Extra.clipboardSaveSecrets) private var saveSecrets = true
    @AppStorage(Prefs.Extra.clipboardPlain) private var alwaysPlain = false
    @State private var canPaste = ClipboardPaster.isAllowed
    @AppStorage(Prefs.Extra.clipboardInNotch) private var inNotch = false
    @AppStorage(Prefs.Extra.clipboardKeepDays) private var keepDays = 0
    @AppStorage(Prefs.Extra.cleanLinks) private var cleanLinks = false
    @AppStorage(Prefs.Extra.cleanLinkExtra) private var cleanExtra = ""
    @AppStorage(Prefs.Extra.clipboardAutoClear) private var autoClear = 0.0
    @AppStorage(Prefs.Extra.plainPasteHotKey) private var plainHotKey = ""
    @AppStorage(Prefs.Extra.clipboardIgnoredApps) private var ignoredStored: String = ClipboardHistory.defaultIgnoredApps.joined(separator: ",")
    @State private var recording = false
    @State private var monitor: Any?
    @State private var showApps = false

    private var ignored: [String] { ignoredStored.split(separator: ",").map(String.init) }

    var body: some View {
        Section {
            Toggle("Clean copied links (removes tracking tags like utm_source and fbclid)", isOn: $cleanLinks)
            if cleanLinks {
                TextField("Also remove these tags", text: $cleanExtra, prompt: Text("ref, source"))
                    .padding(.leading, 18)
            }
            HotKeyRow(title: "Shortcut to paste as plain text", stored: $plainHotKey)
            Picker("Empty the clipboard", selection: $autoClear) {
                Text("Never").tag(0.0)
                Text("30 seconds after copying").tag(30.0)
                Text("2 minutes after copying").tag(120.0)
                Text("10 minutes after copying").tag(600.0)
            }
            if autoClear > 0 { Caption("Also emptied when the screen locks. Your clipboard history is kept.") }
            Toggle("Keep clipboard history", isOn: $enabled)
            if enabled, !canPaste {
                HStack {
                    Caption("To paste with one click, allow GoldenNotch in System Settings, Privacy & Security, Accessibility. If it's already on there but pasting still doesn't work, turn it off and on again.")
                    Button("Allow…") { ClipboardPaster.openAccessSettings() }
                }
                .padding(.leading, 18)
            }
            Toggle("Paste without formatting", isOn: $alwaysPlain)
                .disabled(!enabled)
                .padding(.leading, 18)
            Toggle("Keep history after quitting, restarts and updates", isOn: $persist)
                .disabled(!enabled)
                .padding(.leading, 18)
            Toggle("Save API keys and tokens (shown masked, kept in your Keychain)", isOn: $saveSecrets)
                .disabled(!enabled)
                .padding(.leading, 18)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shortcut to open clipboard history")
                    Text(recording ? "Press the keys you want, or Esc to cancel" : "Click the shortcut to change it")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    recording ? stopRecording() : startRecording()
                } label: {
                    Text(recording ? "Press a shortcut…" : (HotKeySpec(stored: hotKey) ?? .clipboardDefault).title)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .frame(minWidth: 90)
                }
                .help("Click, then press the keys you want. It needs Control, Option or Command.")
                if hotKey != HotKeySpec.clipboardDefault.stored {
                    Button("Reset") { hotKey = HotKeySpec.clipboardDefault.stored }
                }
            }
            Picker("The shortcut opens", selection: $inNotch) {
                Text("A window in the middle of the screen").tag(false)
                Text("The notch").tag(true)
            }
            Picker("Keep items for", selection: $keepDays) {
                Text("Until the limit below").tag(0)
                Text("1 day").tag(1)
                Text("7 days").tag(7)
                Text("1 month").tag(30)
                Text("3 months").tag(90)
            }
            Picker("Remember", selection: $limit) {
                Text("50 items").tag(50)
                Text("100 items").tag(100)
                Text("200 items").tag(200)
                Text("500 items").tag(500)
            }
            DisclosureGroup("Never keep copies from \(ignored.count) apps", isExpanded: $showApps) {
                ForEach(ignored, id: \.self) { bundleID in
                    HStack {
                        IgnoredAppLabel(bundleID: bundleID)
                        Spacer()
                        Button {
                            ignoredStored = ignored.filter { $0 != bundleID }.joined(separator: ",")
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button("Add App…", action: addApp)
            }
        } header: {
            Text("Clipboard")
        } footer: {
            Caption("Click an item to paste it into the app you were using. Shift-click pastes plain text and Command-click only copies. With the keyboard: Return pastes, Shift-Return pastes as plain text, Command-Return only copies, Command-1 to 9 pastes that item, Shift-Command-P pins, Command-P filters by type and Command-K shows every action. Text in copied images is read on this Mac so you can search it. Pressing Command-V for you needs Accessibility permission; without it, the item is copied and you paste. History is saved on this Mac only, readable by your account only. With Keep history after quitting off, only pinned items are saved.")
        }
        .onDisappear(perform: stopRecording)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            canPaste = ClipboardPaster.isAllowed
        }
    }

    private func startRecording() {
        recording = true
        NotificationCenter.default.post(name: HotKeySpec.recording, object: true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels
                stopRecording()
                return nil
            }
            if let spec = HotKeySpec(event: event) {
                hotKey = spec.stored
                stopRecording()
                return nil
            }
            NSSound.beep()
            return nil
        }
    }

    private func stopRecording() {
        if recording { NotificationCenter.default.post(name: HotKeySpec.recording, object: false) }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = "Ignore"
        guard panel.runModal() == .OK else { return }
        let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        ignoredStored = Array(Set(ignored + ids)).sorted().joined(separator: ",")
    }
}

private struct IgnoredAppLabel: View {
    let bundleID: String

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        HStack(spacing: 8) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 16, height: 16)
            }
            Text(url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID)
                .foregroundStyle(url == nil ? .secondary : .primary)
        }
    }
}

/// Lists Buddy's per-app guides with Open, Rebuild and Delete.
struct AppGuidesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var guides: [AppGuides.Summary] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("App guides")
                .font(.headline)
            Text("Buddy keeps one small guide per app you ask about, on this Mac only: the app's menus and shortcuts (if Buddy may read them), its built-in help, and steps you marked as working. It's sent with questions about that app. Guides rebuild when an app updates; your saved steps stay.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            if guides.isEmpty {
                Text("No guides yet. Ask Buddy about an app and one appears here.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                List(guides) { guide in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(guide.appName)
                            Text(detail(guide))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open") { NSWorkspace.shared.open(guide.url) }
                        Button("Rebuild") {
                            AppGuides.rebuild(guide.bundleID)
                            reload()
                        }
                        .help("Reads the app's menus and help again on your next question. Saved steps stay.")
                        Button("Delete", role: .destructive) {
                            AppGuides.delete(guide.bundleID)
                            reload()
                        }
                    }
                }
                .frame(minHeight: 200)
            }

            HStack {
                Button("Show in Finder") {
                    try? FileManager.default.createDirectory(at: AppGuides.folder, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([AppGuides.folder])
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear(perform: reload)
    }

    private func detail(_ guide: AppGuides.Summary) -> String {
        var parts: [String] = []
        if !guide.version.isEmpty, guide.version != "rebuild" { parts.append("Version \(guide.version)") }
        if guide.version == "rebuild" { parts.append("Rebuilds on your next question") }
        parts.append(guide.recipes == 1 ? "1 saved answer" : "\(guide.recipes) saved answers")
        parts.append(ByteCountFormatter.string(fromByteCount: Int64(guide.size), countStyle: .file))
        return parts.joined(separator: " · ")
    }

    private func reload() {
        guides = AppGuides.all()
    }
}

/// Which calendars show in the notch, grouped by account, plus how to add Google Calendar.
struct CalendarPicker: View {
    @ObservedObject var calendar: CalendarService
    @AppStorage(Prefs.Extra.hiddenCalendars) private var hidden = ""
    @State private var expanded = false

    private var accounts: [String] {
        var seen: [String] = []
        for item in calendar.calendars where !seen.contains(item.account) { seen.append(item.account) }
        return seen
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            ForEach(accounts, id: \.self) { account in
                Text(account)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                ForEach(calendar.calendars.filter { $0.account == account }) { item in
                    Toggle(isOn: listMember($hidden, item.id, present: false)) {
                        HStack(spacing: 6) {
                            Circle().fill(Color(nsColor: item.color ?? .gray)).frame(width: 8, height: 8)
                            Text(item.title)
                        }
                    }
                }
            }
            if calendar.calendars.isEmpty {
                Caption("No calendars yet. Allow calendar access when macOS asks, or add an account below.")
            }
        } label: {
            let shown = calendar.calendars.filter { !hidden.split(separator: ",").map(String.init).contains($0.id) }.count
            Text("Calendars: \(shown) of \(calendar.calendars.count) shown")
        }
        .onAppear { calendar.refresh() }
        .onChange(of: hidden) { _ in calendar.refresh() }
        HStack {
            Caption("Google Calendar: add your Google account in System Settings, Internet Accounts, and turn on Calendars. It shows up here by itself.")
            Spacer()
            Button("Open Internet Accounts") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}

/// The to-do list: on this Mac, or one of your Apple Reminders lists.
struct TodoSettings: View {
    @ObservedObject var store = TodoStore.shared
    @AppStorage(Prefs.Extra.todosUseReminders) private var useReminders = false
    @AppStorage(Prefs.Extra.todosRemindersList) private var listID = ""
    @State private var message: String?

    var body: some View {
        Section {
            Toggle("Use Apple Reminders", isOn: Binding(
                get: { useReminders },
                set: { on in
                    if on {
                        store.enableReminders { granted in
                            useReminders = granted
                            message = granted ? "Your open to-dos are now in Reminders." : "GoldenNotch can't open Reminders. Allow it in System Settings, Privacy & Security, Reminders."
                        }
                    } else {
                        useReminders = false
                        store.disableReminders()
                        message = "Your open to-dos are saved on this Mac again. Reminders keeps its copies."
                    }
                }
            ))
            if useReminders {
                Picker("List", selection: $listID) {
                    Text("Default list").tag("")
                    ForEach(store.reminderLists, id: \.id) { list in
                        Text(list.title).tag(list.id)
                    }
                }
                .onAppear { store.loadReminderLists() }
                .onChange(of: listID) { _ in store.reload() }
            }
            if let message { Caption(message) }
        } header: {
            Text("To-do list")
        } footer: {
            Caption("Off: your to-dos are saved on this Mac only. On: the list is a Reminders list, so it syncs to your iPhone and anywhere Reminders syncs. Turning it on moves your open to-dos into that list. Reordering works only for the list on this Mac.")
        }
    }
}

// MARK: Screenshots

struct ScreenshotPrivacySection: View {
    @AppStorage(Prefs.Extra.redactShots) private var redact = true
    @AppStorage(Prefs.Extra.redactKeep) private var keep = ""
    @AppStorage(Prefs.Extra.redactOnCapture) private var onCapture = true
    @AppStorage(Prefs.Extra.screenshotHotKey) private var hotKey = ""
    @AppStorage(Prefs.Extra.redactAlways) private var always = ""

    var body: some View {
        Section {
            HotKeyRow(title: "Shortcut to take a screenshot", stored: $hotKey)
            Toggle("Hide private text in new screenshots as they are saved", isOn: $onCapture)
            Caption("Email addresses, phone, card, account and Social Security numbers, keys, and whatever follows a label like \"Password:\" are covered with solid black. The text is found on this Mac. The untouched original is kept for a week: right-click the screenshot in the Shots tab and choose Restore Original.")
            Toggle("Also when you copy or drag an older screenshot from the Shots tab", isOn: $redact)
            TextField("Never hide", text: $keep, prompt: Text("support@example.com, example.com"))
                .disabled(!redact && !onCapture)
            TextField("Always hide", text: $always, prompt: Text("your name, a project name"))
                .disabled(!redact && !onCapture)
            Caption("Separate entries with commas.")
        } header: {
            Text("Screenshots")
        }
        .onChange(of: keep) { _ in ScreenshotStore.forgetAnalyses() }
        .onChange(of: always) { _ in ScreenshotStore.forgetAnalyses() }
    }
}

struct ProjectionSection: View {
    @AppStorage(Prefs.Extra.projectionHotKey) private var hotKey = Prefs.projectionHotKeyDefault

    var body: some View {
        Section {
            HotKeyRow(title: "Shortcut to choose Extend or Mirror", stored: $hotKey)
            Caption("Works like Windows + P. The shortcut is only active while a second display is connected, so other apps keep it the rest of the time.")
        } header: {
            Text("Second display")
        }
    }
}

/// Click, press keys, done: records one global shortcut. Empty means none.
struct HotKeyRow: View {
    let title: String
    @Binding var stored: String
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(recording ? "Press the keys you want, or Esc to cancel" : "Click to set it. It needs Control, Option or Command.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Press a shortcut…" : (HotKeySpec(stored: stored)?.title ?? "None"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .frame(minWidth: 90)
            }
            if !stored.isEmpty {
                Button("Clear") { stored = "" }
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        NotificationCenter.default.post(name: HotKeySpec.recording, object: true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            if let spec = HotKeySpec(event: event) {
                stored = spec.stored
                stop()
                return nil
            }
            NSSound.beep()
            return nil
        }
    }

    private func stop() {
        if recording { NotificationCenter.default.post(name: HotKeySpec.recording, object: false) }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
