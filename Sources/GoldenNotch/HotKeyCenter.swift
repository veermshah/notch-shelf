import Carbon.HIToolbox
import Foundation

/// Global keyboard shortcuts through Carbon's RegisterEventHotKey.
/// Unlike a global key monitor, this needs no Accessibility or Input Monitoring permission,
/// and it reports both press and release, which push-to-talk needs.
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    static let pressed = Notification.Name("GoldenNotchHotKeyPressed")
    static let released = Notification.Name("GoldenNotchHotKeyReleased")

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlerInstalled = false

    private init() {}

    @discardableResult
    func register(id: UInt32, keyCode: UInt32, modifiers: UInt32) -> Bool {
        installHandlerIfNeeded()
        guard refs[id] == nil else { return true }
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4E53_484C), id: id) // "NSHL"
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs[id] = ref
            return true
        }
        return false
    }

    func unregister(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) {
            UnregisterEventHotKey(ref)
        }
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let result = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard result == noErr else { return result }
            let name = GetEventKind(event) == UInt32(kEventHotKeyPressed) ? HotKeyCenter.pressed : HotKeyCenter.released
            NotificationCenter.default.post(name: name, object: nil, userInfo: ["id": hotKeyID.id])
            return noErr
        }, specs.count, &specs, nil, nil)
        handlerInstalled = status == noErr
    }
}
