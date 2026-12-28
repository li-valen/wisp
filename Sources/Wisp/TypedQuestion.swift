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
    /// What the person was writing when a question from the list took its place, the last one at the end.
    @Published private(set) var aside: [String] = []
    /// The last one from the list, and what was in the field right after the last question was asked. Neither has to be kept.
    private var (picked, left) = ("", "")
    /// Whether the one that was asked last came from the list. Then the pointer is where the list was, and points at nothing.
    private(set) var isFromList = false
    private var isPicked = false

    var isBlank: Bool { text.allSatisfy(\.isWhitespace) }

    /// Whether something is in it that was changed a moment ago.
    var isBeingTyped: Bool { !isBlank && changedAt.duration(to: .now) < Self.pause }

    /// Puts the cursor there, or as soon as something can be typed in it.
    func callCursor() { calls += 1 }

    /// Empties the field for the next question. Nil when there is nothing in it.
    func take() -> String? {
        guard !isBlank else { return nil }
        (asked, left, isFromList, isPicked) = (text, aside.last ?? "", isPicked && text == picked, false)
        aside = aside.dropLast()
        place(left)
        return asked
    }

    /// A question from the list goes into the field. What the person was writing there comes back once this one was asked, or before.
    func put(_ question: String) {
        makeRoom(for: question)
        (picked, isPicked) = (question, true)
    }

    private func makeRoom(for question: String) {
        if !isBlank, text != picked, text != question { aside += [text] }
        place(question)
    }

    func takeBack() {
        guard let last = aside.last else { return }
        aside = aside.dropLast()
        place(last)
    }

    /// Nobody is typing this, so no task waits for it.
    private func place(_ words: String) {
        text = words
        changedAt = .now - Self.pause
    }

    /// There is an answer, or the person has moved on.
    func answered() { (asked, isFromList) = (nil, false) }

    /// Whatever was typed meanwhile is left alone.
    func failed() {
        if let asked, isBlank || text == left { makeRoom(for: asked) }
        asked = nil
    }
}
