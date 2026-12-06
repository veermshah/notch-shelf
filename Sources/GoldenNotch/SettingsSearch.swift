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
        .init(title: "Show volume changes", page: .general, section: "controls", sectionTitle: "Controls", keywords: "sound hud"),
        .init(title: "Eye break reminders", page: .general, section: "controls", sectionTitle: "Controls", keywords: "20-20-20 eyes"),
        .init(title: "Keep Awake keeps the display on", page: .general, section: "controls", sectionTitle: "Controls", keywords: "caffeinate sleep"),
        .init(title: "Bluetooth quick connect", page: .general, section: "controls", sectionTitle: "Controls", keywords: "airpods headphones"),
        .init(title: "Snap windows with shortcuts", page: .general, section: "controls", sectionTitle: "Controls", keywords: "window tiling gap"),
        .init(title: "Circle to search", page: .general, section: "controls", sectionTitle: "Controls", keywords: "control option s"),
        .init(title: "Shortcut to take a screenshot", page: .general, section: "screenshots", sectionTitle: "Screenshots", keywords: "hotkey keybind capture command shift 4"),
        .init(title: "Shortcut to choose Extend or Mirror", page: .general, section: "projection", sectionTitle: "Second display", keywords: "projector project windows p command shift p monitor external display duplicate hotkey"),
        .init(title: "Hide private text in screenshots", page: .general, section: "screenshots", sectionTitle: "Screenshots", keywords: "redact redaction blur censor email phone key card never hide always hide"),
        .init(title: "Clean copied links", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "url tracking utm fbclid link clean strip"),
        .init(title: "Keep clipboard history", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "copy paste history"),
        .init(title: "Keep history after quitting", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "clipboard restart update save"),
        .init(title: "Clipboard shortcut", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "hotkey keybind keyboard change record control option v window middle notch raycast"),
        .init(title: "Keep clipboard items for", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "days month delete older retention"),
        .init(title: "Save API keys and tokens", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "clipboard secret token password api key keychain mask"),
        .init(title: "Clipboard ignored apps", page: .general, section: "clipboard", sectionTitle: "Clipboard", keywords: "password manager 1password"),
        .init(title: "To-do list and Apple Reminders", page: .general, section: "todos", sectionTitle: "To-do list", keywords: "todo tasks reminders sync"),
        .init(title: "Count down to video calls", page: .general, section: "features", sectionTitle: "Meetings and devices", keywords: "zoom meet teams meeting"),
        .init(title: "Mic and camera dot", page: .general, section: "features", sectionTitle: "Meetings and devices", keywords: "privacy indicator"),
        .init(title: "AirPods and keyboard battery", page: .general, section: "features", sectionTitle: "Meetings and devices", keywords: "devices low battery"),
        .init(title: "Check for updates automatically", page: .general, section: "updates", sectionTitle: "Updates", keywords: "update version sparkle check now restart"),
        .init(title: "Turn on Buddy", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "claude ai assistant"),
        .init(title: "Claude API key", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "key anthropic"),
        .init(title: "Buddy model", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "opus sonnet haiku"),
        .init(title: "Buddy voice", page: .general, section: "buddy", sectionTitle: "Buddy (Claude)", keywords: "read aloud speech premium zoe ava samantha elevenlabs clicky natural"),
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
