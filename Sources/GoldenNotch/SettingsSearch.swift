import SwiftUI

enum SettingsPage: Hashable {
    case general, layout, displays, agents

    var title: String {
        switch self {
        case .general: return "General"
        case .layout: return "Layout"
        case .displays: return "Displays"
        case .agents: return "Claude Code"
        }
    }
}

/// One setting you can search for: its name, extra words people might type, and where it lives.
struct SettingsSearchItem: Identifiable {
    let title: String
    let page: SettingsPage
    /// The section to scroll to on the General page.
    var section: String? = nil
    var sectionTitle: String
    var keywords: String = ""
    var id: String { title + sectionTitle }

    static let all: [SettingsSearchItem] = [
        .init(title: "Weather location", page: .general, section: "weather", sectionTitle: "Weather", keywords: "city place temperature forecast"),
        .init(title: "Temperature units", page: .general, section: "weather", sectionTitle: "Weather", keywords: "celsius fahrenheit"),
        .init(title: "Open when the pointer touches the notch", page: .general, section: "notch", sectionTitle: "Notch", keywords: "hover open"),
        .init(title: "Haptic tap when it opens", page: .general, section: "notch", sectionTitle: "Notch", keywords: "trackpad feedback"),
        .init(title: "Keep shelf files", page: .general, section: "notch", sectionTitle: "Notch", keywords: "shelf retention clear files"),
        .init(title: "Shake a file to catch it", page: .general, section: "notch", sectionTitle: "Notch", keywords: "drag shake drop square"),
        .init(title: "Show your calendar", page: .general, section: "notch", sectionTitle: "Notch", keywords: "events google calendar icloud"),
        .init(title: "Calendars shown", page: .general, section: "notch", sectionTitle: "Notch", keywords: "google calendar picker accounts internet accounts"),
        .init(title: "Heads-up when an event starts", page: .general, section: "notch", sectionTitle: "Notch", keywords: "meeting alert"),
        .init(title: "Show what's playing", page: .general, section: "music", sectionTitle: "Music", keywords: "now playing spotify apple music youtube"),
        .init(title: "Show the new song when it changes", page: .general, section: "music", sectionTitle: "Music", keywords: "track"),
        .init(title: "Load Spotify album art", page: .general, section: "music", sectionTitle: "Music", keywords: "cover artwork"),
        .init(title: "Show volume changes", page: .general, section: "levels", sectionTitle: "Volume and brightness", keywords: "sound hud"),
        .init(title: "Replace the macOS volume and brightness pop-ups", page: .general, section: "levels", sectionTitle: "Volume and brightness", keywords: "hud osd keyboard backlight light keys indicator overlay"),
        .init(title: "Look up lyrics that follow the song", page: .general, section: "lyrics", sectionTitle: "Lyrics and lock screen", keywords: "synced karaoke words lrclib line"),
        .init(title: "Show the line being sung under the notch", page: .general, section: "lyrics", sectionTitle: "Lyrics and lock screen", keywords: "synced lyrics closed"),
        .init(title: "What's playing on the lock screen", page: .general, section: "lyrics", sectionTitle: "Lyrics and lock screen", keywords: "locked player widget experimental"),
        .init(title: "Show downloads in the notch", page: .general, section: "status", sectionTitle: "Downloads", keywords: "progress browser chrome safari file finished shelf"),
        .init(title: "Focus, recording, Caps Lock and keyboard language", page: .general, section: "status", sectionTitle: "Status changes", keywords: "do not disturb dnd input source screen sharing vpn wifi network offline unlock"),
        .init(title: "Swipe on the notch", page: .general, section: "notch", sectionTitle: "Notch", keywords: "gesture trackpad two fingers next song previous open close"),
        .init(title: "Drag a window to the notch to pick a layout", page: .general, section: "controls", sectionTitle: "Controls", keywords: "snap zones tiling layout drag"),
        .init(title: "Eye break reminders", page: .general, section: "controls", sectionTitle: "Controls", keywords: "20-20-20 eyes"),
        .init(title: "Keep Awake keeps the display on", page: .general, section: "controls", sectionTitle: "Controls", keywords: "caffeinate sleep"),
        .init(title: "Bluetooth quick connect", page: .general, section: "controls", sectionTitle: "Controls", keywords: "airpods headphones"),
        .init(title: "Snap windows with shortcuts", page: .general, section: "controls", sectionTitle: "Controls", keywords: "window tiling gap"),
        .init(title: "Circle to search", page: .general, section: "controls", sectionTitle: "Controls", keywords: "control option command hold circle"),
        .init(title: "Shortcut to take a screenshot", page: .general, section: "screenshots", sectionTitle: "Screenshots", keywords: "hotkey keybind capture command shift 4"),
        .init(title: "Shortcut to choose Extend or Mirror", page: .general, section: "projection", sectionTitle: "Second display", keywords: "projector project windows p command shift p monitor external display duplicate hotkey"),
        .init(title: "Hide private text in screenshots", page: .general, section: "screenshots", sectionTitle: "Screenshots", keywords: "redact redaction blur censor email phone key card never hide always hide"),
        .init(title: "Clean copied links", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "url tracking utm fbclid link clean strip"),
        .init(title: "Shortcut to paste as plain text", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "paste plain unformatted match style hotkey"),
        .init(title: "Empty the clipboard after a while", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "auto clear clipboard lock privacy timeout"),
        .init(title: "Keep clipboard history", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "copy paste history"),
        .init(title: "Keep history after quitting", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "clipboard restart update save"),
        .init(title: "Paste without formatting", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "clipboard plain text style rich bold always"),
        .init(title: "Clipboard shortcut", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "hotkey keybind keyboard change record control option v window middle notch raycast"),
        .init(title: "Keep clipboard items for", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "days month delete older retention"),
        .init(title: "Save API keys and tokens", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "clipboard secret token password api key keychain mask"),
        .init(title: "Clipboard ignored apps", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "password manager 1password"),
        .init(title: "Hold Command-Q to quit an app", page: .general, section: "snippets", sectionTitle: "Keyboard", keywords: "quit guard protection accident cmd q slow quit"),
        .init(title: "Shortcut for the graphing calculator", page: .general, section: "snippets", sectionTitle: "Keyboard", keywords: "calculator graph ti 84 math hotkey"),
        .init(title: "Suggest the next words as you type", page: .general, section: "snippets", sectionTitle: "Autocomplete", keywords: "autocomplete copilot cotypist predict tab ghost text completion ai typing"),
        .init(title: "Text snippets", page: .general, section: "snippets", sectionTitle: "Text snippets", keywords: "snippet expand trigger abbreviation text replacement type espanso"),
        .init(title: "To-do list and Apple Reminders", page: .general, section: "todos", sectionTitle: "To-do list", keywords: "todo tasks reminders sync"),
        .init(title: "Count down to video calls", page: .general, section: "features", sectionTitle: "Meetings and devices", keywords: "zoom meet teams meeting"),
        .init(title: "Mic and camera dot", page: .general, section: "features", sectionTitle: "Meetings and devices", keywords: "privacy indicator"),
        .init(title: "AirPods and keyboard battery", page: .general, section: "features", sectionTitle: "Meetings and devices", keywords: "devices low battery"),
        .init(title: "Check for updates automatically", page: .general, section: "updates", sectionTitle: "Updates", keywords: "update version sparkle check now restart"),
        .init(title: "Turn on Buddy", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "claude ai assistant"),
        .init(title: "Claude API key", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "key anthropic"),
        .init(title: "Buddy model", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "opus sonnet haiku"),
        .init(title: "Buddy voice", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "read aloud speech premium zoe ava samantha elevenlabs clicky natural kokoro"),
        .init(title: "Turn the Mac down while Buddy listens", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "volume music lower quiet duck hear microphone dictation speech"),
        .init(title: "Let Buddy use the mouse and keyboard", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "computer use control click type do it for me agent operator"),
        .init(title: "Always listen for “Buddy”", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "always on wake word hey hands-free listen microphone voice name"),
        .init(title: "Glow around the notch while Buddy talks or Claude waits for you", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "light gold shine animation voice speaking effect turn off"),
        .init(title: "How fast Buddy works", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "speed pace deliberate slow quick control"),
        .init(title: "Instructions for Buddy", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "custom prompt always remember personal"),
        .init(title: "Do simple commands at once, without Claude", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "scroll open next tab voice commands instant hands-free listen"),
        .init(title: "Show Buddy beside the pointer", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "clicky cursor companion bubble follow pointer"),
        .init(title: "Workspace ID", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "api key organization workspace claude max credits anthropic"),
        .init(title: "Let Claude see the screen", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "screenshot pointer"),
        .init(title: "App guides", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "guides manage"),
        .init(title: "Quit GoldenNotch", page: .general, section: "general", sectionTitle: "General", keywords: "exit close stop quit"),
        .init(title: "Open at login", page: .general, section: "general", sectionTitle: "General", keywords: "startup launch"),
        .init(title: "Show shelf data in Finder", page: .general, section: "general", sectionTitle: "General", keywords: "folder files"),
        .init(title: "Privacy", page: .general, section: "privacy", sectionTitle: "Privacy", keywords: "data network"),
        .init(title: "Tabs: show, hide and reorder", page: .layout, sectionTitle: "Tabs", keywords: "tab order screenshots to-do clipboard"),
        .init(title: "Home cards", page: .layout, sectionTitle: "Home", keywords: "home widgets"),
        .init(title: "Claude usage beside the notch", page: .layout, sectionTitle: "Show in the closed notch", keywords: "claude code usage tokens session weekly limit percent cowork chrome chat /usage"),
        .init(title: "Panel width", page: .layout, sectionTitle: "Look and feel", keywords: "size wide compact"),
        .init(title: "Motion", page: .layout, sectionTitle: "Look and feel", keywords: "animation reduce"),
        .init(title: "Show in the closed notch", page: .layout, sectionTitle: "Closed notch", keywords: "activities live screenshots music timer"),
        .init(title: "Hide when you share your screen", page: .displays, sectionTitle: "Screen sharing", keywords: "record capture"),
        .init(title: "Show on which display", page: .displays, sectionTitle: "Where", keywords: "monitor external screen full screen"),
        .init(title: "Hide while these apps are in front", page: .displays, sectionTitle: "Apps", keywords: "presentation games"),
        .init(title: "Music apps shown", page: .displays, sectionTitle: "Music", keywords: "spotify apple music youtube browser"),
        .init(title: "Claude Code connection", page: .agents, sectionTitle: "Claude Code", keywords: "hooks agents permissions allow deny"),
    ]

    func matches(_ words: [String]) -> Bool {
        let hay = (title + " " + sectionTitle + " " + keywords).lowercased()
        return words.allSatisfy { hay.contains($0) }
    }
}

/// The left-hand list in Settings. Each category holds a few of the sections search can jump to.
enum SettingsCategory: String, CaseIterable, Identifiable {
    case general, notch, weather, sound, tools, buddy, layout, displays, agents

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .notch: return "Notch"
        case .weather: return "Weather"
        case .sound: return "Music & Controls"
        case .tools: return "Tools"
        case .buddy: return "Buddy"
        case .layout: return "Layout"
        case .displays: return "Displays"
        case .agents: return "Claude Code"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .notch: return "rectangle.topthird.inset.filled"
        case .weather: return "cloud.sun.fill"
        case .sound: return "slider.horizontal.3"
        case .tools: return "wrench.and.screwdriver.fill"
        case .buddy: return "sparkles"
        case .layout: return "square.grid.2x2.fill"
        case .displays: return "display"
        case .agents: return "chevron.left.forwardslash.chevron.right"
        }
    }

    var color: Color {
        switch self {
        case .general: return Color(white: 0.5)
        case .notch: return Color(red: 0.95, green: 0.72, blue: 0.18)
        case .weather: return Color(red: 0.25, green: 0.62, blue: 0.98)
        case .sound: return Color(red: 0.96, green: 0.33, blue: 0.42)
        case .tools: return Color(red: 0.30, green: 0.76, blue: 0.47)
        case .buddy: return Color(red: 0.85, green: 0.47, blue: 0.34)
        case .layout: return Color(red: 0.55, green: 0.45, blue: 0.95)
        case .displays: return Color(red: 0.20, green: 0.70, blue: 0.80)
        case .agents: return Color(red: 0.40, green: 0.42, blue: 0.50)
        }
    }

    /// Section ids (the ones search jumps to) that live in this category.
    var sections: [String] {
        switch self {
        case .general: return ["general", "updates", "privacy"]
        case .notch: return ["notch", "features", "status"]
        case .weather: return ["weather"]
        case .sound: return ["music", "lyrics", "levels", "controls"]
        case .tools: return ["clipboard", "screenshots", "projection", "todos", "snippets"]
        case .buddy: return ["buddy"]
        case .layout, .displays, .agents: return []
        }
    }

    static func holding(page: SettingsPage, section: String?) -> SettingsCategory {
        switch page {
        case .layout: return .layout
        case .displays: return .displays
        case .agents: return .agents
        case .general:
            guard let section else { return .general }
            return allCases.first { $0.sections.contains(section) } ?? .general
        }
    }
}

struct SettingsSidebarRow: View {
    let item: SettingsCategory
    let selected: Bool
    var badge = false
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: item.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(item.color.gradient))
                Text(item.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if badge {
                    Circle().fill(Color.accentColor).frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(selected ? 0.12 : (hovering ? 0.05 : 0)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: selected)
    }
}

struct SettingsSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search settings", text: $text)
                .textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
    }
}

struct SettingsSearchResults: View {
    let query: String
    let hasAgents: Bool
    var open: (SettingsSearchItem) -> Void

    private var results: [SettingsSearchItem] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        return SettingsSearchItem.all.filter { ($0.page != .agents || hasAgents) && $0.matches(words) }
    }

    var body: some View {
        Group {
            if results.isEmpty {
                Text("No settings match \"\(query)\".")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(results) { item in
                    Button { open(item) } label: {
                        HStack {
                            Text(item.title)
                            Spacer()
                            Text(item.page == .general ? item.sectionTitle : "\(item.page.title), \(item.sectionTitle)")
                                .foregroundStyle(.secondary)
                                .font(.callout)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
