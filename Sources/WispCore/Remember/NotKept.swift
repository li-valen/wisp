/// Why nothing came of a sentence that asks to remember or forget something. Claude gets it then, and has to know, or it says "okay, I'll
/// remember that".
public enum NotKept: Equatable, Sendable {
    /// It asks for something else as well, or says it in other words than Wisp knows.
    case saidOtherwise
    /// It is about the voice, or about asking before a risky step.
    case setting
    /// It belongs to the exercise or the moment.
    case onlyForNow
    /// "Remember to buy milk."
    case reminder
    /// Nothing on the list is what they want to be forgotten.
    case notOnList
}

public extension Remembered {
    /// The note for Claude. Whoever did just what the advice in it says must not get the same advice again.
    func note(about reason: NotKept) -> String {
        switch reason {
        case .saidOtherwise: """
            \(Self.nothingKept) If this only matters for the moment, just go by it. If they want it for good, tell them in a few words to say only that, \
            as a sentence of its own that begins with "remember that".
            """
        case .setting: """
            \(Self.nothingKept) Wisp's voice, how fast it speaks, its sounds and whether it asks before a risky step are set in Wisp's panel, and how loud it is \
            on the Mac. You can change none of it. Say so in a few words and promise nothing.
            """
        case .onlyForNow: "\(Self.nothingKept) It is something for now. Go by it as long as it is in this conversation, and don't tell them how to have it kept."
        case .reminder: """
            \(Self.nothingKept) Wisp can't remind them of anything later either, so don't promise it. If it is something for you to do now, do it.
            """
        case .notOnList: """
            A note from Wisp: nothing was taken off the list of what they asked you to remember, because nothing on it fits for certain, so don't say that it was.\
            \(stillCounting) They can see the list by asking "what do you know about me", and cross things off there.
            """
        }
    }

    private static let nothingKept = "A note from Wisp: nothing was kept for good just now, so don't say that it was."

    /// "Stop answering in English" while the list says "Answer in French".
    private var stillCounting: String {
        let wishes = facts.map(Place.fact).filter { SaidBack($0.said)?.isWish ?? false }
        return wishes.isEmpty ? "" : " This still counts for every question: " + wishes.map { "\"\($0.text)\"" }.joined(separator: ", ") + "."
    }
}
