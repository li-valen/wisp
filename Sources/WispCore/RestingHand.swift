/// A click on Wisp's slip leaves the hand on the mouse, and moving the mouse is how the user stops a task. So the first step
/// waits until the hand has come to rest. Claude needs longer than that to answer, so it mostly costs nothing.
public enum RestingHand {
    public static let quiet: Duration = .milliseconds(250)
    /// Somebody who keeps moving the mouse stops the task then, as always.
    public static let longestWait: Duration = .milliseconds(1500)

    /// - Parameter still: How long the pointer has not moved.
    public static func wait<Time: Clock>(on clock: Time, still: @Sendable () -> Duration) async throws where Time.Duration == Duration {
        let end = clock.now.advanced(by: longestWait)
        while true {
            let (missing, left) = (quiet - still(), clock.now.duration(to: end))
            guard missing > .zero, left > .zero else { return }
            try await clock.sleep(for: min(missing, left))
        }
    }

    /// Hands a reply on as it arrives, but waits once before the first line that acts. What comes before it is heard at once.
    /// - Parameter mark: What a line that acts starts with.
    public static func hold(
        _ reply: AsyncThrowingStream<String, Error>, before mark: String, until isReady: @escaping @Sendable () async throws -> Void
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let reading = Task {
                do {
                    var gate = Gate(mark: mark)
                    for try await piece in reply {
                        let (words, step) = gate.split(piece)
                        if !words.isEmpty { continuation.yield(words) }
                        guard let step else { continue }
                        try await isReady()
                        continuation.yield(step)
                    }
                    if !gate.held.isEmpty { continuation.yield(gate.held) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }

    /// Finds the first line that acts in a text that arrives in pieces.
    private struct Gate {
        let mark: String
        /// The end of the text so far, if it could still become the mark.
        var held = ""
        var isOpen = false

        /// The text to hand on at once, and what has to wait: everything from the mark on.
        mutating func split(_ piece: String) -> (words: String, step: String?) {
            guard !isOpen else { return (piece, nil) }
            let text = held + piece
            held = ""
            if let start = text.firstRange(of: mark)?.lowerBound {
                isOpen = true
                return (String(text[..<start]), String(text[start...]))
            }
            held = (1..<mark.count).reversed().map { String(mark.prefix($0)) }.first(where: text.hasSuffix) ?? ""
            return (String(text.dropLast(held.count)), nil)
        }
    }
}
