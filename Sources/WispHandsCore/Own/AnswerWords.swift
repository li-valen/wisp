import Foundation

/// What to do with the last answer.
public enum AnswerUse: Equatable, Sendable {
    case copy
    /// Puts it where the cursor is.
    case insert(Piece)
    /// "Paste it here": the same as "type it here", unless they have copied something since.
    case paste

    public enum Piece: Equatable, Sendable {
        case answer
        /// "Type it here". That is what the last answer wrote on a board, or else something on the screen.
        case text
        /// "Type the command". The same.
        case code
    }
}

/// "Copy your answer", "type your answer here", "type it here": whole sentences about what Wisp has said or written last.
///
/// "Copy that" is not one of them: `CopyWords` has it, and LaTeX.
public enum AnswerWords {
    public static func use(in sentence: String) -> AnswerUse? {
        guard let words = InstantWords.plainWords(in: sentence) else { return nil }
        var reader = PhraseReader(InstantWords.ending(words))
        guard let use = reader.take(phrases), reader.isAtEnd else { return nil }
        return use
    }

    /// "Copy the answer", "insert that answer": Wisp's own if it has just given one, and later as well one on the screen.
    public static func mayMeanAnother(_ sentence: String) -> Bool {
        let words = InstantWords.plain(sentence)
        return words.contains("answer") && !words.contains(where: ["your", "last"].contains)
    }

    /// Whether it needs no more words. "Type it" does: it may go on with "in French", and then it would stand there already.
    static func isComplete(_ sentence: String) -> Bool {
        guard let use = use(in: sentence) else { return false }
        return use == .copy || InstantWords.ending(InstantWords.plain(sentence)[...]).last.map(["here", "there"].contains) ?? false
    }

    /// Whether one can begin with this word.
    static func mayBegin(with word: String) -> Bool { firstWords.contains(word) }

    private static let firstWords = phrases.firstWords

    /// Whether a sentence that is still being said is one, or can become one with more words.
    public static func mayBecomeUse(_ soFar: String) -> Bool {
        guard let words = InstantWords.plainWords(in: soFar) else { return false }
        return InstantLists.before.goOn(after: words) || phrases.goOn(after: words) || use(in: soFar) != nil
            || InstantWords.isPolitelyEnding(words) { use(in: $0.joined(separator: " ")) != nil }
    }

    private static let phrases = Phrases<AnswerUse>([
        ("copy your last? answer|reply|response", .copy), ("copy what you just? said|wrote", .copy), ("copy what you told me", .copy),
        // Not "the last reply", which is one of several in a mail or a chat.
        ("copy the last answer|response", .copy), ("copy the|that answer", .copy), ("type|insert|paste|put the last answer|response in? here|there?", .insert(.answer)),
        // Not "type the answer": on a worksheet that is something to work out.
        ("insert|paste the|that answer in? here|there?", .insert(.answer)),
        ("type|insert|paste|put your last? answer|reply|response in? here|there?", .insert(.answer)), ("write your last? answer|reply|response here", .insert(.answer)),
        ("type|insert|paste|put what you just? said|wrote in? here|there?", .insert(.answer)),
        ("type|insert it|that|this in? here|there?", .insert(.text)), ("put|write it|that|this in? here|there", .insert(.text)), ("paste it|that|this in? here|there", .paste),
        ("type|insert|put|write it|that|this where the|my cursor is", .insert(.text)), ("paste it|that|this where the|my cursor is", .paste),
        ("type|insert|paste|put the|that|this reply|draft|text|email|message|letter in? here|there?", .insert(.text)),
        ("type|insert|paste|put the|that|this command|code|snippet in? here|there?", .insert(.code)),
    ])
}

/// How a finished text gets to where the cursor is.
public enum CursorWay: Equatable, Sendable {
    /// One line. The clipboard stays as it is.
    case types(String)
    /// Several. Typed, each would end with a press of Return: that sends in many chats, and many editors go on with a list or an indent by themselves.
    case pastes(String)
    /// In a terminal each line would run as soon as it is there. So it is theirs to paste.
    case copies(String)
    case password, nowhere

    /// - Parameter code: The commands in it. The words around them are nothing for a terminal.
    public init(for text: String, code: String? = nil, at place: CursorPlace, in app: FrontApp?) {
        let isTerminal = app?.isTerminal ?? false
        let text = (isTerminal ? code ?? text : text).trimmingCharacters(in: .whitespacesAndNewlines)
        let isOneLine = text.rangeOfCharacter(from: .newlines.union(.controlCharacters)) == nil
        switch place {
        case .password: self = .password
        case .elsewhere: self = .nowhere
        case _ where isOneLine: self = .types(text)
        case .text(isOneLine: true): self = .types(text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        case .text, .unknown: self = isTerminal ? .copies(text) : .pastes(text)
        }
    }
}

extension FrontApp {
    /// Where each line runs as soon as it is there.
    public var isTerminal: Bool { RiskJudge.isTerminal(ActionContext(app: self)) }
}

/// What has the cursor.
public enum CursorPlace: Equatable, Sendable {
    case text(isOneLine: Bool)
    case password
    /// A button, a list or a page, where nothing can be typed.
    case elsewhere
    /// The app does not say.
    case unknown
}
