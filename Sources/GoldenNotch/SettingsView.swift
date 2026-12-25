import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var weather: WeatherService
    @ObservedObject var calendar: CalendarService
    @ObservedObject var buddy: BuddyController
    @ObservedObject var bluetooth: BluetoothService
    let dataFolder: URL
    var onShelfRetentionChange: () -> Void

    // Weather
    @AppStorage(Prefs.Key.locationMode) private var locationMode = Prefs.LocationMode.automatic.rawValue
    @AppStorage(Prefs.Key.units) private var units = Prefs.Units.fahrenheit.rawValue
    @AppStorage(Prefs.Key.cityLabel) private var cityLabel = ""

    // Notch
    @AppStorage(Prefs.Key.hoverDelay) private var hoverDelay = 0.1
    @AppStorage(Prefs.Extra.hoverOpens) private var hoverOpens = true
    @AppStorage(Prefs.Extra.shelfShake) private var shelfShake = false
    @AppStorage(Prefs.Extra.shakeSquare) private var shakeSquare = true
    @AppStorage(Prefs.Key.haptics) private var haptics = true
    @AppStorage(Prefs.Key.showMusic) private var showMusic = true
    @AppStorage(Prefs.Key.batteryAlerts) private var batteryAlerts = true
    @AppStorage(Prefs.Key.shelfRetention) private var shelfRetention = Prefs.ShelfRetention.forever.rawValue
    @AppStorage(Prefs.Key.clipboardEnabled) private var clipboardEnabled = false
    @AppStorage(Prefs.Key.calendarEnabled) private var calendarEnabled = false
    @AppStorage(Prefs.Key.eventAlerts) private var eventAlerts = true
    @AppStorage(Prefs.Key.trackChangePeek) private var trackChangePeek = true
    @AppStorage(Prefs.Key.quietWhenPlayerInFront) private var quietWhenPlayerInFront = true
    @AppStorage(Prefs.Key.spotifyArtwork) private var spotifyArtwork = false

    // Controls
    @AppStorage(Prefs.Key.volumeHUD) private var volumeHUD = false
    @AppStorage(Prefs.Key.eyeBreaks) private var eyeBreaks = false
    @AppStorage(Prefs.Key.caffeinateDisplay) private var caffeinateDisplay = true
    @AppStorage(Prefs.Key.bluetoothEnabled) private var bluetoothEnabled = false
    @AppStorage(Prefs.Key.bluetoothAlerts) private var bluetoothAlerts = false
    @AppStorage(Prefs.Key.snapEnabled) private var snapEnabled = false
    @AppStorage(Prefs.Extra.snapCommandArrows) private var snapCommandArrows = false
    @AppStorage(Prefs.Key.snapGap) private var snapGap = 0.0
    @AppStorage(Prefs.Key.circleSearch) private var circleSearch = true
    @State private var accessibilityTrusted = WindowSnapper.isTrusted

    // Buddy
    @AppStorage(Prefs.Key.buddyEnabled) private var buddyEnabled = false
    @AppStorage(Prefs.Key.buddyModel) private var buddyModel = ClaudeAPI.defaultModel
    @AppStorage(Prefs.Key.buddySpeak) private var buddySpeak = true
    @AppStorage(Prefs.Extra.buddyCompanion) private var buddyCompanion = true
    @AppStorage(Prefs.Extra.buddyQuietWhileListening) private var buddyQuiet = true
    @AppStorage(Prefs.Extra.buddyControl) private var buddyControl = false
    @AppStorage(Prefs.Extra.buddyPace) private var buddyPace = BuddyPace.balanced.rawValue
    @AppStorage(Prefs.Extra.buddyInstructions) private var buddyInstructions = ""
    @AppStorage(Prefs.Extra.buddyAlwaysOn) private var buddyAlwaysOn = false
    @AppStorage(Prefs.Extra.buddyGlow) private var buddyGlow = true
    @AppStorage(Prefs.Extra.buddyQuickCommands) private var buddyQuickCommands = true
    @AppStorage(Prefs.Key.buddyIncludeScreen) private var buddyIncludeScreen = true
    @AppStorage(Prefs.Key.buddyAppContext) private var buddyAppContext = true
    @AppStorage(Prefs.Key.buddyWindowTitle) private var buddyWindowTitle = true
    @AppStorage(Prefs.Key.buddyReadWindow) private var buddyReadWindow = false
    @AppStorage(Prefs.Key.buddyGuides) private var buddyGuides = true
    @State private var showGuides = false

    @State private var cityQuery = ""
    @State private var isLookingUp = false
    @State private var lookupMessage: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var apiKeyDraft = ""
    @State private var keyMessage: String?

    var agents: AgentCenter?
    var updates: UpdateService?

    @State var category = SettingsCategory.general
    @State private var search = ""
    @State private var jumpTo: String?

    var body: some View {
        VStack(spacing: 0) {
            if let updates {
                UpdateBar(updates: updates)
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
            }
            HStack(spacing: 0) {
                sidebar
                Divider()
                Group {
                    if search.trimmingCharacters(in: .whitespaces).isEmpty {
                        detail
                    } else {
                        SettingsSearchResults(query: search, hasAgents: agents != nil) { item in
                            search = ""
                            category = SettingsCategory.holding(page: item.page, section: item.section)
                            jumpTo = item.section
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 780, height: 640)
    }

    /// Categories down the left, each with its own icon, like System Settings.
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            SettingsSearchField(text: $search)
                .padding(.bottom, 8)
            ForEach(SettingsCategory.allCases.filter { $0 != .agents || agents != nil }) { item in
                SettingsSidebarRow(
                    item: item,
                    selected: item == category && search.isEmpty,
                    badge: item == .general && updates?.readyVersion != nil
                ) {
                    search = ""
                    category = item
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 196)
    }

    @ViewBuilder
    private var detail: some View {
        switch category {
        case .layout: LayoutSettings()
        case .displays: DisplaySettings()
        case .agents:
            if let agents { AgentSettings(agents: agents) }
        default:
            ScrollViewReader { proxy in
                Form {
                    switch category {
                    case .general:
                        generalSection.id("general")
                        if let updates {
                            UpdateSection(updates: updates).id("updates")
                        }
                        privacySection.id("privacy")
                    case .notch:
                        notchSection.id("notch")
                        FeatureToggles().id("features")
                        StatusSettings().id("status")
                    case .weather:
                        weatherSection.id("weather")
                    case .sound:
                        musicSection.id("music")
                        LyricsSettings().id("lyrics")
                        LevelSettings().id("levels")
                        controlsSection.id("controls")
                    case .tools:
                        ClipboardSection().id("clipboard")
                        ScreenshotPrivacySection().id("screenshots")
                        ProjectionSection().id("projection")
                        TodoSettings().id("todos")
                        SnippetsSection().id("snippets")
                    default:
                        buddySection.id("buddy")
                    }
                }
                .formStyle(.grouped)
                .onAppear { scroll(proxy) }
                .onChange(of: jumpTo) { _ in scroll(proxy) }
            }
            .id(category)
        }
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        guard let target = jumpTo else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation { proxy.scrollTo(target, anchor: .top) }
            jumpTo = nil
        }
    }

    // MARK: Sections

    private var weatherSection: some View {
        Section("Weather") {
            Picker("Location", selection: $locationMode) {
                Text("Use this Mac's location").tag(Prefs.LocationMode.automatic.rawValue)
                Text("Use a city").tag(Prefs.LocationMode.city.rawValue)
            }
            .onChange(of: locationMode) { _ in weather.refresh() }

            HStack {
                TextField("City", text: $cityQuery, prompt: Text("e.g. Dallas, Texas"))
                    .onSubmit(lookUpCity)
                Button(isLookingUp ? "Looking up..." : "Set City", action: lookUpCity)
                    .disabled(isLookingUp || cityQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !cityLabel.isEmpty {
                Text("Saved city: \(cityLabel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let lookupMessage {
                Text(lookupMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("Units", selection: $units) {
                Text("°F").tag(Prefs.Units.fahrenheit.rawValue)
                Text("°C").tag(Prefs.Units.celsius.rawValue)
            }
            .pickerStyle(.segmented)
            .onChange(of: units) { _ in weather.refresh() }
        }
    }

    @AppStorage(Prefs.Extra.notchGestures) private var notchGestures = true
    @AppStorage(Prefs.Extra.snapZones) private var snapZones = true

    private var notchSection: some View {
        Section("Notch") {
            Toggle("Open when the pointer touches the notch", isOn: $hoverOpens)
            VStack(alignment: .leading) {
                Slider(value: $hoverDelay, in: 0...0.6, step: 0.05) {
                    Text("Open after hovering")
                }
                .disabled(!hoverOpens)
                Text(!hoverOpens ? "Opens when you click the notch, drag a file onto it or press Control-Option-N" : hoverDelay < 0.01 ? "Opens right away" : String(format: "Opens after %.2f seconds", hoverDelay))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle("Haptic tap when it opens (trackpad)", isOn: $haptics)
            Toggle("Swipe on the notch with two fingers", isOn: $notchGestures)
            if notchGestures {
                Text("On the closed notch, swipe left or right for the next or previous song, and down to open it. Swipe up on the open panel to close it. If it opens before you can swipe, choose a longer delay or turn off opening on hover.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Show charging and low battery alerts", isOn: $batteryAlerts)
            Picker("Keep shelf files", selection: $shelfRetention) {
                ForEach(Prefs.ShelfRetention.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            .onChange(of: shelfRetention) { _ in onShelfRetentionChange() }
            Toggle("Shake a file while dragging it to catch it", isOn: $shelfShake)
            if shelfShake {
                Picker("A shake opens", selection: $shakeSquare) {
                    Text("A drop square beside the pointer").tag(true)
                    Text("The shelf in the notch").tag(false)
                }
            }
            Toggle("Show your calendar", isOn: $calendarEnabled)
                .onChange(of: calendarEnabled) { enabled in
                    if enabled { calendar.enable() } else { calendar.refresh() }
                }
            Toggle("Heads-up in the notch when an event starts", isOn: $eventAlerts)
                .disabled(!calendarEnabled)
            if calendarEnabled {
                CalendarPicker(calendar: calendar)
            }
            Text("Shortcut: Control-Option-N opens or closes the panel.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var musicSection: some View {
        Section("Music") {
            Toggle("Show what's playing in Music or Spotify", isOn: $showMusic)
            Toggle("Show the new song in the notch when it changes", isOn: $trackChangePeek)
            Toggle("Hide what's playing while its app is in front", isOn: $quietWhenPlayerInFront)
            Toggle("Load Spotify album art", isOn: $spotifyArtwork)
            Text("Apple Music album art is read on this Mac. Spotify album art has to be downloaded from Spotify's image server, so it's off unless you turn it on.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var controlsSection: some View {
        Section("Controls") {
            Toggle("Eye break reminders (20-20-20)", isOn: $eyeBreaks)
            Toggle("Keep Awake also keeps the display on", isOn: $caffeinateDisplay)
            Toggle("Bluetooth quick connect", isOn: $bluetoothEnabled)
                .onChange(of: bluetoothEnabled) { enabled in
                    if enabled { bluetooth.start() } else { bluetooth.stop() }
                }
            Toggle("Heads-up when a Bluetooth device connects", isOn: $bluetoothAlerts)
                .disabled(!bluetoothEnabled)
            Toggle("Snap windows with Control-Option shortcuts", isOn: $snapEnabled)
                .onChange(of: snapEnabled) { enabled in
                    if enabled && !WindowSnapper.isTrusted { WindowSnapper.requestAccess() }
                }
            if snapEnabled {
                Toggle("Also snap with Command-Left and Command-Right, like the Windows key", isOn: $snapCommandArrows)
                    .onChange(of: snapCommandArrows) { _ in NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil) }
                if snapCommandArrows {
                    Text("While this is on, Command-Left and Command-Right no longer jump to the start and end of a line when you type. Control-A and Control-E still do.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Label(
                        accessibilityTrusted ? "Accessibility allowed" : "Needs Accessibility permission",
                        systemImage: accessibilityTrusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(accessibilityTrusted ? Color.green : Color.orange)
                    Spacer()
                    if !accessibilityTrusted {
                        Button("Allow…") { WindowSnapper.requestAccess() }
                    }
                }
                Toggle("Drag a window to the notch to pick a layout", isOn: $snapZones)
                Picker("Gap between windows", selection: $snapGap) {
                    Text("None").tag(0.0)
                    Text("Small").tag(8.0)
                    Text("Large").tag(16.0)
                }
                Text("Control-Option with ← → for halves, ↑ for full, ↓ to center, D F G for thirds, E T for two thirds.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            accessibilityTrusted = WindowSnapper.isTrusted
        }
    }

    @AppStorage(Prefs.Extra.buddyWorkspaceID) private var buddyWorkspaceID = ""

    private var buddySection: some View {
        Section("Buddy (Claude)") {
            Toggle("Turn on Buddy", isOn: $buddyEnabled)
                .onChange(of: buddyEnabled) { _ in buddy.updateHotKey() }

            TextField("Workspace ID", text: $buddyWorkspaceID, prompt: Text("Only if your key needs one (wrkspc_...)"))
                .help("Some Claude API keys cover a whole organization and need the ID of the workspace to use. Find it in the Claude Console under Workspaces. Leave empty otherwise.")

            if buddy.hasAPIKey {
                HStack {
                    Label("API key saved in your Keychain", systemImage: "key.fill")
                    Spacer()
                    Button("Remove Key") {
                        Keychain.delete(account: Keychain.apiKeyAccount)
                        buddy.refreshKeyState()
                        keyMessage = nil
                    }
                }
            } else {
                HStack {
                    SecureField("Claude API key", text: $apiKeyDraft, prompt: Text("sk-ant-..."))
                        .onSubmit(saveKey)
                    Button("Save Key", action: saveKey)
                        .disabled(apiKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if let keyMessage {
                Text(keyMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("Model", selection: $buddyModel) {
                ForEach(ClaudeAPI.models) { option in
                    Text(option.name).tag(option.id)
                }
            }
            Toggle("Let Claude see the screen under your pointer", isOn: $buddyIncludeScreen)
            Toggle("Tell Claude which app and version you're using", isOn: $buddyAppContext)
            Toggle("Include the front window's title", isOn: $buddyWindowTitle)
                .disabled(!buddyAppContext)
                .padding(.leading, 18)
            Toggle("Read the app's buttons and menus for better pointing", isOn: $buddyReadWindow)
                .onChange(of: buddyReadWindow) { enabled in
                    if enabled && !WindowSnapper.isTrusted { WindowSnapper.requestAccess() }
                }
            if buddyReadWindow && !accessibilityTrusted {
                Label("Needs Accessibility permission. Until it's allowed, Buddy uses the screenshot only.", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Toggle("Keep a guide for each app you ask about", isOn: $buddyGuides)
                Spacer()
                Button("Manage Guides…") { showGuides = true }
            }
            .sheet(isPresented: $showGuides) { AppGuidesSheet() }
            Toggle("Always listen for “Buddy”", isOn: Binding(get: { buddyAlwaysOn }, set: { buddy.setAlwaysOn($0) }))
            if buddyAlwaysOn {
                Text(SpeechInput.hasPermissions
                     ? "Say “Buddy, open Notes” any time, with no keys held. What it hears is turned into text on this Mac and thrown away unless it starts with “Buddy”; only then is it sent to Claude. For a few seconds after an answer you can go on without the name. To cut in while Buddy talks, just say “wait”, “stop” or what you want instead. macOS shows its orange dot because the microphone stays on. It's off while the Mac is locked or its screen is dark."
                     : "Needs the microphone and Speech Recognition: turn on GoldenNotch for both in System Settings, Privacy & Security.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Circle to search (hold Control-Option-Command)", isOn: $circleSearch)
            Toggle("Show Buddy beside the pointer while you talk to it", isOn: $buddyCompanion)
            Toggle("Turn the Mac down while Buddy listens", isOn: $buddyQuiet)
            Toggle("Let Buddy use the mouse and keyboard when you ask it to do something", isOn: $buddyControl)
            if buddyControl {
                Text(AXIsProcessTrusted()
                     ? "Say what you want done (\"open Notes and start a list\"). Buddy works on your real Mac, with a screenshot sent to Claude after each step. Use the mouse and it waits; talk or type and it listens. It asks before sending, buying or deleting. Press Escape to stop it at any moment."
                     : "This needs Accessibility: turn on GoldenNotch in System Settings, Privacy & Security, Accessibility.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if buddyControl {
                Picker("How fast Buddy works", selection: $buddyPace) {
                    ForEach(BuddyPace.allCases) { pace in Text(pace.title).tag(pace.rawValue) }
                }
            }
            Toggle("Do simple commands at once, without Claude", isOn: $buddyQuickCommands)
                .help("\"Scroll down\", \"open Safari\", \"next tab\", \"turn it up\". They cost nothing and send nothing.")
            TextField("Instructions for Buddy", text: $buddyInstructions, prompt: Text("Use Apple Mail for email. Keep answers short."), axis: .vertical)
                .lineLimit(2...5)
                .help("Things Buddy should always know or do. Sent to Claude with each question.")
            Toggle("Read answers aloud (on-device voice)", isOn: $buddySpeak)
            if buddySpeak {
                BuddyVoiceSettings()
            }
            Toggle("Glow around the notch while Buddy talks or Claude waits for you", isOn: $buddyGlow)
            Text("Hold Control and Option (or Command and Option) to talk, let go to ask. Or type in the Buddy tab. Control-Option-B turns hands-free on: Buddy keeps the microphone on, turns what it hears into text on this Mac and sends each sentence to Claude, until you press it again or nothing is said for three minutes. Each question is billed to your Anthropic API account. Reading buttons and menus sends their names and shortcuts, never what you typed, and skips password fields. The app and version make answers match what's on your screen; a window title can name a document or website, so turn that off if you'd rather not send it. Apps on the clipboard's ignore list never send a title.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var generalSection: some View {
        Section("General") {
            Toggle("Open at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin, perform: setLaunchAtLogin)
            if let loginError {
                Text(loginError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Button("Quit GoldenNotch") { NSApp.terminate(nil) }
                .help("Command-Q also quits while the notch or Settings is open. Open GoldenNotch again from Applications.")
            Button("Show Shelf Data in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([dataFolder])
            }
        }
    }

    private var privacySection: some View {
        Section("Privacy") {
            Text("Everything stays on this Mac except these. Weather asks Open-Meteo for the forecast with your location rounded to about 1 km (and the city name you type, when you set one). Buddy, only if you turn it on, sends your question, a screenshot of the screen under your pointer (or just the area you circled), the front app's name and version and its window title (each can be turned off), the names of its buttons and menus if you turn that on, that app's guide from this Mac if guides are on, and the recent chat to Anthropic when you ask something. Spotify album art, only if you turn it on, is downloaded from Spotify. Lyrics, only if you turn on looking them up, come from lrclib.net, which gets the song's title, artist, album and length. Autocomplete, only if you turn it on, sends the text just before your cursor to Anthropic. An ElevenLabs voice for Buddy, only if you add a key, gets the words it says. Your Claude plan's limits, if you use Claude Code, are read from Anthropic with the sign-in Claude Code keeps on this Mac. The update check asks goldennotch.veermickey.com for the newest version. Buddy's natural voice is downloaded from GitHub if you choose it, and the System section times a connection to 1.1.1.1 while you look at it. Claude Code, only if you connect it, talks to GoldenNotch on this Mac. Your voice is transcribed on this Mac. No accounts, analytics or tracking.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Actions

    private func saveKey() {
        let key = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        if Keychain.save(key, account: Keychain.apiKeyAccount) {
            apiKeyDraft = ""
            keyMessage = "Saved. It never leaves this Mac except in requests to Anthropic."
            buddy.refreshKeyState()
        } else {
            keyMessage = "Couldn't save the key to the Keychain."
        }
    }

    private func lookUpCity() {
        let query = cityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isLookingUp else { return }
        isLookingUp = true
        lookupMessage = nil
        weather.geocode(query) { result in
            isLookingUp = false
            switch result {
            case .success(let city):
                Prefs.city = city
                cityLabel = city.label
                cityQuery = ""
                locationMode = Prefs.LocationMode.city.rawValue
                weather.refresh()
            case .failure(let error):
                lookupMessage = error.localizedDescription
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        let isEnabled = SMAppService.mainApp.status == .enabled
        guard enabled != isEnabled else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "Couldn't change this: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
