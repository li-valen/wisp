import WispCore

/// What Claude is told about acting when only some turns need it. What every question needs is in HandsPrompt.swift, and there is hardly room left there.
extension HandsPrompt {
    /// Goes right before the person's words in the first turn, and right behind how the steps went in all others. Nil for a turn that needs nothing. It only
    /// depends on the turn, or an early question would not be the same as the real one.
    static func moments(of turn: HandsTurn) -> String? {
        guard turn.mayReflex else { return nil }
        // A plain wish brings these words along by itself, right behind this.
        let isTold = turn.number <= 1 && turn.request.contains(HasteNote.minimalThinking)
        return ([ReflexPrompt.text()] + (isTold ? [] : [HasteNote.minimalThinking])).joined(separator: "\n\n")
    }
}
