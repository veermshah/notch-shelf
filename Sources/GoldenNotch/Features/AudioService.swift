import AppKit
import AudioToolbox
import CoreAudio
import Foundation

/// Output devices and volume through Core Audio. Needs no permission and sends nothing anywhere.
/// Lists speakers and headphones, switches the default output, and reports volume changes
/// so the notch can show its own volume HUD.
final class AudioService: ObservableObject {
    struct Device: Identifiable, Equatable {
        let id: AudioObjectID
        let name: String
        let transport: UInt32

        var symbol: String {
            switch transport {
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
            case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
            case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
            case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
            case kAudioDeviceTransportTypeUSB: return "cable.connector"
            default: return "speaker.wave.2.fill"
            }
        }
    }

    @Published private(set) var outputs: [Device] = []
    @Published private(set) var defaultOutput: AudioObjectID = 0
    @Published private(set) var volume: Double = 0
    @Published private(set) var isMuted = false

    /// Called when the volume or mute changes from anywhere (keyboard keys, Control Center, another app).
    var onVolumeChange: ((Double, Bool) -> Void)?

    private var listenedDevice: AudioObjectID = 0
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?
    private var systemListener: AudioObjectPropertyListenerBlock?
    private var ignoreChangesUntil = Date.distantPast

    func start() {
        refreshDevices()
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshDevices()
        }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
        var devicesAddress = Self.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devicesAddress, DispatchQueue.main, block)
        systemListener = block
    }

    func refreshDevices() {
        outputs = Self.outputDevices()
        let current = Self.defaultOutputDevice()
        if current != defaultOutput { defaultOutput = current }
        listen(to: current)
        readVolume()
    }

    func setDefaultOutput(_ device: Device) {
        var id = device.id
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        let size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, size, &id)
        refreshDevices()
    }

    /// Sets the volume from the notch's own slider (0 to 1). Doesn't pop up the HUD.
    func setVolume(_ value: Double) {
        ignoreChangesUntil = Date().addingTimeInterval(0.5)
        var level = Float32(min(max(value, 0), 1))
        var address = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioObjectPropertyScopeOutput)
        AudioObjectSetPropertyData(defaultOutput, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &level)
        volume = Double(level)
        if level > 0 && isMuted { setMuted(false) }
    }

    /// Whether the current output has a volume macOS can change. A TV or monitor often keeps that to itself.
    var canSetVolume: Bool {
        canSet(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
    }

    /// Some outputs, mostly USB ones, have a volume but nothing to mute.
    var canMute: Bool { canSet(kAudioDevicePropertyMute) }

    private func canSet(_ property: AudioObjectPropertySelector) -> Bool {
        guard defaultOutput != 0 else { return false }
        var address = Self.address(property, scope: kAudioObjectPropertyScopeOutput)
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(defaultOutput, &address)
            && AudioObjectIsPropertySettable(defaultOutput, &address, &settable) == noErr && settable.boolValue
    }

    private lazy var tickSound = NSSound(contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff", byReference: true)

    /// The little pop macOS makes with the volume keys, if you have it turned on in Sound settings.
    func playVolumeTick() {
        guard UserDefaults.standard.integer(forKey: "com.apple.sound.beep.feedback") == 1 else { return }
        tickSound?.stop()
        tickSound?.play()
    }

    func setMuted(_ muted: Bool) {
        ignoreChangesUntil = Date().addingTimeInterval(0.5)
        var value: UInt32 = muted ? 1 : 0
        var address = Self.address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)
        let result = AudioObjectSetPropertyData(defaultOutput, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        if result == noErr { isMuted = muted }
    }

    // MARK: Listening

    private func listen(to device: AudioObjectID) {
        guard device != listenedDevice else { return }
        stopListening()
        guard device != 0 else { return }
        listenedDevice = device

        let volumeBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.volumeChanged() }
        var volumeAddress = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioObjectPropertyScopeOutput)
        AudioObjectAddPropertyListenerBlock(device, &volumeAddress, DispatchQueue.main, volumeBlock)
        volumeListener = volumeBlock

        let muteBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.volumeChanged() }
        var muteAddress = Self.address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)
        AudioObjectAddPropertyListenerBlock(device, &muteAddress, DispatchQueue.main, muteBlock)
        muteListener = muteBlock
    }

    private func stopListening() {
        guard listenedDevice != 0 else { return }
        if let volumeListener {
            var address = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioObjectPropertyScopeOutput)
            AudioObjectRemovePropertyListenerBlock(listenedDevice, &address, DispatchQueue.main, volumeListener)
        }
        if let muteListener {
            var address = Self.address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)
            AudioObjectRemovePropertyListenerBlock(listenedDevice, &address, DispatchQueue.main, muteListener)
        }
        volumeListener = nil
        muteListener = nil
        listenedDevice = 0
    }

    private func volumeChanged() {
        let before = (volume, isMuted)
        readVolume()
        guard (volume, isMuted) != before, Date() > ignoreChangesUntil else { return }
        onVolumeChange?(volume, isMuted)
    }

    private func readVolume() {
        guard defaultOutput != 0 else { return }
        var level = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioObjectPropertyScopeOutput)
        if AudioObjectGetPropertyData(defaultOutput, &address, 0, nil, &size, &level) == noErr {
            volume = Double(level)
        }
        var mute: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        var muteAddress = Self.address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)
        if AudioObjectGetPropertyData(defaultOutput, &muteAddress, 0, nil, &muteSize, &mute) == noErr {
            isMuted = mute != 0
        }
    }

    // MARK: Core Audio helpers

    private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultOutputDevice() -> AudioObjectID {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return id
    }

    private static func outputDevices() -> [Device] {
        var address = Self.address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else {
            return []
        }
        return ids.compactMap { id in
            guard hasOutputStreams(id) else { return nil }
            return Device(id: id, name: name(of: id), transport: transport(of: id))
        }
    }

    private static func hasOutputStreams(_ id: AudioObjectID) -> Bool {
        var address = Self.address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr else { return false }
        return size > 0
    }

    private static func name(of id: AudioObjectID) -> String {
        var address = Self.address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &name) { pointer in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value = name?.takeRetainedValue() else { return "Output" }
        return value as String
    }

    private static func transport(of id: AudioObjectID) -> UInt32 {
        var address = Self.address(kAudioDevicePropertyTransportType)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value)
        return value
    }
}

// MARK: Sample data for rendered screenshots

extension AudioService {
    func preview(outputs list: [Device], selected: AudioObjectID, volume level: Double) {
        outputs = list
        defaultOutput = selected
        volume = level
        isMuted = false
    }
}
