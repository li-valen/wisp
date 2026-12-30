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
        /// They are a whole request by themselves. What comes after it is asked together with it.
        public var isRequest: Bool
        /// The recognizer says by itself when words have settled.
        public var tellsSettled: Bool

        public init(isWhole: Bool = false, isAsked: Bool = false, isRequest: Bool = false, tellsSettled: Bool = false) {
            (self.isWhole, self.isAsked, self.isRequest, self.tellsSettled) = (isWhole, isAsked, isRequest, tellsSettled)
        }
    }

    /// How long nobody has to talk until a sentence counts as over. Whoever was only thinking and goes on before the answer comes is asked as one, so a sentence that
    /// is cut costs a question and not the sentence.
    public struct Pace: Equatable, Sendable {
        public var quiet: Duration = .milliseconds(850), onceAsked: Duration = .milliseconds(650), behindCommand: Duration = .milliseconds(500)
        /// Behind a whole request: hardly longer than between two words.
        public var behindRequest: Duration = .milliseconds(450)
        /// Behind one to three words: "so what", and then comes the question.
        public var behindFewWords: Duration = .milliseconds(1200)
        /// Behind "and then".
        public var inTheMiddle: Duration = .milliseconds(2500)

        public init() {}
        public static let standard = Pace()

        func wait(behind text: String, _ hint: Hint) -> Duration {
            if HandsFreeWords.goOn(text) { return inTheMiddle }
            if hint.isWhole { return behindCommand }
            if HandsFreeWords.count(in: text) < SpokenTurn.few { return behindFewWords }
            let usual = hint.isAsked ? onceAsked : quiet
            return hint.isRequest ? min(behindRequest, usual) : usual
        }
    }

    static let few = 4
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
    private let pace: Pace

    private enum Voice: Equatable { case unknown, heard, quiet(since: Instant) }

    public init(pace: Pace = .standard) { self.pace = pace }

    public var isVoiceHeard: Bool { voice == .heard }
    public var isSettled: Bool { hasSettled }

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
        let wait = pace.wait(behind: text, hint)
        // Words come later than their sound, so they have to be all there.
        if hint.tellsSettled, !hasSettled { return voice == .heard ? nil : changedAt + max(wait, pace.behindFewWords) + Self.restInNoise }
        let known = hint.tellsSettled ? changedAt : changedAt + Self.rest
        switch voice {
        case let .quiet(since): return max(since + wait, known)
        // Nothing new for so long: that is somebody else, or a noise.
        case .heard: return changedAt + pace.inTheMiddle + Self.restInNoise
        case .unknown: return changedAt + max(wait, pace.behindFewWords) + Self.restInNoise
        }
    }

    public func isOver(at now: Instant, _ hint: Hint = Hint()) -> Bool { endsAt(hint).map { $0 <= now } ?? false }

    private func with(_ change: (inout SpokenTurn) -> Void) -> SpokenTurn {
        var next = self
        change(&next)
        return next
    }
}
