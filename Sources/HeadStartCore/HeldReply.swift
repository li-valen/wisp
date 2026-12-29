/// Keeps an early reply to itself until it is known to be the right one. Nothing downstream, not the voice, the canvas or the
/// hands, can act on a reply it has never seen, so holding it here holds all of them.
@MainActor
package final class HeldReply<Request> {
    /// What was asked. Nil until it goes out.
    var request: Request?

    package enum News {
        case text(String)
        /// Nil when the reply is complete.
        case end((any Error)?)
    }

    private enum State {
        case held([News])
        case released((News) -> Void)
        case discarded
    }

    private var state = State.held([])
    private var counted: TokenCount?
    private var length = 0

    /// Why it broke off, as long as nobody has it.
    var failure: (any Error)? {
        guard case .held(let news) = state, case .end(let error)? = news.last else { return nil }
        return error
    }

    /// What the reply has cost so far, as far as that is known.
    func spent(estimatedInput: Int) -> TokenCount {
        let written = TokenEstimate.text(String(repeating: "x", count: length))
        return TokenCount(input: counted?.input ?? estimatedInput, output: max(counted?.output ?? 0, written))
    }

    func hear(_ news: ReplyNews) {
        switch news {
        case .tokens(let count): counted = count
        case .text(let text):
            length += text.count
            deliver(.text(text))
        }
    }

    func end(_ error: (any Error)?) { deliver(.end(error)) }

    /// Hands over everything that has come, and from now on everything as it comes.
    package func release(to listener: @escaping (News) -> Void) {
        guard case .held(let news) = state else { return }
        state = .released(listener)
        news.forEach(listener)
    }

    /// Forgets the reply. What still comes is ignored.
    func discard() { state = .discarded }

    private func deliver(_ news: News) {
        switch state {
        case .held(let earlier): state = .held(earlier + [news])
        case .released(let listener): listener(news)
        case .discarded: break
        }
    }
}

/// An early request that is under way.
@MainActor
package struct RunningGuess<Work: HeadStartWork> {
    let number: Int
    /// The words as they were sent. The final ones may have other punctuation.
    package let words: String
    package let look: Work.Look
    let lookNumber: Int
    package let reply: HeldReply<Work.Request>
    let task: Task<Void, Never>

    /// Whether its question is still being put together. That can take a moment, because it waits for the list of controls.
    var isUnsent: Bool { reply.request == nil && reply.failure == nil }

    /// Hands the reply over. Nil if nothing was asked, which cannot happen to a right one.
    func answer() -> EarlyAnswer<Work>? {
        reply.request.map { EarlyAnswer(words: words, look: look, request: $0, pieces: pieces(), stop: { [task] in task.cancel() }) }
    }

    /// The request ends when nobody reads the stream any more.
    private func pieces() -> AsyncThrowingStream<String, Error> {
        let (stream, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        continuation.onTermination = { [task] _ in task.cancel() }
        reply.release { news in
            switch news {
            case .text(let text): continuation.yield(text)
            case .end(let error): continuation.finish(throwing: error)
            }
        }
        return stream
    }
}

package enum Settled<Work: HeadStartWork> {
    case early(RunningGuess<Work>)
    case fresh(Work.Look)
}

/// What to answer the question with.
public enum HeadStartAnswer<Work: HeadStartWork>: Sendable {
    /// The guess was right. The reply is under way or already there.
    case early(EarlyAnswer<Work>)
    /// Ask now, with this look.
    case fresh(Work.Look)
}

public struct EarlyAnswer<Work: HeadStartWork>: Sendable {
    /// What Claude was asked. Use this in the history, and not the final transcript.
    public let words: String
    /// What Claude saw. Places in the reply are places in these pictures.
    public let look: Work.Look
    /// The question just as it went out.
    public let request: Work.Request
    /// The reply so far at once, then the rest as it comes. Ends with the error if the connection fails. As with every
    /// `AsyncThrowingStream`, it ends quietly when the task that reads it is cancelled.
    public let pieces: AsyncThrowingStream<String, Error>
    /// Ends the request, for a reader who has seen enough. A cancelled reader, or none at all, ends it as well.
    public let stop: @Sendable () -> Void
}
