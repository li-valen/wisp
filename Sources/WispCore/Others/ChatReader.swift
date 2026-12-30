/// Reads one whole reply line by line, and knows when it is over and whether anything came of it. Has no connection of its own.
public struct ChatReader: Sendable {
    public struct Heard: Equatable, Sendable {
        /// What there is to hand out now, also in front of a failure.
        public var words = ""
        public var tokens: TokenNews?
        public var failure: OtherError.Reason?
    }

    /// Several times what Claude may write, in letters. A small model can go round in circles for ever.
    static let longestAnswer = 120_000

    /// All of the words are here. Only counts may still come.
    public private(set) var isOver = false
    /// The server has said that nothing follows.
    public private(set) var isDone = false
    private var tidy: AnswerTidy
    private var hasWords = false
    private var length = 0

    public init(tidy: AnswerTidy) { self.tidy = tidy }

    public mutating func read(line: String) -> Heard {
        let news = ChatStreamParser.read(line: line)
        isDone = isDone || news.isDone
        // An error behind a whole answer takes nothing away from it.
        guard !isOver else { return Heard(tokens: news.tokens) }
        length += news.text?.count ?? 0
        let words = news.text.map { tidy.feed($0) } ?? ""
        note(words)
        switch length > Self.longestAnswer ? .failed(.cutOff) : news.ending ?? (isDone ? .whole : nil) {
        case nil: return Heard(words: words, tokens: news.tokens)
        case .whole?: return ending(after: words, news.tokens, failure: nil)
        case let .failed(reason)?: return ending(after: words, news.tokens, failure: reason)
        }
    }

    /// The connection has closed. That is a failure unless the reply was over.
    public mutating func close(after lastLine: String) -> Heard {
        let last = lastLine.isEmpty ? Heard() : read(line: lastLine)
        return isOver ? last : ending(after: last.words, last.tokens, failure: .lost("The connection closed."))
    }

    private mutating func ending(after words: String, _ tokens: TokenNews?, failure: OtherError.Reason?) -> Heard {
        isOver = true
        let rest = tidy.finish()
        note(rest)
        return Heard(words: words + rest, tokens: tokens, failure: failure ?? (hasWords ? nil : .emptyReply))
    }

    private mutating func note(_ words: String) { hasWords = hasWords || words.contains { !$0.isWhitespace } }
}
