import CoreGraphics

/// Turns the keys that are pressed while a new shortcut is recorded into that shortcut, or into the reason why not.
///
/// It takes the most keys that were down at once, and decides when all of them are up again.
///
/// A combination that macOS or another app takes never arrives here: of Command+Shift+3 only Command and Shift are heard. So
/// the system's count of key presses has to agree with the keys that did arrive.
public struct ShortcutRecorder: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case modifiers(CGEventFlags)
        case capsLock
        case keyDown(OrdinaryKey, CGEventFlags)
        /// A key that stays down and types again.
        case keyRepeat
        case keyUp(UInt16)
    }

    public enum Outcome: Equatable, Sendable {
        case chosen(TalkShortcut)
        case refused(ShortcutRefusal)
        case cancelled
    }

    /// The keys that are down now.
    public let held: HeldKeys
    /// The most that were down at once since the last decision.
    private let most: HeldKeys
    /// What the system's count is at least, if every key since the first one of this try was heard.
    private let expected: UInt32
    private let takenByMac: Set<KeyStroke>

    public init(takenByMac: Set<KeyStroke> = []) {
        self.init(held: .none, most: .none, expected: 0, takenByMac: takenByMac)
    }

    private init(held: HeldKeys, most: HeldKeys, expected: UInt32, takenByMac: Set<KeyStroke>) {
        (self.held, self.most, self.expected, self.takenByMac) = (held, most, expected, takenByMac)
    }

    /// - Parameter keyPresses: The system's count of key presses at the time of the event.
    public func updated(with event: Event, keyPresses: UInt32) -> (state: ShortcutRecorder, outcome: Outcome?) {
        counting(event, keyPresses).taking(event, keyPresses)
    }

    /// The count begins anew with the first key of each try, so that a key that got lost before does not spoil this one.
    /// macOS does not say for sure whether repeats are in its count. They are expected here, which never refuses good keys.
    private func counting(_ event: Event, _ keyPresses: UInt32) -> ShortcutRecorder {
        let isFirst = held.isEmpty && most.isEmpty
        let isPress = switch event {
        case .keyDown, .keyRepeat: true
        case .modifiers, .capsLock, .keyUp: false
        }
        let next = isFirst ? keyPresses : expected &+ (isPress ? 1 : 0)
        return ShortcutRecorder(held: held, most: most, expected: next, takenByMac: takenByMac)
    }

    private func taking(_ event: Event, _ keyPresses: UInt32) -> (state: ShortcutRecorder, outcome: Outcome?) {
        switch event {
        case .capsLock:
            return (ShortcutRecorder(takenByMac: takenByMac), .refused(.capsLock))
        case .modifiers(let flags):
            let now = HeldKeys(flags: flags, key: held.key)
            // While Command is down, macOS may not say that the key went up. Without its modifiers it is no shortcut any more.
            let isOver = now.modifiers.isEmpty && !held.modifiers.isEmpty
            return holding(isOver ? HeldKeys(flags: flags, key: nil) : now, keyPresses)
        case .keyDown(let key, let flags):
            // Without Fn being down, macOS marks some keys with it all the same.
            let isFnReal = !key.carriesFn || held.flags.contains(.maskSecondaryFn)
            let now = HeldKeys(flags: isFnReal ? flags : flags.subtracting(.maskSecondaryFn), key: key)
            if key.isEscape, now.modifiers.isEmpty { return (ShortcutRecorder(takenByMac: takenByMac), .cancelled) }
            return holding(now, keyPresses)
        case .keyRepeat:
            return (self, nil)
        case .keyUp(let code):
            return holding(HeldKeys(flags: held.flags, key: held.key?.code == code ? nil : held.key), keyPresses)
        }
    }

    private func holding(_ now: HeldKeys, _ keyPresses: UInt32) -> (state: ShortcutRecorder, outcome: Outcome?) {
        if now.isEmpty, !most.isEmpty { return (moved(to: now, most: .none), decision(keyPresses)) }
        let isNewKey = now.key != nil && now.key != most.key
        let isMore = isNewKey || (now.key == most.key && now.modifiers.count >= most.modifiers.count)
        return (moved(to: now, most: isMore ? now : most), nil)
    }

    private func decision(_ keyPresses: UInt32) -> Outcome {
        // The count starts over after its largest number, so only the difference says which one is ahead.
        if Int32(bitPattern: keyPresses &- expected) > 0 { return .refused(.usedElsewhere) }
        switch TalkShortcut.checked(most, takenByMac: takenByMac) {
        case .success(let shortcut): return .chosen(shortcut)
        case .failure(let refusal): return .refused(refusal)
        }
    }

    private func moved(to now: HeldKeys, most: HeldKeys) -> ShortcutRecorder {
        ShortcutRecorder(held: now, most: most, expected: expected, takenByMac: takenByMac)
    }
}
