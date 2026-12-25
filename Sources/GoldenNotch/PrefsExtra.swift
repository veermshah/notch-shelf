import AppKit
import Foundation
import SwiftUI

// Settings added in 0.6: layout, display rules, motion, live activity picks and the newer features.
// Lists are stored as comma-separated strings so SwiftUI's @AppStorage can bind to them directly.
extension Prefs {
    enum Extra {
        static let fullScreenMode = "fullScreenMode"
        static let showOn = "showOn"
        static let hiddenApps = "hiddenApps"
        static let ignoredPlayers = "ignoredPlayers"
        static let reduceMotion = "reduceMotion"
        static let tabOrder = "tabOrder"
        static let hiddenTabs = "hiddenTabs"
        static let hiddenHomeCards = "hiddenHomeCards"
        static let panelWidth = "panelWidth"
        static let blockedActivities = "blockedActivities"
        static let agentsEnabled = "agentsEnabled"
        static let agentsTimeout = "agentsTimeout"
        static let meetingMode = "meetingMode"
        static let meetingLead = "meetingLead"
        static let privacyDot = "privacyDot"
        static let prompterSpeed = "prompterSpeed"
        static let prompterSize = "prompterSize"
        static let prompterWidth = "prompterWidth"
        static let prompterHidden = "prompterHidden"
        static let prompterPositions = "prompterPositions"
        static let autoUpdate = "autoUpdate"
        static let deviceBatteries = "deviceBatteries"
        static let lowDeviceBattery = "lowDeviceBattery"
        static let hideFromCapture = "hideFromCapture"
        static let agentsFollowPointer = "agentsFollowPointer"
        static let hoverOpens = "hoverOpens"
        static let clipboardLimit = "clipboardLimit"
        static let clipboardIgnoredApps = "clipboardIgnoredApps"
        static let clipboardHotKey = "clipboardHotKey"
        static let clipboardPersist = "clipboardPersist"
        static let hiddenCalendars = "hiddenCalendars"
        static let todosUseReminders = "todosUseReminders"
        static let clipboardInNotch = "clipboardInNotch"
        static let clipboardKeepDays = "clipboardKeepDays"
        static let claudeLimits = "claudeLimits"
        static let clipboardSaveSecrets = "clipboardSaveSecrets"
        static let todosRemindersList = "todosRemindersList"
        static let shelfShake = "shelfShake"
        static let shakeSquare = "shakeSquare"
        static let cleanLinks = "cleanLinks"
        static let cleanLinkExtra = "cleanLinkExtra"
        static let snippetsEnabled = "snippetsEnabled"
        static let quitGuard = "quitGuard"
        static let typeAhead = "typeAhead"
        static let graphCalcHotKey = "graphCalcHotKey"
        static let clipboardAutoClear = "clipboardAutoClear"
        static let clipboardPlain = "clipboardPlain"
        static let plainPasteHotKey = "plainPasteHotKey"
        static let buddyWorkspaceID = "buddyWorkspaceID"
        static let redactShots = "redactShots"
        static let redactOnCapture = "redactOnCapture"
        static let screenshotHotKey = "screenshotHotKey"
        static let projectionHotKey = "projectionHotKey"
        static let buddyCompanion = "buddyCompanion"
        static let buddyQuietWhileListening = "buddyQuietWhileListening"
        static let buddyControl = "buddyControl"
        static let buddyPace = "buddyPace"
        static let buddyAlwaysOn = "buddyAlwaysOn"
        static let buddyGlow = "buddyGlow"
        static let buddyInstructions = "buddyInstructions"
        static let buddyQuickCommands = "buddyQuickCommands"
        static let kokoroVoice = "kokoroVoice"
        static let snapCommandArrows = "snapCommandArrows"
        static let redactKeep = "redactKeep"
        static let redactAlways = "redactAlways"
        static let systemHUD = "systemHUD"
        static let notchGestures = "notchGestures"
        static let onlineLyrics = "onlineLyrics"
        static let lyricsInNotch = "lyricsInNotch"
        static let showLyrics = "showLyrics"
        static let downloads = "downloads"
        static let downloadsToShelf = "downloadsToShelf"
        static let signals = "signals"
        static let snapZones = "snapZones"
        static let lockScreenPlayer = "lockScreenPlayer"
        static let worldClocks = "worldClocks"
        static let worldClocksDefault = "Europe/London,Asia/Tokyo"
        static var signalsDefault: String { StatusSignal.onByDefault.map(\.rawValue).joined(separator: ",") }
    }

    enum FullScreenMode: String, CaseIterable, Identifiable {
        case hide, activities, show
        var id: String { rawValue }
        var title: String {
            switch self {
            case .hide: return "Hide completely"
            case .activities: return "Show activities only"
            case .show: return "Show as usual"
            }
        }
    }

    enum ShowOn: String, CaseIterable, Identifiable {
        case builtIn, pointer, all
        var id: String { rawValue }
        var title: String {
            switch self {
            case .builtIn: return "Built-in display"
            case .pointer: return "Display with the pointer"
            case .all: return "All displays"
            }
        }
    }

    enum MotionChoice: String, CaseIterable, Identifiable {
        case system, reduce, full
        var id: String { rawValue }
        var title: String {
            switch self {
            case .system: return "Follow macOS"
            case .reduce: return "Reduce motion"
            case .full: return "Full motion"
            }
        }
    }

    enum PanelWidth: String, CaseIterable, Identifiable {
        case compact, standard, wide
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var points: CGFloat {
            switch self {
            case .compact: return 700
            case .standard: return 800
            case .wide: return 920
            }
        }
    }

    static func list(_ key: String) -> [String] {
        (defaults.string(forKey: key) ?? "").split(separator: ",").map(String.init).filter { !$0.isEmpty }
    }

    static func setList(_ key: String, _ values: [String]) {
        defaults.set(values.joined(separator: ","), forKey: key)
    }

    static var fullScreenMode: FullScreenMode {
        FullScreenMode(rawValue: defaults.string(forKey: Extra.fullScreenMode) ?? "") ?? .hide
    }

    static var showOn: ShowOn {
        ShowOn(rawValue: defaults.string(forKey: Extra.showOn) ?? "") ?? .builtIn
    }

    /// Bundle ids of apps that hide GoldenNotch while they are frontmost.
    static var hiddenApps: Set<String> { Set(list(Extra.hiddenApps)) }

    /// Players whose playback GoldenNotch ignores ("Spotify", "Music").
    static var ignoredPlayers: Set<String> { Set(list(Extra.ignoredPlayers)) }

    static var motion: MotionChoice {
        MotionChoice(rawValue: defaults.string(forKey: Extra.reduceMotion) ?? "") ?? .system
    }

    static var panelWidth: PanelWidth {
        PanelWidth(rawValue: defaults.string(forKey: Extra.panelWidth) ?? "") ?? .standard
    }

    /// Tabs added in later versions go next to a related tab for people who already arranged theirs.
    private static let newTabAnchors: [NotchTab: NotchTab] = [.screenshots: .shelf, .todos: .notes, .system: .controls]
    /// Search sits right after Home unless you move it.
    private static let leadingTabs: [NotchTab] = [.search]

    /// The saved order plus any tab it doesn't have yet.
    static func completeTabOrder(_ stored: [NotchTab]) -> [NotchTab] {
        var order = stored.filter { $0 != .home }
        for tab in NotchTab.allCases where tab != .home && !order.contains(tab) {
            if leadingTabs.contains(tab) {
                order.insert(tab, at: 0)
            } else if let anchor = newTabAnchors[tab], let index = order.firstIndex(of: anchor) {
                order.insert(tab, at: index + 1)
            } else if let agents = order.firstIndex(of: .agents) {
                order.insert(tab, at: agents)
            } else {
                order.append(tab)
            }
        }
        return order
    }

    /// The tabs to show, in order. Home always comes first and can't be hidden.
    static var visibleTabs: [NotchTab] {
        let stored = list(Extra.tabOrder).compactMap(NotchTab.init(rawValue:))
        var order = stored.filter { $0 != .home }
        order = completeTabOrder(order)
        let hidden = Set(list(Extra.hiddenTabs))
        return [.home] + order.filter {
            !hidden.contains($0.rawValue) && ($0 != .agents || agentsEnabled) && ($0 != .buddy || Prefs.buddyEnabled)
        }
    }

    /// How many tabs could show (hidden ones left out), for a tab pitch that doesn't change when a feature turns on.
    static var possibleTabCount: Int {
        let hidden = Set(list(Extra.hiddenTabs))
        return NotchTab.allCases.filter { $0 == .home || !hidden.contains($0.rawValue) }.count
    }

    static func activityAllowed(_ kind: ActivityKind) -> Bool {
        // With the macOS pop-ups replaced, the notch is the only place a level shows.
        if kind == .volume || kind == .brightness, systemHUD { return true }
        return kind == .other || !list(Extra.blockedActivities).contains(kind.rawValue)
    }

    static var agentsEnabled: Bool { bool(Extra.agentsEnabled, default: false) }
    /// Seconds to wait for Allow or Deny before letting the terminal ask instead.
    static var agentsTimeout: Double { defaults.object(forKey: Extra.agentsTimeout) as? Double ?? 60 }
    static var meetingMode: Bool { bool(Extra.meetingMode, default: true) }
    static var meetingLead: Double { defaults.object(forKey: Extra.meetingLead) as? Double ?? 5 }
    static var privacyDot: Bool { bool(Extra.privacyDot, default: true) }
    static var autoUpdate: Bool { bool(Extra.autoUpdate, default: true) }
    static var deviceBatteries: Bool { bool(Extra.deviceBatteries, default: true) }
    /// Keep the notch out of screen shares and recordings (macOS's window sharing setting).
    static var hideFromCapture: Bool { bool(Extra.hideFromCapture, default: true) }
    static var agentsFollowPointer: Bool { bool(Extra.agentsFollowPointer, default: true) }
    /// Off: the notch opens on a click instead of when the pointer touches it.
    static var hoverOpens: Bool { bool(Extra.hoverOpens, default: true) }
    static var clipboardHotKey: HotKeySpec {
        defaults.string(forKey: Extra.clipboardHotKey).flatMap(HotKeySpec.init(stored:)) ?? .clipboardDefault
    }
    /// The clipboard shortcut opens the notch instead of the window in the middle of the screen.
    static var clipboardInNotch: Bool { bool(Extra.clipboardInNotch, default: false) }

    /// The to-do list lives in Apple Reminders instead of on this Mac only.
    static var todosUseReminders: Bool { bool(Extra.todosUseReminders, default: false) }
    /// The Reminders list to use (identifier); empty means your default list.
    static var todosRemindersList: String { defaults.string(forKey: Extra.todosRemindersList) ?? "" }

    /// Calendars (by identifier) left out of the Calendar tab and event heads-ups.
    static var hiddenCalendars: Set<String> { Set(list(Extra.hiddenCalendars)) }

    /// Always paste from the history without formatting.
    static var clipboardPlain: Bool { bool(Extra.clipboardPlain, default: false) }
    /// Keep clipboard history after quitting, restarting or updating. On by default.
    static var clipboardPersist: Bool { bool(Extra.clipboardPersist, default: true) }
    /// Keep API keys and tokens (masked, text in the Keychain) instead of skipping them.
    static var clipboardSaveSecrets: Bool { bool(Extra.clipboardSaveSecrets, default: true) }
    static var clipboardLimit: Int { (defaults.object(forKey: Extra.clipboardLimit) as? Int) ?? 200 }
    /// Unpinned items older than this many days are forgotten; 0 keeps them until the item limit.
    /// Show the plan's session and weekly limits on the Claude card (uses Claude Code's sign-in).
    static var claudeLimits: Bool { bool(Extra.claudeLimits, default: true) }
    static var clipboardKeepDays: Int { (defaults.object(forKey: Extra.clipboardKeepDays) as? Int) ?? 0 }
    /// Apps whose copies are never kept: the password managers, plus any you add.
    static var clipboardIgnoredApps: Set<String> {
        let stored = defaults.string(forKey: Extra.clipboardIgnoredApps)
        return stored == nil ? Set(ClipboardHistory.defaultIgnoredApps) : Set(list(Extra.clipboardIgnoredApps))
    }
    /// Shake while dragging a file to open the shelf (off by default; watches mouse drags only while on).
    static var shelfShake: Bool { bool(Extra.shelfShake, default: false) }
    /// Copying or dragging a screenshot out of the Shots tab hides private text (the file itself is untouched).
    static var redactShots: Bool { bool(Extra.redactShots, default: true) }
    /// A new screenshot file has its private text covered as soon as it is saved (the original is kept a week).
    static var redactOnCapture: Bool { bool(Extra.redactOnCapture, default: true) }
    /// Your shortcut for Take Screenshot; none until you set one.
    static var screenshotHotKey: HotKeySpec? { defaults.string(forKey: Extra.screenshotHotKey).flatMap(HotKeySpec.init(stored:)) }
    /// Buddy shows beside the pointer while you talk to it (what it hears, thinking, the answer).
    static var buddyCompanion: Bool { bool(Extra.buddyCompanion, default: true) }
    /// Turn the Mac down while Buddy listens, so it hears you over music or a video.
    static var buddyQuietWhileListening: Bool { bool(Extra.buddyQuietWhileListening, default: true) }
    /// Buddy may use the mouse and keyboard when you ask it to do something. Off until you turn it on.
    static var buddyControl: Bool { bool(Extra.buddyControl, default: false) }
    /// Buddy waits for its name without any keys held. Off until you turn it on: it keeps the microphone on.
    static var buddyAlwaysOn: Bool { bool(Extra.buddyAlwaysOn, default: false) }
    /// Gold light behind the notch that moves with Buddy's voice.
    static var buddyGlow: Bool { bool(Extra.buddyGlow, default: true) }
    static var buddyPace: BuddyPace { defaults.string(forKey: Extra.buddyPace).flatMap(BuddyPace.init(rawValue:)) ?? .balanced }
    /// What Buddy should always know or do ("Use Apple Mail for email"). Sent with each question.
    static var buddyInstructions: String {
        String((defaults.string(forKey: Extra.buddyInstructions) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
    }
    /// "Scroll down" and "open Safari" happen at once, without asking Claude.
    static var buddyQuickCommands: Bool { bool(Extra.buddyQuickCommands, default: true) }
    /// Command-Left and Command-Right snap the window to that half, like the Windows key.
    static var snapCommandArrows: Bool { bool(Extra.snapCommandArrows, default: false) }
    /// Which Kokoro voice Buddy speaks with (the model's speaker number).
    static var kokoroVoice: Int { defaults.object(forKey: Extra.kokoroVoice) as? Int ?? 3 }
    /// Command-Shift-P unless you change it. Kept in step with the Settings row's starting value.
    static let projectionHotKeyDefault = "35:768"
    /// Your shortcut for the Extend / Mirror picker. Only registered while a second display is connected.
    static var projectionHotKey: HotKeySpec? {
        HotKeySpec(stored: defaults.string(forKey: Extra.projectionHotKey) ?? projectionHotKeyDefault)
    }
    /// Text that is never hidden, and words that always are.
    static var redactKeep: [String] { list(Extra.redactKeep).map { $0.trimmingCharacters(in: .whitespaces) } }
    static var redactAlways: [String] { list(Extra.redactAlways).map { $0.trimmingCharacters(in: .whitespaces) } }
    /// The workspace an organization-wide Claude API key should use (sent as anthropic-workspace-id). Empty for none.
    static var buddyWorkspaceID: String {
        let value = (defaults.string(forKey: Extra.buddyWorkspaceID) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Only what a header can safely carry.
        return value.count <= 200 && value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) ? value : ""
    }
    /// Remove tracking tags from links as you copy them (off by default: it changes what's on the clipboard).
    static var cleanLinks: Bool { bool(Extra.cleanLinks, default: false) }
    /// Extra tag names of your own to remove from links.
    static var cleanLinkExtraNames: Set<String> { LinkCleaner.names(from: defaults.string(forKey: Extra.cleanLinkExtra) ?? "") }
    /// Command-Shift-J unless you change it; empty turns the shortcut off.
    static let graphCalcHotKeyDefault = "38:768"
    static var graphCalcHotKey: HotKeySpec? {
        HotKeySpec(stored: defaults.string(forKey: Extra.graphCalcHotKey) ?? graphCalcHotKeyDefault)
    }
    /// Suggest the next words as you type; off until you turn it on (it sends what you're typing to Claude).
    static var typeAhead: Bool { bool(Extra.typeAhead, default: false) }
    /// Command-Q only quits when held; off until you turn it on.
    static var quitGuard: Bool { bool(Extra.quitGuard, default: false) }
    /// Text snippets expand as you type; off until you turn it on.
    static var snippetsEnabled: Bool { bool(Extra.snippetsEnabled, default: false) }
    /// Seconds after a copy before the clipboard is emptied; 0 is never.
    static var clipboardAutoClear: Double { defaults.double(forKey: Extra.clipboardAutoClear) }
    /// Your shortcut for Paste as Plain Text; none until you set one.
    static var plainPasteHotKey: HotKeySpec? { defaults.string(forKey: Extra.plainPasteHotKey).flatMap(HotKeySpec.init(stored:)) }
    /// A shake opens a small drop square beside the pointer instead of the shelf in the notch.
    static var shakeSquare: Bool { bool(Extra.shakeSquare, default: true) }
    /// Volume, brightness and the keyboard light show in the notch instead of the macOS pop-ups; off until you turn it on.
    static var systemHUD: Bool { bool(Extra.systemHUD, default: false) }
    /// Swipes with two fingers on the closed notch.
    static var notchGestures: Bool { bool(Extra.notchGestures, default: true) }
    /// Look up lyrics at lrclib.net; off until you turn it on (it sends the song's title and artist).
    static var onlineLyrics: Bool { bool(Extra.onlineLyrics, default: false) }
    /// The line being sung, under the closed notch.
    static var lyricsInNotch: Bool { bool(Extra.lyricsInNotch, default: false) }
    static var showLyrics: Bool { bool(Extra.showLyrics, default: false) }
    /// Progress of files on their way into Downloads; off until you turn it on (macOS asks about the folder).
    static var downloads: Bool { bool(Extra.downloads, default: false) }
    static var downloadsToShelf: Bool { bool(Extra.downloadsToShelf, default: false) }
    /// The small system changes that show in the notch for a moment.
    static var signals: Set<StatusSignal> {
        guard let stored = defaults.string(forKey: Extra.signals) else { return Set(StatusSignal.onByDefault) }
        return Set(stored.split(separator: ",").compactMap { StatusSignal(rawValue: String($0)) })
    }
    /// Drag a window to the notch to pick a layout; part of window snapping.
    static var snapZones: Bool { bool(Extra.snapZones, default: true) }
    /// Experimental: what's playing on the lock screen.
    static var lockScreenPlayer: Bool { bool(Extra.lockScreenPlayer, default: false) }
    static var lowDeviceBattery: Double { defaults.object(forKey: Extra.lowDeviceBattery) as? Double ?? 20 }
}

/// What a closed-notch live activity is about, so each kind can be turned off in Settings.
enum ActivityKind: String, CaseIterable, Identifiable {
    case music, timer, charging, lowBattery, bluetooth, devices, events, meeting, volume
    case brightness, downloads, status
    case shelf, screenshots, awake, eyeBreak, buddy, agents, privacy, windows, claude, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: return "Music"
        case .timer: return "Timer"
        case .charging: return "Plugging in"
        case .lowBattery: return "Low battery"
        case .bluetooth: return "Bluetooth connects"
        case .devices: return "Device batteries"
        case .events: return "Events starting"
        case .meeting: return "Meeting countdown"
        case .volume: return "Volume"
        case .brightness: return "Brightness"
        case .downloads: return "Downloads"
        case .status: return "Focus, recording and other status changes"
        case .shelf: return "Shelf"
        case .screenshots: return "New screenshots"
        case .awake: return "Keep Awake"
        case .eyeBreak: return "Eye breaks"
        case .buddy: return "Buddy"
        case .agents: return "Claude Code"
        case .privacy: return "Mic and camera dot"
        case .windows: return "Window snapping"
        case .claude: return "Claude usage, when nothing else is showing"
        case .other: return "Other"
        }
    }

    /// The kinds a person can turn off.
    static var choosable: [ActivityKind] { allCases.filter { $0 != .other } }
}

/// Springs, or a short fade when motion should be reduced.
enum Motion {
    static var reduced: Bool {
        switch Prefs.motion {
        case .reduce: return true
        case .full: return false
        case .system: return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
    }

    static func spring(response: Double = 0.38, dampingFraction: Double = 0.8) -> Animation {
        reduced ? .easeInOut(duration: 0.15) : .spring(response: response, dampingFraction: dampingFraction)
    }
}
