import WispCore

/// What Claude is told about acting when only some turns need it. What every question needs is in HandsPrompt.swift, and there is hardly room left there.
extension HandsPrompt {
    /// Goes right before the person's words in the first turn, and right behind how the steps went in all others. Nil for a turn that needs nothing. It only
    /// depends on the turn, or an early question would not be the same as the real one.
    static func moments(of turn: HandsTurn) -> String? {
        let lines = [reflex(for: turn), words(for: turn.said)].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n\n")
    }

    private static func reflex(for turn: HandsTurn) -> String? {
        guard turn.mayReflex || turn.solving != nil else { return nil }
        // A plain wish brings these words along by itself, right behind this.
        let isTold = turn.number <= 1 && turn.request.contains(HasteNote.minimalThinking)
        return ((turn.mayReflex ? [ReflexPrompt.text()] : []) + [turn.solving.map { SolverPrompt.text($0) }].compactMap { $0 } + (isTold ? [] : [HasteNote.minimalThinking])).joined(separator: "\n\n")
    }

    // MARK: - What they say in the middle of it

    private static func words(for said: [TheirWords]) -> String? {
        guard !said.isEmpty else { return nil }
        let words = said.map { ["They have just said: \"\($0.text)\"", $0.note].compactMap { $0 }.joined(separator: "\n") }
        return (words + [meanwhile] + (said.contains { !$0.pictures.isEmpty } ? [ofTheirScreen] : [])).joined(separator: "\n")
    }

    static let meanwhile = """
    If it changes this task, go by it, and put right what is already done the old way. If it is something new, finish first and then do it. If it is a \
    question, answer it in one short sentence, and go on in the same reply. A reply without a step would end the task.
    """

    private static let ofTheirScreen = "The last picture is their own screen as they said it. It is only there for what they mean: no step goes there."
}
