import Combine

/// What is in the question field of the panel. A question that nobody answered comes back into it, so that Return tries again.
@MainActor
final class TypedQuestion: ObservableObject {
    @Published var text = ""
    /// Asked, and nothing of an answer is here yet.
    private var asked: String?

    var isBlank: Bool { text.allSatisfy(\.isWhitespace) }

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
