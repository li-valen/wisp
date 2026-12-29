import WispCore

/// Where a guide meets the questions: its own sentences, and what Claude has to know.
extension AppState {
    /// "Next", "one step back", "I'm stuck", while a guide goes on.
    func guideAnswer(to sentence: Sentence) -> OwnAnswer? { nil }

    /// How to write a guide, for a question that can be one, or which one goes on. Changes nothing, or the early question is never the same.
    func guideNote(for question: String) -> String? { nil }
}
