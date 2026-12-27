import WispCore

/// The answer that is arriving. One that does things on the Mac has several replies, because Claude looks at the screen again in between.
struct Answering {
    /// Sharp pictures of what was circled. They only go with the question itself.
    let closeUps: [ScreenImage]
    /// The same for every reply, whatever is switched in the panel meanwhile, or the `claude` process would be replaced in the middle.
    let model: ClaudeModel
    let system: String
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
    let pieces: AsyncThrowingStream<String, Error>
    /// Whether nothing was read of it yet.
    var isNew = true
    var isOver = false

    init(_ pieces: AsyncThrowingStream<String, Error>) { self.pieces = pieces }

    func next() async throws -> String? {
        var iterator = pieces.makeAsyncIterator()
        return try await iterator.next()
    }
}
