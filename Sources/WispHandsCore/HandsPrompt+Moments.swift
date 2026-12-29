/// What Claude is told about acting when only some turns need it. What every question needs is in HandsPrompt.swift, and there is hardly room left there.
extension HandsPrompt {
    /// Goes right before the person's words in the first turn, and right behind how the steps went in all others. Nil for a turn that needs nothing. It only
    /// depends on the turn, or an early question would not be the same as the real one.
    static func moments(of turn: HandsTurn) -> String? {
        let lines = turn.mayReflex ? [ReflexPrompt.text(), ReflexPrompt.minimalThinking] : []
        return lines.isEmpty ? nil : lines.joined(separator: "\n\n")
    }
}
