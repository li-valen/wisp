import CoreGraphics

/// Decides when holding Control+Option starts and ends a question, from the modifier keys and a count of key presses.
///
/// Other apps use the same two keys for shortcuts such as Control+Option+Left. As soon as another key joins in, the hold
/// was one of those and not a question, so it is interrupted. The count says that a key was pressed, never which one.
public struct ChordState: Equatable, Sendable {
    public enum Change: Equatable, Sendable { case pressed, released, interrupted }

    private static let chord: CGEventFlags = [.maskControl, .maskAlternate]
    private static let relevant: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]

    /// The modifiers that were down at the last update.
    private let held: UInt64
    /// The count of key presses when the hold began, or nil when Wisp is not listening.
    private let keyPressesAtStart: UInt32?

    public init() {
        self.init(held: 0, keyPressesAtStart: nil)
    }

    private init(held: UInt64, keyPressesAtStart: UInt32?) {
        self.held = held
        self.keyPressesAtStart = keyPressesAtStart
    }

    public var isPressed: Bool { keyPressesAtStart != nil }
    public var heldFlags: CGEventFlags { CGEventFlags(rawValue: held) }

    public static func isChordHeld(in flags: CGEventFlags) -> Bool {
        flags.isSuperset(of: chord)
    }

    /// A press needs exactly Control+Option, reached by adding a key: letting go of Command in Control+Option+Command
    /// must not start listening. After an interruption, Control or Option has to be lifted before the next press.
    public func updated(with flags: CGEventFlags, keyPresses: UInt32) -> (state: ChordState, change: Change?) {
        let now = flags.intersection(Self.relevant)
        guard let keyPressesAtStart else {
            let begins = now == Self.chord && heldFlags.isStrictSubset(of: now)
            return (ChordState(held: now.rawValue, keyPressesAtStart: begins ? keyPresses : nil), begins ? .pressed : nil)
        }
        let idle = ChordState(held: now.rawValue, keyPressesAtStart: nil)
        if keyPresses != keyPressesAtStart { return (idle, .interrupted) }
        if !Self.isChordHeld(in: now) { return (idle, .released) }
        return now == Self.chord ? (self, nil) : (idle, .interrupted)
    }
}
