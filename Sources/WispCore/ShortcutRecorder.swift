import CoreGraphics

/// Turns the keys that are pressed while a new shortcut is recorded into that shortcut, or into the reason why not.
///
/// It takes the most keys that were down at once, and decides when all of them are up again.
public struct ShortcutRecorder: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case modifiers(CGEventFlags)
        case capsLock
        case keyDown(OrdinaryKey, CGEventFlags)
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
    private let takenByMac: Set<KeyStroke>

    public init(takenByMac: Set<KeyStroke> = []) {
        self.init(held: .none, most: .none, takenByMac: takenByMac)
    }

    private init(held: HeldKeys, most: HeldKeys, takenByMac: Set<KeyStroke>) {
        self.held = held
        self.most = most
        self.takenByMac = takenByMac
    }

    public func updated(with event: Event) -> (state: ShortcutRecorder, outcome: Outcome?) {
        switch event {
        case .capsLock:
            return (ShortcutRecorder(takenByMac: takenByMac), .refused(.capsLock))
        case .modifiers(let flags):
            let now = HeldKeys(flags: flags, key: held.key)
            // While Command is down, macOS may not say that the key went up. Without its modifiers it is no shortcut any more.
            let isOver = now.modifiers.isEmpty && !held.modifiers.isEmpty
            return holding(isOver ? HeldKeys(flags: flags, key: nil) : now)
        case .keyDown(let key, let flags):
            // Without Fn being down, macOS marks some keys with it all the same.
            let isFnReal = !key.carriesFn || held.flags.contains(.maskSecondaryFn)
            let now = HeldKeys(flags: isFnReal ? flags : flags.subtracting(.maskSecondaryFn), key: key)
            if key.isEscape, now.modifiers.isEmpty { return (ShortcutRecorder(takenByMac: takenByMac), .cancelled) }
            return holding(now)
        case .keyUp(let code):
            return holding(HeldKeys(flags: held.flags, key: held.key?.code == code ? nil : held.key))
        }
    }

    private func holding(_ now: HeldKeys) -> (state: ShortcutRecorder, outcome: Outcome?) {
        if now.isEmpty, !most.isEmpty {
            let outcome: Outcome
            switch TalkShortcut.checked(most, takenByMac: takenByMac) {
            case .success(let shortcut): outcome = .chosen(shortcut)
            case .failure(let refusal): outcome = .refused(refusal)
            }
            return (ShortcutRecorder(held: now, most: .none, takenByMac: takenByMac), outcome)
        }
        let isNewKey = now.key != nil && now.key != most.key
        let isMore = isNewKey || (now.key == most.key && now.modifiers.count >= most.modifiers.count)
        return (ShortcutRecorder(held: now, most: isMore ? now : most, takenByMac: takenByMac), nil)
    }
}
