/// Cuts a step where Wisp has to look again before it goes on. Return does one thing in a text area and another on a Send
/// button, and Tab leads from the one to the other. So what a Return sets off is only known right before it is pressed.
///
/// Long texts are not slowed down: once a Return or Tab has left everything as it was, the rest goes in one piece.
struct StepParts {
    private var last: ActionContext?
    /// Whether the part before had a Return, or something else that may press a button, or a Tab in it.
    private var hadReturn = false
    private var hadTab = false

    /// `context` is what has the focus now, before this part.
    mutating func next(of step: HandStep, in context: ActionContext) -> (now: HandStep, rest: HandStep?) {
        let hasStayed = last?.isSamePlace(as: context) == true
        let (now, rest) = cut(step, in: context, hasStayed: hasStayed)
        last = context
        hadReturn = now.command.pressesReturn || now.command.mayPress
        hadTab = now.command.typedText.contains("\t")
        return (now, rest)
    }

    private func cut(_ step: HandStep, in context: ActionContext, hasStayed: Bool) -> (HandStep, HandStep?) {
        switch step.command.meaning(in: context) {
        case let .key(chord, times) where times > 1 && chord.mayPress && !(hasStayed && hadReturn):
            return (HandStep(.key(chord), risk: step.risk), HandStep(.key(chord, times: times - 1)))
        case let .type(text, target):
            guard let place = place(in: text, context, hasStayed: hasStayed), place < text.endIndex else { return (step, nil) }
            let now = HandCommand.type(text: String(text[..<place]), into: target)
            // Claude's mark is about the Return, so the question comes when the user can see what it is about.
            let isMarkedNow = now.pressesReturn
            return (
                HandStep(now, risk: isMarkedNow ? step.risk : nil),
                HandStep(.type(text: String(text[place...])), risk: isMarkedNow ? nil : step.risk)
            )
        default:
            return (step, nil)
        }
    }

    /// Where the text has to be cut. Nil when it can go in one piece.
    private func place(in text: String, _ context: ActionContext, hasStayed: Bool) -> String.Index? {
        guard let enter = text.firstIndex(where: \.isNewline) else { return nil }
        switch RiskJudge.returnKey(in: context) {
        case .runsTheLine:
            // Only the terminal knows what Tab has added.
            return firstReturnAfterTab(in: text)
        case .harmless:
            if hasStayed, hadTab { return nil }
            return firstReturnAfterTab(in: text)
        case .movesOn:
            // It leads on to the message, where the next one sends. That can take a moment, so staying here proves nothing.
            return enter == text.startIndex ? text.index(after: enter) : enter
        case .unclear:
            if hasStayed, hadReturn { return nil }
            return enter == text.startIndex ? text.index(after: enter) : enter
        }
    }

    private func firstReturnAfterTab(in text: String) -> String.Index? {
        text.firstIndex(of: "\t").flatMap { text[$0...].firstIndex(where: \.isNewline) }
    }
}

private extension HandCommand {
    var mayPress: Bool {
        if case let .key(chord, _) = self { return chord.mayPress }
        return false
    }
}
