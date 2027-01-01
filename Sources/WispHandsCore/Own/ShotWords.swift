/// A picture of the screen, for the person to keep: "take a screenshot", "screenshot this window", "take a screenshot of the whole screen in 3 seconds".
public struct ShotWish: Equatable, Sendable {
    public enum Subject: Equatable, Sendable {
        /// What was circled while asking, or else the window in front.
        case this
        case window
        case screen
    }

    public let subject: Subject
    /// Just the pixels, without the frame around a window.
    public let isPlain: Bool
    public let withMarks: Bool
    /// In seconds.
    public let delay: Int

    public init(_ subject: Subject = .this, isPlain: Bool = false, withMarks: Bool = false, delay: Int = 0) {
        (self.subject, self.isPlain, self.withMarks, self.delay) = (subject, isPlain, withMarks, delay)
    }
}

/// The whole sentence has to be the command: "how do I take a screenshot" and "send Anna a screenshot" are for Claude.
enum ShotWords {
    private static let first: Set<String> = ["take", "grab", "capture", "make", "snap", "get", "shoot", "screenshot", "screen", "plain", "clean", "quick"]
    private static let longestDelay = 10

    static func mayBegin(with word: String) -> Bool { first.contains(word) }

    private static let taking = Phrases(
        "take|grab|capture|make|snap|get|shoot a|an|another? plain|clean|quick? screenshot",
        "take|grab|capture|make|snap|get|shoot a|an|another? plain|clean|quick? screen shot",
        "plain|clean|quick? screenshot", "plain|clean|quick? screen shot"
    )
    private static let capturing = Phrases<ShotWish.Subject>([("capture this|the window", .window), ("capture this|the|my screen", .screen)])
    private static let subjects = Phrases<ShotWish.Subject>([
        ("of? this|the|my front? window", .window), ("of? this|the|my whole|entire|full screen", .screen), ("of? this|the|my screen", .screen),
        ("of? this|that|it", .this),
    ])
    private static let marks = Phrases("with the|my|your marks|drawings", "including the|my|your marks|drawings")
    private static let plain = Phrases("plain", "without a|the? frame|background")
    private static let after = Phrases("in", "after"), seconds = Phrases("second|seconds")

    static func wish(in sentence: String) -> ShotWish? {
        guard let words = InstantWords.plainWords(in: sentence) else { return nil }
        var reader = PhraseReader(InstantWords.ending(words))
        var subject = reader.take(capturing)
        if subject == nil, reader.take(taking) == nil { return nil }
        var isPlain = words.contains("plain"), withMarks = false, delay = 0
        while !reader.isAtEnd {
            if let next = reader.take(subjects) {
                subject = next
            } else if reader.take(marks) != nil {
                withMarks = true
            } else if reader.take(plain) != nil {
                isPlain = true
            } else if let wait = wait(&reader) {
                delay = wait
            } else {
                return nil
            }
        }
        return ShotWish(subject ?? .this, isPlain: isPlain, withMarks: withMarks, delay: delay)
    }

    private static func wait(_ reader: inout PhraseReader) -> Int? {
        guard reader.take(after) != nil, let number = reader.take(InstantLists.numbers) ?? reader.takeDigits(),
              (1...longestDelay).contains(number), reader.take(seconds) != nil else { return nil }
        return number
    }

    /// Whether more words can still make one of them.
    static func mayBecomeWish(_ soFar: String) -> Bool {
        guard let words = InstantWords.plainWords(in: soFar) else { return false }
        if wish(in: soFar) != nil { return true }
        var reader = PhraseReader(words)
        _ = reader.take(capturing)
        if reader.isAtEnd { return true }
        reader = PhraseReader(words)
        if reader.take(taking) == nil { return reader.mayGoOn }
        // What comes behind is short, so it is not looked at closely.
        return reader.rest.count <= 6
    }
}
