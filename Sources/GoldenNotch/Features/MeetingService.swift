import AppKit
import CoreAudio
import CoreMediaIO

/// Meeting mode: finds the video call link in your next event and counts down to it in the notch.
/// It only looks at events already loaded from your calendar, so nothing new is read or sent anywhere.
@MainActor
final class MeetingService: ObservableObject {
    struct Upcoming: Equatable {
        let id: String
        let title: String
        let start: Date
        let url: URL
        let service: String
    }

    @Published private(set) var upcoming: Upcoming?

    /// Something the closed notch shows changed (also called each calendar tick while a call is near).
    var onChange: (() -> Void)?

    /// Called with today's remaining events whenever they change and on the calendar's 20 second tick.
    func update(events: [CalendarService.Event]) {
        guard Prefs.meetingMode else {
            if upcoming != nil {
                upcoming = nil
                onChange?()
            }
            return
        }
        let now = Date()
        let lead = Prefs.meetingLead * 60
        let next = events
            .filter { $0.meetingURL != nil && !$0.isAllDay && $0.end > now && $0.start.timeIntervalSince(now) <= lead }
            // A call that started more than 10 minutes ago no longer needs a countdown.
            .filter { now.timeIntervalSince($0.start) < 600 }
            .min { $0.start < $1.start }
        let value = next.flatMap { event in
            event.meetingURL.map { Upcoming(id: event.id, title: event.title, start: event.start, url: $0, service: Self.serviceName($0)) }
        }
        if value != upcoming { upcoming = value }
        if value != nil || next == nil { onChange?() }
    }

    func join() {
        guard let url = upcoming?.url else { return }
        NSWorkspace.shared.open(url)
    }

    /// The closed-notch countdown.
    var activity: NotchActivity? {
        guard let upcoming else { return nil }
        let seconds = upcoming.start.timeIntervalSinceNow
        let text = seconds >= 60 ? "in \(Int((seconds / 60).rounded(.up))) min" : "Now"
        // From 2 minutes before, the title drops down so you know which call it is.
        let close = seconds <= 120
        return NotchActivity(symbol: "video.fill", text: text, tint: .blue, wide: true,
                             detail: close ? upcoming.title : nil, subtitle: close ? upcoming.service : nil, kind: .meeting)
    }

    // MARK: Links

    nonisolated private static let patterns: [(String, String)] = [
        (#"https://[\w.-]*zoom\.us/(j|my|w)/[^\s<>"]+"#, "Zoom"),
        (#"https://meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}[^\s<>"]*"#, "Google Meet"),
        (#"https://teams\.microsoft\.com/l/meetup-join/[^\s<>"]+"#, "Teams"),
        (#"https://teams\.live\.com/meet/[^\s<>"]+"#, "Teams"),
        (#"https://[\w.-]+\.webex\.com/[^\s<>"]+"#, "Webex"),
    ]

    /// The first video call link in an event's URL, location or notes.
    nonisolated static func link(in texts: [String?]) -> URL? {
        for text in texts.compactMap({ $0 }) where !text.isEmpty {
            for (pattern, _) in patterns {
                if let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
                   let url = URL(string: String(text[range])) {
                    return url
                }
            }
        }
        return nil
    }

    nonisolated static func serviceName(_ url: URL) -> String {
        let text = url.absoluteString
        for (pattern, name) in patterns where text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
            return name
        }
        return "Call"
    }

    // MARK: Sample data for rendered screenshots

    func preview(_ sample: Upcoming?) { upcoming = sample }
}

/// Whether any app is using the microphone or a camera, read from Core Audio and Core Media IO.
/// Both just say "in use" or not; no app names, nothing recorded. Listeners, no polling.
@MainActor
final class PrivacyMonitor {
    var onChange: ((_ mic: Bool, _ camera: Bool) -> Void)?

    private var micDevice: AudioObjectID = 0
    private var micListener: AudioObjectPropertyListenerBlock?
    private var defaultListener: AudioObjectPropertyListenerBlock?
    private var cameraDevices: [CMIOObjectID] = []
    private var cameraListener: CMIOObjectPropertyListenerBlock?
    private var started = false

    private(set) var micInUse = false
    private(set) var cameraInUse = false

    /// Buddy has the microphone on to wait for its name. "In use" then says nothing about other apps, and
    /// macOS doesn't announce when one of them joins in, so they are looked up every few seconds.
    var buddyIsOnCall = false {
        didSet {
            guard buddyIsOnCall != oldValue else { return }
            updateLookup()
            readMic()
        }
    }
    private var lookup: Timer?

    /// Only while the dot is wanted, Buddy has the microphone and macOS can tell apps apart.
    private func updateLookup() {
        lookup?.invalidate()
        lookup = nil
        guard started, buddyIsOnCall, #available(macOS 14.2, *) else { return }
        let timer = Timer(timeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readMic() }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        lookup = timer
    }

    /// Whether an app other than this one is recording. Older systems can't tell apps apart, so there it is always no.
    private static func anotherAppRecords() -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        // Both answers are 32 bits.
        func read(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return false }
        let own = UInt32(bitPattern: ProcessInfo.processInfo.processIdentifier)
        return processes.contains {
            read($0, kAudioProcessPropertyIsRunningInput) == 1 && read($0, kAudioProcessPropertyPID) != own
        }
    }

    func update() {
        if Prefs.privacyDot { start() } else { stop() }
    }

    private func start() {
        guard !started else { return }
        started = true
        var defaultAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.watchMic() }
        }
        defaultListener = listener
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, .main, listener)
        watchMic()
        watchCameras()
        updateLookup()
    }

    private func stop() {
        guard started else { return }
        started = false
        updateLookup()
        var defaultAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if let defaultListener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, .main, defaultListener)
        }
        unwatchMic()
        unwatchCameras()
        micInUse = false
        cameraInUse = false
        onChange?(false, false)
    }

    private static var runningAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private func watchMic() {
        unwatchMic()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device: AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr, device != 0 else {
            return
        }
        micDevice = device
        var running = Self.runningAddress
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.readMic() }
        }
        micListener = listener
        AudioObjectAddPropertyListenerBlock(device, &running, .main, listener)
        readMic()
    }

    private func unwatchMic() {
        guard micDevice != 0, let micListener else { return }
        var running = Self.runningAddress
        AudioObjectRemovePropertyListenerBlock(micDevice, &running, .main, micListener)
        micDevice = 0
        self.micListener = nil
    }

    private func readMic() {
        var running = Self.runningAddress
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let ok = micDevice != 0 && AudioObjectGetPropertyData(micDevice, &running, 0, nil, &size, &value) == noErr
        let inUse = ok && value != 0 && (!buddyIsOnCall || Self.anotherAppRecords())
        if inUse != micInUse {
            micInUse = inUse
            onChange?(micInUse, cameraInUse)
        }
    }

    private static var cameraRunningAddress: CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }

    private func watchCameras() {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, size, &used, &devices) == noErr else { return }
        cameraDevices = devices
        let listener: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.readCameras() }
        }
        cameraListener = listener
        for device in devices {
            var running = Self.cameraRunningAddress
            CMIOObjectAddPropertyListenerBlock(device, &running, .main, listener)
        }
        readCameras()
    }

    private func unwatchCameras() {
        guard let cameraListener else { return }
        for device in cameraDevices {
            var running = Self.cameraRunningAddress
            CMIOObjectRemovePropertyListenerBlock(device, &running, .main, cameraListener)
        }
        cameraDevices = []
        self.cameraListener = nil
    }

    private func readCameras() {
        var inUse = false
        for device in cameraDevices {
            var running = Self.cameraRunningAddress
            var value: UInt32 = 0
            var used: UInt32 = 0
            if CMIOObjectGetPropertyData(device, &running, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &value) == noErr, value != 0 {
                inUse = true
            }
        }
        if inUse != cameraInUse {
            cameraInUse = inUse
            onChange?(micInUse, cameraInUse)
        }
    }
}
