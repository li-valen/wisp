/// The questions and answers so far, oldest first. Adding one returns a new conversation.
public struct Conversation: Equatable, Sendable {
    public static let limit = 10

    public let exchanges: [Exchange]

    public init() {
        self.init(exchanges: [])
    }

    private init(exchanges: [Exchange]) {
        self.exchanges = exchanges
    }

    public func adding(_ exchange: Exchange) -> Conversation {
        Conversation(exchanges: Array((exchanges + [exchange]).suffix(Self.limit)))
    }

    /// More of the answer to the last question, told later. It takes no place of its own.
    public func continuing(_ question: String, with words: String) -> Conversation {
        guard let last = exchanges.last, last.user == question else { return adding(Exchange(user: question, assistant: words)) }
        return Conversation(exchanges: exchanges.dropLast() + [Exchange(user: question, assistant: last.assistant + " " + words)])
    }

    /// Without the last answer, which was taken back.
    public func withdrawing(_ question: String) -> Conversation {
        exchanges.last?.user == question ? Conversation(exchanges: exchanges.dropLast()) : self
    }
}

/// An answer that is still arriving. It hands out sentences to speak and remembers which ones it gave out, so an answer
/// that is interrupted can still be followed up.
public struct ReplyDraft: Sendable {
    public let question: String
    /// Everything received so far of the reply that is arriving, tag included.
    public let text: String
    private let chunker: SpeechChunker
    private let sentences: [String]
    /// How many of them belong to the replies before.
    private let earlier: Int

    public init(question: String) {
        self.init(question: question, text: "", chunker: SpeechChunker(), sentences: [], earlier: 0)
    }

    private init(question: String, text: String, chunker: SpeechChunker, sentences: [String], earlier: Int) {
        self.question = question
        self.text = text
        self.chunker = chunker
        self.sentences = sentences
        self.earlier = earlier
    }

    /// Returns the draft with the next piece added, and the sentences that are now complete.
    public func appending(_ delta: String) -> (ReplyDraft, [String]) {
        let (next, new) = chunker.appending(delta)
        return (ReplyDraft(question: question, text: text + delta, chunker: next, sentences: sentences + new, earlier: earlier), new)
    }

    /// The sentences left over once the whole answer is here.
    public func finish() -> [String] {
        chunker.finish()
    }

    /// The draft for the next reply of the same answer, and the sentences that this one still had. An answer has several when Claude does
    /// something on the Mac and looks again in between.
    public func ending() -> (ReplyDraft, [String]) {
        let rest = finish()
        return (nextReply(to: question, after: sentences + rest), rest)
    }

    /// The same when they say something in the middle of it, which is a part of the question from then on. The rest of this reply is never spoken.
    /// - Returns: `heard` is what was handed out of it.
    public func turning(to words: String) -> (next: ReplyDraft, heard: String) {
        (nextReply(to: question + "\n" + words, after: sentences), sentences.dropFirst(earlier).joined(separator: " "))
    }

    private func nextReply(to question: String, after sentences: [String]) -> ReplyDraft {
        ReplyDraft(question: question, text: "", chunker: SpeechChunker(), sentences: sentences, earlier: sentences.count)
    }

    /// What to remember if the answer stops here: only what was handed out to be spoken. Nil when that is nothing.
    public var interrupted: Exchange? {
        guard !sentences.isEmpty else { return nil }
        return Exchange(user: question, assistant: sentences.joined(separator: " "))
    }
}
