import AudioToolbox
import CoreAudio
import Foundation

/// Turns the Mac down while Buddy listens, so music or a video from the speakers doesn't drown out
/// your voice in the microphone, and turns it back up afterwards.
enum ListeningQuiet {
    /// The level to listen at, as a share of full volume.
    static let quietLevel: Float32 = 0.12
    private static var saved: (device: AudioObjectID, level: Float32, loweredTo: Float32)?

    /// The level to drop to, or nil when it is already quiet enough to leave alone.
    static func target(from level: Float32) -> Float32? {
        level > quietLevel + 0.03 ? quietLevel : nil
    }

    static func lower() {
        guard Prefs.buddyQuietWhileListening, saved == nil else { return }
        let device = defaultOutput()
        guard device != 0, let level = volume(of: device), let target = target(from: level) else { return }
        guard set(target, on: device) else { return }
        saved = (device, level, target)
    }

    static func restore() {
        guard let state = saved else { return }
        saved = nil
        // If you changed the volume yourself in the meantime, yours stands.
        guard let now = volume(of: state.device), abs(now - state.loweredTo) < 0.02 else { return }
        _ = set(state.level, on: state.device)
    }

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultOutput() -> AudioObjectID {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var where_ = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &where_, 0, nil, &size, &id)
        return id
    }

    private static func volume(of device: AudioObjectID) -> Float32? {
        var level = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var where_ = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
        return AudioObjectGetPropertyData(device, &where_, 0, nil, &size, &level) == noErr ? level : nil
    }

    private static func set(_ level: Float32, on device: AudioObjectID) -> Bool {
        var value = level
        var where_ = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
        return AudioObjectSetPropertyData(device, &where_, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
    }
}
