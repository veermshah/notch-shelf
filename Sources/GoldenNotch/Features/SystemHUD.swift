import AppKit
import ApplicationServices

/// A key on the top row that changes a level: volume, screen brightness or the keyboard light.
enum MediaKey: Equatable {
    case volumeUp, volumeDown, mute
    case brightnessUp, brightnessDown
    case keyboardUp, keyboardDown

    /// The key codes macOS puts in its "system defined" events (NX_KEYTYPE_... in IOKit).
    init?(code: Int) {
        switch code {
        case 0: self = .volumeUp
        case 1: self = .volumeDown
        case 2: self = .brightnessUp
        case 3: self = .brightnessDown
        case 7: self = .mute
        case 21: self = .keyboardUp
        case 22: self = .keyboardDown
        default: return nil
        }
    }

    struct Press: Equatable {
        let key: MediaKey
        let isDown: Bool

        /// Reads the packed number in the event: the key in the top half, up or down in the next byte.
        init?(data1: Int) {
            guard let key = MediaKey(code: (data1 & 0xFFFF_0000) >> 16) else { return nil }
            self.key = key
            isDown = (data1 & 0xFF00) >> 8 == 0xA
        }
    }

    /// The next level: sixteen steps from empty to full, or a quarter of one with Option-Shift,
    /// landing on the same marks macOS uses.
    static func step(from level: Double, up: Bool, fine: Bool) -> Double {
        let size = fine ? 1.0 / 64 : 1.0 / 16
        let position = level / size
        // A level sitting on a mark (give or take rounding) moves a whole step; one in between goes to the nearest mark that way.
        let next = up ? (position + 0.001).rounded(.down) + 1 : (position - 0.001).rounded(.up) - 1
        return min(max(next * size, 0), 1)
    }
}

/// Shows the volume, screen brightness and keyboard light in the notch in place of the macOS pop-ups.
/// It catches those keys before macOS does, changes the level itself and draws it in the notch, so there
/// is only ever one display of it. Off until you turn it on; needs Accessibility. A key it can't act on
/// (a TV's own volume, an external monitor's brightness) goes through to macOS as usual.
final class SystemHUD {
    static let shared = SystemHUD()

    enum Level: Equatable {
        case volume(Double, muted: Bool)
        case brightness(Double)
        case keyboard(Double)
    }

    /// Called on the main thread with the new level after each key press.
    var onLevel: ((Level) -> Void)?
    weak var audio: AudioService?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// Keys whose press was taken, so their release is taken too and macOS never sees half a press.
    private var held: [MediaKey] = []

    var isOn: Bool { tap != nil }

    func update() {
        let wanted = Prefs.systemHUD && AXIsProcessTrusted() && !SnapshotMode.isActive
        if wanted, tap == nil { start() } else if !wanted, tap != nil { stop() }
    }

    private func start() {
        // 14 is NX_SYSDEFINED, the kind of event the media keys send. CGEventType has no name for it.
        let mask = CGEventMask(1) << 14
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let hud = Unmanaged<SystemHUD>.fromOpaque(refcon).takeUnretainedValue()
            return hud.handle(type: type, event: event)
        }
        guard let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                              eventsOfInterest: mask, callback: callback,
                                              userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            Log.warn("hud", "Couldn't watch the volume and brightness keys")
            return
        }
        tap = created
        let loop = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
        source = loop
        CFRunLoopAddSource(CFRunLoopGetMain(), loop, .commonModes)
        CGEvent.tapEnable(tap: created, enable: true)
        Log.info("hud", "Volume and brightness show in the notch instead of the macOS pop-ups")
    }

    private func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        held = []
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS switches a slow tap off; switch it back on rather than leave the keys on the old pop-ups.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == 14, let native = NSEvent(cgEvent: event), native.subtype.rawValue == 8,
              let press = MediaKey.Press(data1: native.data1) else { return Unmanaged.passUnretained(event) }
        guard press.isDown else {
            guard let index = held.firstIndex(of: press.key) else { return Unmanaged.passUnretained(event) }
            held.remove(at: index)
            return nil
        }
        let flags = native.modifierFlags.intersection([.option, .shift, .command, .control])
        // Option on its own opens the matching page of System Settings; leave that to macOS.
        guard flags != .option, canAct(on: press.key) else { return Unmanaged.passUnretained(event) }
        if !held.contains(press.key) { held.append(press.key) }
        let fine = flags.contains([.option, .shift])
        // The tap has to answer quickly, so the work happens right after it.
        DispatchQueue.main.async { [weak self] in self?.act(on: press.key, fine: fine) }
        return nil
    }

    private func canAct(on key: MediaKey) -> Bool {
        switch key {
        case .volumeUp, .volumeDown: return audio?.canSetVolume ?? false
        case .mute: return audio?.canMute ?? false
        case .brightnessUp, .brightnessDown: return ScreenBrightness.display != nil
        case .keyboardUp, .keyboardDown: return KeyboardLight.shared.isAvailable
        }
    }

    private func act(on key: MediaKey, fine: Bool) {
        switch key {
        case .volumeUp, .volumeDown:
            guard let audio else { return }
            let next = MediaKey.step(from: audio.volume, up: key == .volumeUp, fine: fine)
            audio.setVolume(next)
            // Turning it all the way down mutes, and turning it up unmutes, like the real keys.
            if audio.isMuted != (next <= 0) { audio.setMuted(next <= 0) }
            audio.playVolumeTick()
            onLevel?(.volume(next, muted: next <= 0))
        case .mute:
            guard let audio else { return }
            audio.setMuted(!audio.isMuted)
            onLevel?(.volume(audio.volume, muted: audio.isMuted))
        case .brightnessUp, .brightnessDown:
            guard let display = ScreenBrightness.display, let level = ScreenBrightness.level(of: display) else { return }
            let next = MediaKey.step(from: level, up: key == .brightnessUp, fine: fine)
            ScreenBrightness.set(next, on: display)
            onLevel?(.brightness(next))
        case .keyboardUp, .keyboardDown:
            guard let level = KeyboardLight.shared.level else { return }
            let next = MediaKey.step(from: level, up: key == .keyboardUp, fine: fine)
            KeyboardLight.shared.set(next)
            onLevel?(.keyboard(next))
        }
    }

    /// How a level looks in the closed notch.
    static func activity(for level: Level) -> NotchActivity {
        switch level {
        case let .volume(value, muted):
            let symbol: String
            if muted || value < 0.01 { symbol = "speaker.slash.fill" }
            else if value < 0.34 { symbol = "speaker.wave.1.fill" }
            else if value < 0.67 { symbol = "speaker.wave.2.fill" }
            else { symbol = "speaker.wave.3.fill" }
            return NotchActivity(symbol: symbol, tint: .white, wide: true, level: muted ? 0 : value, kind: .volume)
        case let .brightness(value):
            return NotchActivity(symbol: value < 0.5 ? "sun.min.fill" : "sun.max.fill", tint: .yellow, wide: true, level: value, kind: .brightness)
        case let .keyboard(value):
            return NotchActivity(symbol: value <= 0 ? "light.min" : "light.max", tint: .white, wide: true, level: value, kind: .brightness)
        }
    }
}

/// The brightness of a display macOS can dim: the built-in one, or an Apple display.
/// There is no public call for it, so this uses the one Control Center uses, looked up at run time;
/// if a macOS update takes it away, the keys simply go back to macOS.
enum ScreenBrightness {
    private typealias Read = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Write = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool

    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let library, let symbol = dlsym(library, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    private static let getLevel = function("DisplayServicesGetBrightness", as: Read.self)
    private static let setLevel = function("DisplayServicesSetBrightness", as: Write.self)
    private static let canChange = function("DisplayServicesCanChangeBrightness", as: CanChange.self)

    /// The display the keys act on: the one under the pointer if it can be dimmed, otherwise the first that can.
    static var display: CGDirectDisplayID? {
        guard let canChange, getLevel != nil, setLevel != nil else { return nil }
        let point = NSEvent.mouseLocation
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let screens = NSScreen.screens
        let under = screens.filter { NSMouseInRect(point, $0.frame, false) }
        return (under + screens)
            .compactMap { $0.deviceDescription[key] as? CGDirectDisplayID }
            .first { canChange($0) }
    }

    static func level(of display: CGDirectDisplayID) -> Double? {
        var value: Float = 0
        guard let getLevel, getLevel(display, &value) == 0 else { return nil }
        return Double(value)
    }

    static func set(_ level: Double, on display: CGDirectDisplayID) {
        _ = setLevel?(display, Float(min(max(level, 0), 1)))
    }
}

/// The light under the keyboard, through the same private class Control Center uses, looked up at run time.
final class KeyboardLight {
    static let shared = KeyboardLight()

    private typealias Read = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias Write = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private let client: NSObject?
    private let keyboard: UInt64
    private let readSelector = NSSelectorFromString("brightnessForKeyboard:")
    private let writeSelector = NSSelectorFromString("setBrightness:forKeyboard:")

    private init() {
        let path = "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness"
        guard dlopen(path, RTLD_LAZY) != nil, let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else {
            client = nil
            keyboard = 0
            return
        }
        let made = type.init()
        let list = NSSelectorFromString("copyKeyboardBacklightIDs")
        var ids: [NSNumber] = []
        if made.responds(to: list) {
            ids = made.perform(list)?.takeRetainedValue() as? [NSNumber] ?? []
        }
        let usable = made.responds(to: readSelector) && made.responds(to: writeSelector)
        // No ids means this Mac's keyboard has no light.
        client = usable && !ids.isEmpty ? made : nil
        keyboard = ids.first?.uint64Value ?? 0
    }

    var isAvailable: Bool { client != nil }

    var level: Double? {
        guard let client, let method = client.method(for: readSelector) else { return nil }
        return Double(unsafeBitCast(method, to: Read.self)(client, readSelector, keyboard))
    }

    func set(_ level: Double) {
        guard let client, let method = client.method(for: writeSelector) else { return }
        _ = unsafeBitCast(method, to: Write.self)(client, writeSelector, Float(min(max(level, 0), 1)), keyboard)
    }
}
