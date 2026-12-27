import WispCore

/// What Claude is told in front of a question about hints. It is not part of the system prompt, because a change there would
/// replace the `claude` process that is kept warm. Both parts together have at most 120 words.
enum TutorNote {
    /// With tutor mode on. `@hold` is explained here and nowhere else.
    private static let mode = """
    Tutor mode is on. It replaces the rule to hint before you answer. For a problem to solve (exercise, proof, calculation, their \
    failing code), write all the help now, in 2 to 4 parts with a line that holds only @hold between them: first one question or nudge \
    about where to look, without naming the deciding idea; then that idea; then the next step, carried out; then the rest. \
    They hear a part only when they ask. Don't mention parts. Later parts add to the same board and mark no screen. Answer other \
    questions, and requests for the answer, as usual.
    """

    /// `ladder` is what was held back of the last answer. Nil when there is nothing to say.
    static func text(isOn: Bool, before ladder: HintLadder?) -> String? {
        let parts = [isOn ? mode : nil, ladder.flatMap(unheard)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    /// Claude remembers all that it wrote, so it has to know where the person is.
    private static func unheard(_ ladder: HintLadder) -> String? {
        guard ladder.hasUnheard else { return nil }
        return """
        They heard only \(ladder.heard) \(ladder.heard == 1 ? "part" : "parts") of your last answer and have not seen the rest. If this is \
        an attempt, judge it first, then nudge at its first wrong point.
        """
    }
}
