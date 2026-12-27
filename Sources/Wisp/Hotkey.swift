import AppKit
import ApplicationServices
import WispCore

/// Watches for Control+Option anywhere in the system. The tap is listen-only and receives modifier changes only, so
/// Wisp never sees which keys are typed. To tell a question from another app's shortcut, it compares the system's count of
/// key presses, which is only a number.
///
/// Every `onPress` is followed by exactly one `onRelease` or one `onInterrupt`, even if the system disables the tap,
/// another app turns on secure input, or `stop()` is called while the keys are down.
@MainActor
final class Hotkey {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    /// The hold was not a question: another key joined in, or the shortcut was turned off.
    var onInterrupt: (() -> Void)?

    private static let holdCheckInterval: TimeInterval = 0.2

    private var tap: CFMachPort?
    private var chord = ChordState()
    private var holdCheck: Timer?

    deinit {
        holdCheck?.invalidate()
        if let tap { CFMachPortInvalidate(tap) }
    }

    /// Returns false when the app may not listen yet. It never prompts, and calling it again while running changes
    /// nothing, so it is safe to call from a permission poll.
    func start() -> Bool {
        if let tap {
            if isAlive(tap) { return true }
            stop()
        }
        // Creating a tap without permission would make macOS prompt, so ask quietly first.
        guard AccessibilityAccess.isGranted || CGPreflightListenEventAccess() else { return false }
        guard let created = makeTap() else { return false }
        tap = created
        return true
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }  // also removes its run loop source
        tap = nil
        let wasPressed = chord.isPressed
        chord = ChordState()
        watchHold(false)
        if wasPressed { onInterrupt?() }
    }

    private func isAlive(_ tap: CFMachPort) -> Bool {
        guard CFMachPortIsValid(tap) else { return false }
        if CGEvent.tapIsEnabled(tap: tap) { return true }
        CGEvent.tapEnable(tap: tap, enable: true)
        return CGEvent.tapIsEnabled(tap: tap)
    }

    private func makeTap() -> CFMachPort? {
        let callback: CGEventTapCallBack = { _, type, event, context in
            if let context {
                let hotkey = Unmanaged<Hotkey>.fromOpaque(context).takeUnretainedValue()
                let flags = event.flags
                // The source is on the main run loop, so this always runs on the main thread.
                MainActor.assumeIsolated { hotkey.receive(type, flags: flags) }
            }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(1) << CGEventType.flagsChanged.rawValue,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return nil }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return nil
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return tap
    }

    private func receive(_ type: CGEventType, flags: CGEventFlags) {
        switch type {
        case .flagsChanged:
            apply(flags)
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Changes may have been missed while the tap was off, so catch up with the keyboard as it is now.
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            apply(CGEventSource.flagsState(.combinedSessionState))
        default:
            break
        }
    }

    private func apply(_ flags: CGEventFlags) {
        let (next, change) = chord.updated(with: flags, keyPresses: Self.keyPresses)
        chord = next
        switch change {
        case .pressed:
            watchHold(true)
            onPress?()
        case .released:
            watchHold(false)
            onRelease?()
        case .interrupted:
            watchHold(false)
            onInterrupt?()
        case nil:
            break
        }
    }

    /// How many keys have been pressed since the Mac started, modifiers not included. Reading it needs no permission.
    private static var keyPresses: UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }

    /// The tap sees neither other keys nor, during secure input, the release, and both would leave the microphone on. So
    /// look now and then while the keys are down.
    private func watchHold(_ isNeeded: Bool) {
        holdCheck?.invalidate()
        holdCheck = nil
        guard isNeeded else { return }
        let timer = Timer(timeInterval: Self.holdCheckInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkHold() }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdCheck = timer
    }

    private func checkHold() {
        let session = CGEventSource.flagsState(.combinedSessionState)
        let hardware = CGEventSource.flagsState(.hidSystemState)
        let areKeysUp = !ChordState.isChordHeld(in: session) && !ChordState.isChordHeld(in: hardware)
        apply(areKeysUp ? session : chord.heldFlags)
    }
}
