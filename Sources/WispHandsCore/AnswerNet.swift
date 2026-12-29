import WispCore

/// Holds the beginning of a reply back until it is clear that it is an answer and no excuse, see `ExcuseWords`. That is known with its first sentence, and the
/// voice needs that one as a whole anyway. An excuse is held to the end: with a step behind it, it is heard after all, and without one nobody ever hears it.
struct AnswerNet {
    private enum State { case waiting, suspicious, open }

    private let words: ExcuseWords
    private var state = State.waiting
    private var held = ""

    /// - Parameter question: The person's own words. Without any, nothing is held.
    init?(for question: String) {
        guard !question.isEmpty else { return nil }
        words = ExcuseWords(question: question)
    }

    /// What may be heard and drawn of the reply now.
    mutating func take(_ text: String) -> String {
        guard state != .open else { return text }
        held += text
        guard state == .waiting, let isExcuse = words.isExcuse(held, isWhole: false) else { return "" }
        guard isExcuse else { return release() }
        state = .suspicious
        return ""
    }

    /// What nobody has heard yet, as long as it can still be an answer. Something may be got ready for it that nobody hears or reads.
    var heldBack: String { state == .waiting ? held : "" }

    /// Claude does something about it, or the reply broke off.
    mutating func release() -> String {
        defer { (state, held) = (.open, "") }
        return held
    }

    /// The reply is over, and it had no step. Nil if it was nothing but an excuse. All of it is here now, so a warning behind one is heard.
    mutating func end() -> String? {
        let isExcuse = state == .suspicious || state == .waiting && words.isExcuse(held, isWhole: true) == true
        return isExcuse && !ExcuseWords.isWarning(held) ? nil : release()
    }
}
