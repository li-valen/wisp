import AppKit
import ApplicationServices

/// Decides when holding Control+Option starts and ends, from modifier flags alone.
struct ChordState: Equatable {
    enum Change: Equatable { case pressed, released }

    private static let chord: CGEventFlags = [.maskControl, .maskAlternate]
    private static let relevant: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]

    let isPressed: Bool
    private let held: UInt64

    init() {
        self.init(isPressed: false, held: 0)
    }

    private init(isPressed: Bool, held: UInt64) {
        self.isPressed = isPressed
        self.held = held
    }

    static func isChordHeld(in flags: CGEventFlags) -> Bool {
        flags.isSuperset(of: chord)
    }

    /// A press needs exactly Control+Option, reached by adding a key: letting go of Command in Control+Option+Command
    /// must not start listening. Once pressed, extra modifiers are ignored until Control or Option is lifted.
    func updated(with flags: CGEventFlags) -> (state: ChordState, change: Change?) {
        let now = flags.intersection(Self.relevant)
        if isPressed {
            let isHeld = Self.isChordHeld(in: now)
            return (ChordState(isPressed: isHeld, held: now.rawValue), isHeld ? nil : .released)
        }
        let hasAddedKey = CGEventFlags(rawValue: held).isStrictSubset(of: now)
        let begins = now == Self.chord && hasAddedKey
        return (ChordState(isPressed: begins, held: now.rawValue), begins ? .pressed : nil)
    }
}

/// Watches for Control+Option anywhere in the system. The tap is listen-only and receives modifier changes only, so
/// Wisp never sees which keys are typed.
///
/// Every `onPress` is followed by exactly one `onRelease`, even if the system disables the tap, another app turns on
/// secure input, or `stop()` is called while the keys are down.
@MainActor
final class Hotkey {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?

    private static let releaseCheckInterval: TimeInterval = 0.5

    private var tap: CFMachPort?
    private var chord = ChordState()
    private var releaseCheck: Timer?

    deinit {
        releaseCheck?.invalidate()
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
        guard AXIsProcessTrusted() || CGPreflightListenEventAccess() else { return false }
        guard let created = makeTap() else { return false }
        tap = created
        return true
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }  // also removes its run loop source
        tap = nil
        let wasPressed = chord.isPressed
        chord = ChordState()
        watchForMissedRelease(false)
        if wasPressed { onRelease?() }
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
        let (next, change) = chord.updated(with: flags)
        chord = next
        switch change {
        case .pressed:
            watchForMissedRelease(true)
            onPress?()
        case .released:
            watchForMissedRelease(false)
            onRelease?()
        case nil:
            break
        }
    }

    /// Secure input can hide the release from the tap, which would leave the microphone on. While the keys are down,
    /// check the keyboard state now and then.
    private func watchForMissedRelease(_ isNeeded: Bool) {
        releaseCheck?.invalidate()
        releaseCheck = nil
        guard isNeeded else { return }
        let timer = Timer(timeInterval: Self.releaseCheckInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseIfKeysAreUp() }
        }
        RunLoop.main.add(timer, forMode: .common)
        releaseCheck = timer
    }

    private func releaseIfKeysAreUp() {
        let session = CGEventSource.flagsState(.combinedSessionState)
        let hardware = CGEventSource.flagsState(.hidSystemState)
        guard !ChordState.isChordHeld(in: session), !ChordState.isChordHeld(in: hardware) else { return }
        apply(session)
    }
}
