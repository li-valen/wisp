/// What somebody says without holding a key, from their first word on, and whether that was all of it. A value: every change makes a new one.
///
/// When in doubt it waits: a sentence that is cut in half costs more than half a second.
public struct SpokenTurn: Equatable, Sendable {
    public typealias Instant = ContinuousClock.Instant

    /// What else is known about the words.
    public struct Hint: Equatable, Sendable {
        /// They are a command that needs no more words, such as "scroll down".
        public var isWhole: Bool
        /// Claude was asked these very words already, so nothing is lost by going on now.
        public var isAsked: Bool
        /// The recognizer says by itself when words have settled.
        public var tellsSettled: Bool

        public init(isWhole: Bool = false, isAsked: Bool = false, tellsSettled: Bool = false) { (self.isWhole, self.isAsked, self.tellsSettled) = (isWhole, isAsked, tellsSettled) }
    }

    /// How long nobody has to talk until a sentence counts as over.
    static let quiet: Duration = .milliseconds(1200), quietOnceAsked: Duration = .milliseconds(900), quietBehindCommand: Duration = .milliseconds(600)
    /// Behind "and then".
    static let quietInTheMiddle: Duration = .milliseconds(2500)
    /// How long words have to rest if nobody says that they have settled.
    static let rest: Duration = .milliseconds(500)
    /// On top of that where the voice cannot be told from the room, as with music on: there only the words count.
    static let restInNoise: Duration = .milliseconds(800)

    public private(set) var text = ""
    /// When the first word came.
    public private(set) var begunAt: Instant?
    private var changedAt: Instant?
    private var hasSettled = false
    private var voice = Voice.unknown

    private enum Voice: Equatable { case unknown, heard, quiet(since: Instant) }

    public init() {}

    public var isVoiceHeard: Bool { voice == .heard }

    public func hearing(_ text: String, at now: Instant) -> SpokenTurn {
        guard text != self.text else { return self }
        return with { ($0.text, $0.begunAt, $0.changedAt, $0.hasSettled) = (text, begunAt ?? now, now, false) }
    }

    public func settling() -> SpokenTurn { with { $0.hasSettled = !text.isEmpty } }

    /// - Parameter quiet: How long only the room was heard. Nil while it may be the voice.
    public func voice(quietFor quiet: Duration?, at now: Instant) -> SpokenTurn {
        // As long as the room was never heard alone, nobody knows what is voice.
        let next: Voice = quiet.map { .quiet(since: now - $0) } ?? (voice == .unknown ? .unknown : .heard)
        return next == voice ? self : with { $0.voice = next }
    }

    /// When all of it was said, if nothing more is heard. Nil as long as they talk, or if they have not begun.
    public func endsAt(_ hint: Hint = Hint()) -> Instant? {
        guard let changedAt, !text.isEmpty else { return nil }
        let wait = HandsFreeWords.goOn(text) ? Self.quietInTheMiddle : hint.isWhole ? Self.quietBehindCommand : hint.isAsked ? Self.quietOnceAsked : Self.quiet
        // Words come later than their sound, so they have to be all there.
        if hint.tellsSettled, !hasSettled { return voice == .heard ? nil : changedAt + max(wait, Self.quiet) + Self.restInNoise }
        let known = hint.tellsSettled ? changedAt : changedAt + Self.rest
        switch voice {
        case let .quiet(since): return max(since + wait, known)
        // Nothing new for so long: that is somebody else, or a noise.
        case .heard: return changedAt + Self.quietInTheMiddle + Self.restInNoise
        case .unknown: return changedAt + wait + Self.restInNoise
        }
    }

    public func isOver(at now: Instant, _ hint: Hint = Hint()) -> Bool { endsAt(hint).map { $0 <= now } ?? false }

    private func with(_ change: (inout SpokenTurn) -> Void) -> SpokenTurn {
        var next = self
        change(&next)
        return next
    }
}
