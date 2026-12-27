/// Works out when a question has been heard completely, so that it can go out then and not after a fixed wait.
///
/// It only ever shortens the wait: the recognizer's final text ends it as well. The times are cautious, because a lost last
/// word costs more than a moment.
public struct SpeechEnd: Equatable, Sendable {
    public typealias Instant = ContinuousClock.Instant

    /// How long to go on listening when the keys are let go in the middle of a word.
    static let tail: Duration = .milliseconds(150)
    /// After this much silence nobody is in the middle of a word.
    static let pause: Duration = .milliseconds(300)
    /// The longest the recognizer should need to turn a sound into text, when text came after the sound and when none did.
    static let lag: Duration = .milliseconds(800)
    static let lagWithoutText: Duration = .milliseconds(1200)
    /// Text that has not changed for this long is not being revised any more.
    static let steady: Duration = .milliseconds(300)
    /// This far below the loudest moment counts as silence. In a room so loud that nothing does, only the final text or
    /// the times above end the wait.
    static let drop = 0.5
    /// How many sounds in a row make a voice. A single one can be a key being pressed next to the microphone, and next to
    /// that a soft voice would look like silence.
    static let sustained = 3

    /// The loudest level that was sustained.
    private let loudest: Double
    private let recent: [Double]
    private let lastVoiceAt: Instant?
    private let lastTextAt: Instant?

    public init() {
        self.init(loudest: 0, recent: [], lastVoiceAt: nil, lastTextAt: nil)
    }

    private init(loudest: Double, recent: [Double], lastVoiceAt: Instant?, lastTextAt: Instant?) {
        self.loudest = loudest
        self.recent = recent
        self.lastVoiceAt = lastVoiceAt
        self.lastTextAt = lastTextAt
    }

    /// Takes in the loudness of the latest sound, from 0 to 1.
    public func hearing(_ level: Double, at time: Instant) -> SpeechEnd {
        let recent = Array((recent + [level]).suffix(Self.sustained))
        let sustained = recent.count == Self.sustained ? recent.min() ?? 0 : 0
        let loudest = max(loudest, sustained)
        let isVoice = level >= loudest - Self.drop
        return SpeechEnd(
            loudest: loudest, recent: recent, lastVoiceAt: isVoice ? time : lastVoiceAt, lastTextAt: lastTextAt
        )
    }

    /// Notes that the recognized text has changed.
    public func reading(at time: Instant) -> SpeechEnd {
        SpeechEnd(loudest: loudest, recent: recent, lastVoiceAt: lastVoiceAt, lastTextAt: time)
    }

    /// How much longer the microphone should stay open once the keys are let go.
    public func tail(afterRelease release: Instant) -> Duration {
        guard let lastVoiceAt, lastVoiceAt.duration(to: release) >= Self.pause else { return Self.tail }
        return .zero
    }

    /// When the text counts as complete without the recognizer saying so, or nil as long as there is none.
    public var settlesAt: Instant? {
        guard let lastVoiceAt, let lastTextAt else { return nil }
        let lag = lastTextAt > lastVoiceAt ? Self.lag : Self.lagWithoutText
        return max(lastVoiceAt + lag, lastTextAt + Self.steady)
    }
}
