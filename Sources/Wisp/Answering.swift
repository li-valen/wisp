import WispCore

/// The answer that is arriving. One that does things on the Mac has several replies, because Claude looks at the screen again in between.
struct Answering {
    /// Sharp pictures of what was circled, and what an app has covered that came forward early. They only go with the question itself.
    let closeUps: [ScreenImage]
    /// The same for every reply, whatever is switched in the panel meanwhile, or the `claude` process would be replaced in the middle.
    var model: ClaudeModel
    let system: String
    /// What Claude has written already, if it was asked before the keys went up.
    var early: EarlyReply?
    /// The rest waits until the person asks for it, see `Tutor`.
    var isHoldingBack = false
    /// All words of the replies that are over.
    private(set) var words = ""
    /// Where an old point tag led.
    private(set) var target: PointTarget?

    /// With another reply that is complete.
    func ending(_ reply: String) -> Answering {
        let parsed = PointTagParser.parse(reply)
        var next = self
        next.words = [words, parsed.spoken].filter { !$0.isEmpty }.joined(separator: "\n")
        next.target = parsed.target ?? target
        return next
    }
}

/// One reply as it streams in, for the loop that carries it out.
@MainActor
final class ArrivingReply {
    private(set) var pieces: AsyncThrowingStream<String, Error>
    /// Asks the question once more. Only for a reply that was begun early.
    private var askAgain: (() async throws -> AsyncThrowingStream<String, Error>)?
    /// What was asked, until something was read of the answer.
    var question: ScreenQuestion?
    /// Whether nothing was read of it yet.
    var isNew = true { didSet { if !isNew { question = nil } } }
    var isOver = false

    init(_ pieces: AsyncThrowingStream<String, Error>, askAgain: (() async throws -> AsyncThrowingStream<String, Error>)? = nil) {
        (self.pieces, self.askAgain) = (pieces, askAgain)
    }

    /// Whether the question was asked anew after its connection had failed, once and only before the first word.
    func beginsAnew() async throws -> Bool {
        guard isNew, let askAgain else { return false }
        self.askAgain = nil
        pieces = try await askAgain()
        return true
    }

    /// Another model answers in its place.
    func goOn(with pieces: AsyncThrowingStream<String, Error>, for question: ScreenQuestion) {
        (self.pieces, self.question) = (pieces, question)
    }

    func next() async throws -> String? {
        var iterator = pieces.makeAsyncIterator()
        return try await iterator.next()
    }
}
