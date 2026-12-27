import AppKit
import ApplicationServices

/// Reports modifier changes anywhere in the system. The tap is listen-only and receives nothing else, so Wisp never sees
/// which keys are typed.
@MainActor
final class ModifierTap: KeyWatch {
    private let onChange: @MainActor (CGEventFlags?) -> Void
    private var tap: CFMachPort?

    init(onChange: @escaping @MainActor (CGEventFlags?) -> Void) {
        self.onChange = onChange
    }

    deinit {
        if let tap { CFMachPortInvalidate(tap) }
    }

    /// False also when macOS ended the tap and does not take it up again.
    var isRunning: Bool { tap.map(isAlive) ?? false }

    /// Returns false when the app may not listen yet.
    func start() -> Bool {
        if isRunning { return true }
        stop()
        // Creating a tap without permission would make macOS prompt, so ask quietly first.
        guard AccessibilityAccess.isGranted || CGPreflightListenEventAccess() else { return false }
        guard let created = makeTap() else { return false }
        tap = created
        return true
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }  // also removes its run loop source
        tap = nil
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
                let tap = Unmanaged<ModifierTap>.fromOpaque(context).takeUnretainedValue()
                let flags = event.flags
                // The source is on the main run loop, so this always runs on the main thread.
                MainActor.assumeIsolated { tap.receive(type, flags: flags) }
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
            onChange(flags)
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Changes may have been missed while the tap was off, so catch up with the keyboard as it is now.
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            onChange(nil)
        default:
            break
        }
    }
}
