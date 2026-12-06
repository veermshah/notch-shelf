import AppKit
import AudioToolbox
import CoreAudio
import Foundation

/// A volume slider for each app that is playing sound (macOS 14.2 and later).
///
/// macOS has no per-app volume, so an app turned down here is listened to through a Core Audio
/// process tap, muted at the source and played back quieter. Nothing is recorded or kept.
/// An app left at 100% is never touched. Until GoldenNotch has actually heard an app through its
/// tap, the app is not muted, so a missing permission can never leave an app silent.
final class AppVolumes: ObservableObject {
    struct App: Identifiable, Equatable {
        /// Bundle identifier of the app that owns the sound (helpers are grouped under it).
        let id: String
        let name: String
        let pid: pid_t
        /// Core Audio process objects that belong to this app.
        var objects: [AudioObjectID]
        /// 0 to 1.
        var level: Double
    }

    @Published private(set) var apps: [App] = []
    @Published private(set) var notice: String?

    static var isSupported: Bool {
        if #available(macOS 14.2, *) { return true }
        return false
    }

    private var levels: [String: Double] = [:]
    private var sessions: [String: AnyObject] = [:]
    private var timer: Timer?
    private var probe: Timer?
    private var probeStarted = Date()
    private var visible = false
    private var listening = false
    /// True once sound has been heard through a tap, which proves macOS allows it.
    private var verified = false

    // MARK: Lifecycle

    /// Called when the sliders come into or leave view; the app list is only kept fresh while needed.
    func setVisible(_ value: Bool) {
        guard Self.isSupported, !SnapshotMode.isActive else { return }
        visible = value
        if value { refresh() }
        updateTimer()
    }

    func stopAll() {
        guard #available(macOS 14.2, *) else { return }
        sessions.values.forEach { ($0 as? Session)?.stop() }
        sessions.removeAll()
        levels.removeAll()
    }

    func setLevel(_ level: Double, for app: App) {
        guard #available(macOS 14.2, *) else { return }
        let clamped = min(max(level, 0), 1)
        if let index = apps.firstIndex(where: { $0.id == app.id }) { apps[index].level = clamped }
        if clamped >= 0.995 {
            levels[app.id] = nil
            (sessions.removeValue(forKey: app.id) as? Session)?.stop()
            if sessions.isEmpty { notice = nil }
        } else {
            levels[app.id] = clamped
            if let session = sessions[app.id] as? Session, session.objects == app.objects {
                session.setLevel(clamped)
            } else {
                startSession(for: app, level: clamped)
            }
        }
        updateTimer()
    }

    // MARK: App list

    func refresh() {
        guard #available(macOS 14.2, *) else { return }
        listenForOutputChanges()
        var found: [String: App] = [:]
        var order: [String] = []
        let own = ProcessInfo.processInfo.processIdentifier
        for object in Self.objectList(kAudioHardwarePropertyProcessObjectList) {
            guard let pid = Self.value(object, kAudioProcessPropertyPID, pid_t(0)), pid != own, pid > 0,
                  let owner = Self.owner(of: pid, bundleID: Self.string(object, kAudioProcessPropertyBundleID)),
                  let id = owner.bundleIdentifier, owner.processIdentifier != own else { continue }
            let playing = (Self.value(object, kAudioProcessPropertyIsRunningOutput, UInt32(0)) ?? 0) != 0
            guard playing || levels[id] != nil else { continue }
            if found[id] == nil {
                found[id] = App(
                    id: id,
                    name: owner.localizedName ?? id,
                    pid: owner.processIdentifier,
                    objects: [],
                    level: levels[id] ?? 1
                )
                order.append(id)
            }
            found[id]?.objects.append(object)
        }
        let next = order.compactMap { found[$0] }
            .map { app -> App in var sorted = app; sorted.objects.sort(); return sorted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if next != apps { apps = next }

        // Apps that quit lose their setting; apps whose helper processes changed get a fresh tap.
        for id in Array(levels.keys) where found[id] == nil {
            levels[id] = nil
            (sessions.removeValue(forKey: id) as? Session)?.stop()
        }
        for app in next {
            guard let level = levels[app.id] else { continue }
            if let session = sessions[app.id] as? Session, session.objects == app.objects { continue }
            startSession(for: app, level: level)
        }
        if sessions.isEmpty { notice = nil }
        updateTimer()
    }

    private func updateTimer() {
        let needed = visible || !sessions.isEmpty
        if needed, timer == nil {
            let created = Timer(timeInterval: 2.5, repeats: true) { [weak self] _ in self?.refresh() }
            RunLoop.main.add(created, forMode: .common)
            timer = created
        } else if !needed {
            timer?.invalidate()
            timer = nil
        }
    }

    // MARK: Sessions

    @available(macOS 14.2, *)
    private func startSession(for app: App, level: Double) {
        (sessions.removeValue(forKey: app.id) as? Session)?.stop()
        guard let output = Self.defaultOutputUID() else {
            Log.warn("mixer", "no output device")
            return
        }
        guard let session = Session(objects: app.objects, outputUID: output, muted: verified, level: level) else {
            notice = "Couldn't change the volume of \(app.name)."
            return
        }
        sessions[app.id] = session
        if !verified { startProbe() }
    }

    /// Until sound has been heard through a tap, apps stay unmuted. Once it has, every tap is
    /// rebuilt so the app is muted at the source and played back at the chosen level.
    @available(macOS 14.2, *)
    private func startProbe() {
        guard probe == nil else { return }
        probeStarted = Date()
        let created = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            let live = self.sessions.values.compactMap { $0 as? Session }
            if live.isEmpty || self.verified {
                self.stopProbe()
            } else if live.contains(where: { $0.heard }) {
                self.verified = true
                self.notice = nil
                self.stopProbe()
                Log.info("mixer", "tap verified")
                self.rebuildSessions()
            } else if Date().timeIntervalSince(self.probeStarted) > 4, self.notice == nil {
                self.notice = "Applies once the app plays sound. If nothing changes, allow GoldenNotch under Screen & System Audio Recording."
                Log.warn("mixer", "no sound heard through the tap after 4 s")
            }
        }
        RunLoop.main.add(created, forMode: .common)
        probe = created
    }

    private func stopProbe() {
        probe?.invalidate()
        probe = nil
    }

    private func rebuildSessions() {
        guard #available(macOS 14.2, *) else { return }
        for app in apps {
            guard let level = levels[app.id] else { continue }
            startSession(for: app, level: level)
        }
    }

    private func listenForOutputChanges() {
        guard !listening else { return }
        listening = true
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main) { [weak self] _, _ in
            // Give the new device a moment to settle before moving the taps over to it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.rebuildSessions() }
        }
    }

    // MARK: Core Audio helpers

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        var address = Self.address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        var result = initial
        let status = withUnsafeMutablePointer(to: &result) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        return status == noErr ? result : nil
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = Self.address(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var result: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &result) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        guard status == noErr, let result else { return nil }
        return result.takeRetainedValue() as String
    }

    private static func objectList(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = Self.address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return [] }
        return Array(list.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    fileprivate static func defaultOutputUID() -> String? {
        guard let device = value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)),
              device != 0 else { return nil }
        return string(device, kAudioDevicePropertyDeviceUID)
    }

    /// macOS knows which app a helper process works for (a browser's audio helper, for example).
    private static let responsiblePID: (@convention(c) (pid_t) -> pid_t)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else {
            return nil
        }
        return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
    }()

    /// The app the user would recognise as the source of a process's sound.
    static func owner(of pid: pid_t, bundleID: String?) -> NSRunningApplication? {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
            return app
        }
        if let responsible = responsiblePID?(pid), responsible > 0, responsible != pid,
           let app = NSRunningApplication(processIdentifier: responsible), app.bundleIdentifier != nil {
            return app
        }
        if let bundleID, let id = ownerBundleID(for: bundleID, among: NSWorkspace.shared.runningApplications.compactMap {
            $0.activationPolicy == .regular ? $0.bundleIdentifier : nil
        }) {
            return NSRunningApplication.runningApplications(withBundleIdentifier: id).first
        }
        if let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier != nil, app.localizedName != nil {
            return app
        }
        return nil
    }

    /// "com.google.Chrome.helper" belongs to "com.google.Chrome": the longest app id that prefixes it.
    static func ownerBundleID(for helper: String, among apps: [String]) -> String? {
        apps.filter { helper == $0 || helper.hasPrefix($0 + ".") }.max { $0.count < $1.count }
    }

    /// Slider position to gain. Squared, so the lower half of the slider isn't all "nearly silent".
    static func gain(for level: Double) -> Float {
        let clamped = Float(min(max(level, 0), 1))
        return clamped * clamped
    }
}

// MARK: One tapped app

/// A tap on one app's processes, joined to the current output in a private aggregate device,
/// with a callback that copies the tapped sound to the output at the chosen gain.
@available(macOS 14.2, *)
private final class Session {
    let objects: [AudioObjectID]
    private let gain: UnsafeMutablePointer<Float32>
    private let heardFlag: UnsafeMutablePointer<Int32>
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "com.veermshah.goldennotch.mixer", qos: .userInteractive)

    var heard: Bool { heardFlag.pointee != 0 }

    init?(objects: [AudioObjectID], outputUID: String, muted: Bool, level: Double) {
        self.objects = objects
        gain = .allocate(capacity: 1)
        gain.initialize(to: AppVolumes.gain(for: level))
        heardFlag = .allocate(capacity: 1)
        heardFlag.initialize(to: 0)

        let description = CATapDescription(stereoMixdownOfProcesses: objects)
        description.uuid = UUID()
        description.name = "GoldenNotch volume"
        description.isPrivate = true
        description.muteBehavior = muted ? .mutedWhenTapped : .unmuted
        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr, tapID != kAudioObjectUnknown else {
            Log.error("mixer", "create tap failed: \(status)")
            release()
            return nil
        }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "GoldenNotch Volume",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString
            ]]
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID)
        guard status == noErr, deviceID != kAudioObjectUnknown else {
            Log.error("mixer", "create aggregate device failed: \(status)")
            stop()
            return nil
        }

        let gain = self.gain
        let heardFlag = self.heardFlag
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, queue) { _, input, _, output, _ in
            Session.render(input: input, output: output, gain: gain.pointee, passThrough: muted, heard: heardFlag)
        }
        guard status == noErr, procID != nil else {
            Log.error("mixer", "create io proc failed: \(status)")
            stop()
            return nil
        }
        status = AudioDeviceStart(deviceID, procID)
        guard status == noErr else {
            Log.error("mixer", "start failed: \(status)")
            stop()
            return nil
        }
        Log.info("mixer", "tap started for \(objects.count) process(es), muted=\(muted)")
    }

    func setLevel(_ level: Double) {
        gain.pointee = AppVolumes.gain(for: level)
    }

    func stop() {
        if deviceID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(deviceID, procID)
                AudioDeviceDestroyIOProcID(deviceID, procID)
            }
            AudioHardwareDestroyAggregateDevice(deviceID)
            deviceID = AudioObjectID(kAudioObjectUnknown)
        }
        procID = nil
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        release()
    }

    private var released = false
    private func release() {
        guard !released else { return }
        released = true
        // The callback queue may still be finishing a block that reads these.
        let gain = self.gain
        let heardFlag = self.heardFlag
        queue.asyncAfter(deadline: .now() + 1) {
            gain.deallocate()
            heardFlag.deallocate()
        }
    }

    deinit { stop() }

    /// Runs on the audio queue: no allocation, no locks. The tap is the last stream of the input
    /// (a stereo mixdown, 32-bit float); it is copied to the first two output channels.
    private static func render(
        input: UnsafePointer<AudioBufferList>,
        output: UnsafeMutablePointer<AudioBufferList>,
        gain: Float32,
        passThrough: Bool,
        heard: UnsafeMutablePointer<Int32>
    ) {
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        for buffer in outputs {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let last = inputs.last, let lastData = last.mData, last.mNumberChannels > 0 else { return }
        let sampleSize = MemoryLayout<Float32>.size
        let lastChannels = Int(last.mNumberChannels)
        var frames = Int(last.mDataByteSize) / (sampleSize * lastChannels)
        let lastSamples = lastData.assumingMemoryBound(to: Float32.self)

        var left = lastSamples
        var leftStride = lastChannels
        var right = lastSamples
        var rightStride = lastChannels
        if lastChannels >= 2 {
            right = lastSamples + 1
        } else if inputs.count >= 2 {
            let previous = inputs[inputs.count - 2]
            if previous.mNumberChannels == 1, let data = previous.mData {
                left = data.assumingMemoryBound(to: Float32.self)
                leftStride = 1
                frames = min(frames, Int(previous.mDataByteSize) / sampleSize)
            }
        }
        guard frames > 0 else { return }

        if heard.pointee == 0 {
            var index = 0
            while index < frames {
                if abs(left[index * leftStride]) > 0.00001 { heard.pointee = 1; break }
                index += 8
            }
        }
        guard passThrough else { return }

        var channel = 0
        for buffer in outputs {
            guard let data = buffer.mData, buffer.mNumberChannels > 0 else { continue }
            let channels = Int(buffer.mNumberChannels)
            let samples = data.assumingMemoryBound(to: Float32.self)
            let count = min(frames, Int(buffer.mDataByteSize) / (sampleSize * channels))
            for offset in 0..<channels {
                defer { channel += 1 }
                guard channel < 2 else { continue }
                let source = channel == 0 ? left : right
                let stride = channel == 0 ? leftStride : rightStride
                var frame = 0
                while frame < count {
                    samples[frame * channels + offset] = source[frame * stride] * gain
                    frame += 1
                }
            }
        }
    }
}

// MARK: Sample data for rendered screenshots

extension AppVolumes {
    func preview(_ sample: [App]) { apps = sample }
}
