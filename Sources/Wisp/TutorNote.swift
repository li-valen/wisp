import WispCore

/// What Claude is told in front of a question about hints. It is not part of the system prompt, because a change there would
/// replace the `claude` process that is kept warm. Both parts together have at most 120 words.
enum TutorNote {
    /// With tutor mode on. `@hold` is explained here and nowhere else.
    private static let mode = """
    Tutor mode is on. It replaces the rule to hint before you answer. For a problem to solve (exercise, proof, calculation, their \
    failing code), write all help now in 2 to 4 parts, with a line of only @hold between them: one question or nudge about where \
    to look, without naming the deciding idea; that idea; the next step, carried out; the rest. They hear each part on request, so \
    don't mention parts. Later parts add to the same board and mark no screen. Answer everything else, and requests for the \
    answer, as usual.
    """
    /// The question can just as well be about something else.
    private static let attempt = "If this is an attempt at that problem, judge it first and nudge at its first wrong point."

    /// - Parameters:
    ///   - isOn: Whether hints are wanted for this question.
    ///   - ladder: What was held back of the last answer.
    /// - Returns: Nil when there is nothing to say.
    static func text(isOn: Bool, before ladder: HintLadder?) -> String? {
        let unheard = ladder.flatMap(unheard).map { isOn ? "\($0) \(attempt)" : $0 }
        let parts = [isOn ? mode : nil, unheard].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    /// Claude remembers all that it wrote, so it has to know where the person is.
    private static func unheard(_ ladder: HintLadder) -> String? {
        guard ladder.hasUnheard else { return nil }
        return "They heard \(ladder.heard) \(ladder.heard == 1 ? "part" : "parts") of your last answer and have not seen the rest."
    }
}
