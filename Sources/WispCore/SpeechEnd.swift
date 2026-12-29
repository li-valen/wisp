/// Works out when a question has been heard completely, so that it can go out then and not after a fixed wait.
///
/// When in doubt it waits, because a lost last word costs more than a moment. In particular it never closes the microphone
/// while something said before the keys were let go can still be on its way.
public struct SpeechEnd: Equatable, Sendable {
    public typealias Instant = ContinuousClock.Instant

    /// A stretch of sound from the microphone.
    public struct Sound: Equatable, Sendable {
        /// Loudness from 0 to 1, for the meter.
        public let level: Double
        /// The same as it is, also where the meter shows nothing any more.
        public let decibels: Double
        /// When the last of it was said. It arrives later than that, and much later from a wireless microphone.
        public let until: Instant

        public init(level: Double, decibels: Double? = nil, until: Instant) {
            self.level = level
            self.decibels = decibels ?? -50 + 38 * level
            self.until = until
        }
    }

    private struct Arrival: Equatable {
        let sound: Sound
        let time: Instant
    }

    /// The longest to wait for sound that was said before the keys were let go. Then the microphone closes anyway.
    public static let longestWait: Duration = .milliseconds(600)
    /// How much to hear of what is said after the keys are let go, if that was in the middle of a word.
    static let tail: Duration = .milliseconds(100)
    /// After this much silence nobody is in the middle of a word.
    static let pause: Duration = .milliseconds(300)
    /// The least time to give the recognizer for turning a sound into text. An assumption about Apple's, on the safe side.
    static let lag: Duration = .milliseconds(1200)
    /// The same behind words that are complete already, such as "scroll down". If one was still missing, little is lost.
    static let shortLag: Duration = .milliseconds(400)
    /// Text that has not changed for this long is not being revised any more.
    static let steady: Duration = .milliseconds(300)
    /// How many sounds in a row make a voice or a silence. A single loud one can be a key being pressed next to the
    /// microphone, and a single soft one a gap between two syllables.
    static let sustained = 3
    /// How much louder than the room a voice has to be before anything counts as silence, and how close to the room's own
    /// level silence is. With less difference, only the recognizer's final text or the times above end the wait.
    static let clearDifference = 0.3, aboveRoom = 0.1
    /// How many sounds to remember, about a minute.
    private static let memory = 600

    private let arrivals: [Arrival]
    private let firstSoundAt: Instant?
    private let firstTextAt: Instant?
    private let lastTextAt: Instant?

    public init() {
        self.init(arrivals: [], firstSoundAt: nil, firstTextAt: nil, lastTextAt: nil)
    }

    private init(arrivals: [Arrival], firstSoundAt: Instant?, firstTextAt: Instant?, lastTextAt: Instant?) {
        self.arrivals = arrivals
        self.firstSoundAt = firstSoundAt
        self.firstTextAt = firstTextAt
        self.lastTextAt = lastTextAt
    }

    /// Takes in the latest sound, which arrived at `time`.
    public func hearing(_ sound: Sound, at time: Instant) -> SpeechEnd {
        SpeechEnd(
            arrivals: Array((arrivals + [Arrival(sound: sound, time: time)]).suffix(Self.memory)),
            firstSoundAt: firstSoundAt ?? time, firstTextAt: firstTextAt, lastTextAt: lastTextAt
        )
    }

    /// How long only the room was heard, or nil while it may be the voice, also because the two cannot be told apart.
    public func quiet(at time: Instant) -> Duration? {
        guard let silence, let latest = arrivals.last, latest.sound.level <= silence else { return nil }
        return lastVoice?.time.duration(to: time)
    }

    /// The loudest that lasted, which is the voice if there was one. Nil as long as hardly anything was heard.
    public var loudness: Double? { stretches.isEmpty ? nil : loudest }

    /// Notes that the recognized text has changed.
    public func reading(at time: Instant) -> SpeechEnd {
        SpeechEnd(arrivals: arrivals, firstSoundAt: firstSoundAt, firstTextAt: firstTextAt ?? time, lastTextAt: time)
    }

    /// Whether everything said before `release` has arrived, and the rest of a word that was being said then.
    public func hasHeard(release: Instant) -> Bool {
        guard let latest = arrivals.last, let lastVoice else { return false }
        let isMidWord = lastVoice.sound.until.duration(to: release) < Self.pause
        return latest.sound.until >= (isMidWord ? release + Self.tail : release)
    }

    /// When the text counts as complete without the recognizer saying so, or nil as long as there is none.
    ///
    /// New text is no proof that the last word is in it: it can belong to the words before. So the last sound gets the full
    /// time, and more than that if the first text of this question took longer.
    public var settlesAt: Instant? { settlesAt(isWhole: false) }

    /// - Parameter isWhole: Whether the text is a command that needs no more words.
    public func settlesAt(isWhole: Bool) -> Instant? {
        guard let lastVoice, let firstSoundAt, let firstTextAt, let lastTextAt else { return nil }
        let lag = isWhole ? Self.shortLag : max(Self.lag, firstSoundAt.duration(to: firstTextAt))
        return max(lastVoice.time + lag, lastTextAt + Self.steady)
    }

    /// The latest sound that was not silence.
    private var lastVoice: Arrival? {
        guard let silence else { return arrivals.last }
        return arrivals.last { $0.sound.level > silence } ?? arrivals.first
    }

    /// The loudest that silence gets here, or nil while voice and room cannot be told apart.
    private var silence: Double? {
        let room = stretches.compactMap { $0.max() }.min() ?? 0
        return !stretches.isEmpty && loudest - room >= Self.clearDifference ? room + Self.aboveRoom : nil
    }

    private var loudest: Double { stretches.compactMap { $0.min() }.max() ?? 0 }

    private var stretches: [ArraySlice<Double>] {
        let levels = arrivals.map(\.sound.level)
        return levels.count < Self.sustained ? [] : (Self.sustained...levels.count).map { levels[($0 - Self.sustained)..<$0] }
    }
}
