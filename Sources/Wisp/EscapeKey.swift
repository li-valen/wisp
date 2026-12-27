import AppKit
import Carbon.HIToolbox
import os

/// Takes the Escape key while a board is open, whichever app is in front.
///
/// macOS reports only this one key, as a registered shortcut, so Wisp still never sees what is typed. The app in front does not
/// get the key meanwhile, so it is only taken for as long as Escape has something to close.
@MainActor
final class EscapeKey {
    var onPress: (() -> Void)?

    private static let signature = OSType(0x5749_5350)  // "WISP"
    private static let log = Logger(subsystem: "com.valen.wisp", category: "escape")

    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }

    /// Does nothing if it is already on or off. When macOS refuses, the board still has its close button.
    func set(isOn: Bool) {
        guard isOn != (key != nil) else { return }
        if isOn { register() } else { unregister() }
    }

    private func register() {
        guard installHandler() else { return }
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        var made: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(kVK_Escape), 0, id, GetApplicationEventTarget(), 0, &made)
        guard status == noErr else { return Self.log.error("Escape could not be registered: \(status)") }
        key = made
    }

    private func unregister() {
        if let key {
            let status = UnregisterEventHotKey(key)
            if status != noErr { Self.log.error("Escape could not be given back: \(status)") }
        }
        key = nil
    }

    private func installHandler() -> Bool {
        guard handler == nil else { return true }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let escape = Unmanaged<EscapeKey>.fromOpaque(context).takeUnretainedValue()
            // Carbon events arrive on the main thread. The key is given back in here, so let this event end first.
            DispatchQueue.main.async { escape.onPress?() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status != noErr { Self.log.error("Escape cannot be watched: \(status)") }
        return status == noErr
    }
}
