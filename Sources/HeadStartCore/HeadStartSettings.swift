/// Time since some fixed start, the same for everything that goes by one clock.
public typealias Moment = Duration

/// The language, and the times that decide when something goes out early.
public struct HeadStartSettings: Equatable, Sendable {
    public static let standard = HeadStartSettings()

    /// How long the transcript has to rest before a guess, or an app's name before the app is opened.
    static let steady: Duration = .milliseconds(250)
    /// So long after the last sound the recognizer may still come up with another word.
    static let recognizerLag: Duration = .milliseconds(600)
    /// The same two once the keys are up. Nobody says anything more then, and a wrong question costs no time: the right one goes out when it always does.
    static let steadyOnceReleased: Duration = .milliseconds(80)
    static let lagOnceReleased: Duration = .milliseconds(300)
    /// Words that have rested this long count although something can still be heard. In a noisy room, or next to a soft voice,
    /// everything sounds like a voice, so the sound may only ever delay things.
    static let restWhileHeard: Duration = .milliseconds(900)
    /// How often to look whether the pointer or the screen has moved while a guess depends on it.
    static let check: Duration = .milliseconds(250)
    /// How long before a guess a new picture is taken if one is needed, so that it is there when the guess goes out.
    static let lookAhead: Duration = .milliseconds(160)
    static let leastWords = 4
    static let guessesPerHold = 2
    /// macOS may show a sign for every picture, and somebody who thinks aloud pauses often. The one at the release comes on top.
    static let looksPerHold = 4
    /// Control and Option also start other apps' shortcuts. The same time as for a question in Wisp. Before this nothing is looked at,
    /// asked or opened.
    static let shortestHold: Duration = .milliseconds(350)
    /// A picture older than this may miss something that changed by itself.
    static let lookLife: Duration = .milliseconds(500)
    /// An answer that old at the release is not used, even if the screen looks the same: a small change may have been missed.
    static let guessLife: Duration = .seconds(8)
    /// How long the words may differ from the guess before it is given up. The recognizer often takes a word back.
    static let doubt: Duration = .milliseconds(400)
    /// After this long without use a connection may be closed.
    static let connectionLife: Duration = .seconds(25)

    /// The language that is listened for, such as "en".
    public let language: String

    public init(language: String = "en") {
        self.language = language
    }
}
