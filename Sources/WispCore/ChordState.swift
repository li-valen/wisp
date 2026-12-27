import CoreGraphics

/// Decides when holding the shortcut starts and ends a question, from the modifier keys and a count of key presses.
///
/// Other apps use the same keys for shortcuts such as Control+Option+Left. As soon as another key joins in, the hold
/// was one of those and not a question, so it is interrupted. The count says that a key was pressed, never which one. For
/// keys that change what a click does, clicks and drags are in the same count.
///
/// A single modifier is also how accented letters are typed. It counts only after it has been down by itself for a moment.
public struct ChordState: Equatable, Sendable {
    public enum Change: Equatable, Sendable { case pressed, released, interrupted }
    public typealias Instant = ContinuousClock.Instant

    /// How long a single modifier has to be down by itself.
    public static let loneWait: Duration = .milliseconds(180)

    private enum Phase: Equatable {
        case idle
        case waiting(since: Instant, keyPresses: UInt32)
        /// Wisp is listening. The count is the one from when the keys went down.
        case holding(keyPresses: UInt32)
    }

    private let shortcut: TalkShortcut
    private let wait: Duration
    /// The modifiers that were down at the last update.
    private let held: UInt64
    private let phase: Phase
    /// When a single modifier went down and up again, if that was too brief to count as a hold. Set for one update only.
    public let tap: ClosedRange<Instant>?

    /// - Parameter wait: Only for a shortcut of a single modifier.
    public init(for shortcut: TalkShortcut = .standard, wait: Duration = loneWait) {
        self.init(shortcut: shortcut, wait: wait, held: 0, phase: .idle, tap: nil)
    }

    private init(shortcut: TalkShortcut, wait: Duration, held: UInt64, phase: Phase, tap: ClosedRange<Instant>?) {
        (self.shortcut, self.wait, self.held, self.phase, self.tap) = (shortcut, wait, held, phase, tap)
    }

    public var isPressed: Bool { if case .holding = phase { true } else { false } }
    public var heldFlags: CGEventFlags { CGEventFlags(rawValue: held) }

    /// When a single modifier that is down begins to count, if no other key comes. Update the state again then.
    public var settlesAt: Instant? { if case let .waiting(since, _) = phase { since + wait } else { nil } }

    /// Does not look at the sides, which the system leaves out when it is asked for the keys that are down.
    public func isHeld(in flags: CGEventFlags) -> Bool { flags.isSuperset(of: shortcut.flags) }

    /// A press needs exactly the keys of the shortcut, reached by adding a key: letting go of Command in
    /// Control+Option+Command must not start listening. After an interruption, one of them has to be lifted before the
    /// next press.
    public func updated(
        with flags: CGEventFlags, keyPresses: UInt32, at time: Instant = .now
    ) -> (state: ChordState, change: Change?) {
        let now = withKnownSide(flags).intersection(relevant)
        switch phase {
        case .idle:
            guard !chord.isEmpty, now == chord, heldFlags.isStrictSubset(of: now) else { return (moved(now, .idle), nil) }
            if shortcut.isLone { return (moved(now, .waiting(since: time, keyPresses: keyPresses)), nil) }
            return (moved(now, .holding(keyPresses: keyPresses)), .pressed)
        case let .waiting(since, atStart):
            if keyPresses != atStart { return (moved(now, .idle), nil) }
            if !now.isSuperset(of: chord) { return (moved(now, .idle, tap: since <= time ? since...time : nil), nil) }
            if now != chord { return (moved(now, .idle), nil) }
            return time < since + wait ? (self, nil) : (moved(now, .holding(keyPresses: atStart)), .pressed)
        case let .holding(atStart):
            if keyPresses != atStart { return (moved(now, .idle), .interrupted) }
            if !now.isSuperset(of: chord) { return (moved(now, .idle), .released) }
            return now == chord ? (self, nil) : (moved(now, .idle), .interrupted)
        }
    }

    private func moved(_ now: CGEventFlags, _ phase: Phase, tap: ClosedRange<Instant>? = nil) -> ChordState {
        ChordState(shortcut: shortcut, wait: wait, held: now.rawValue, phase: phase, tap: tap)
    }

    // MARK: - The keys that matter

    /// The single modifier whose side counts.
    private var sided: ModifierKey? { shortcut.isLone ? shortcut.modifiers.first : nil }

    /// Empty for a shortcut with an ordinary key, which macOS reports by itself.
    private var chord: CGEventFlags {
        guard shortcut.key == nil else { return [] }
        return sided?.flags(on: .right) ?? shortcut.flags
    }

    /// Fn is only looked at when it is part of the shortcut, and Caps Lock never.
    private var relevant: CGEventFlags {
        let sides = sided == nil ? [] : ModifierKey.allCases.reduce(CGEventFlags()) { $0.union($1.sides) }
        return [.maskControl, .maskAlternate, .maskCommand, .maskShift, chord, sides]
    }

    /// Flags without a side say nothing new about it, so the key that was down still is.
    private func withKnownSide(_ flags: CGEventFlags) -> CGEventFlags {
        guard let sided, flags.contains(sided.flag), flags.isDisjoint(with: sided.sides) else { return flags }
        return flags.union(heldFlags.intersection(sided.sides))
    }
}
