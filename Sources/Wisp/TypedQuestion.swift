import Combine

/// What is in the question field of the panel. A question that nobody answered comes back into it, so that Return tries again.
@MainActor
final class TypedQuestion: ObservableObject {
    /// Between two words. After that somebody has stopped for a moment.
    static let pause: Duration = .seconds(1)
    /// So long a task waits for somebody who goes on typing.
    static let longestWait: Duration = .seconds(10)
    static let pollTime: Duration = .milliseconds(100)

    @Published var text = "" {
        didSet { changedAt = .now }
    }
    /// How often the cursor was called into the field.
    @Published private(set) var calls = 0
    private var changedAt = ContinuousClock.now
    /// Asked, and nothing of an answer is here yet.
    private var asked: String?

    var isBlank: Bool { text.allSatisfy(\.isWhitespace) }

    /// Whether something is in it that was changed a moment ago.
    var isBeingTyped: Bool { !isBlank && changedAt.duration(to: .now) < Self.pause }

    /// Puts the cursor there, or as soon as something can be typed in it.
    func callCursor() { calls += 1 }

    /// Empties the field for the next question. Nil when there is nothing in it.
    func take() -> String? {
        guard !isBlank else { return nil }
        (asked, text) = (text, "")
        return asked
    }

    /// There is an answer, or the person has moved on.
    func answered() { asked = nil }

    /// Whatever was typed meanwhile is left alone.
    func failed() {
        if let asked, isBlank { text = asked }
        asked = nil
    }
}
