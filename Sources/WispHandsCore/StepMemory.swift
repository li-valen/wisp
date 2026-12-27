/// What `RiskJudge` has to know of the steps before, for one task. What was typed is never logged.
struct StepMemory {
    /// What this task typed since the last Return.
    private(set) var typed = ""
    /// Whether the line of a terminal may hold more than that: an earlier command, a paste, or what Tab has added.
    private var mayHoldMore = false
    /// Whether the step has typed a personal detail. The app may need a moment to show it.
    private var hasFilledIn = false
    /// The apps with a form in which this task has seen or typed personal details. The last page of a form shows none of them any more.
    private var filledIn: Set<String> = []
    /// The apps in which this task has typed something that was not sent yet.
    private var typedIn: Set<String> = []

    mutating func stepBegins() { hasFilledIn = false }

    /// Claude gets this list.
    mutating func saw(_ list: ElementList) {
        if list.hasPersonalDetails, let app = list.app { filledIn.insert(app.bundleID) }
    }

    /// What is about to be touched, with what is known from before.
    mutating func adding(to context: ActionContext) -> ActionContext {
        let app = context.app?.bundleID ?? ""
        if context.hasPersonalDetails {
            hasFilledIn = true
            filledIn.insert(app)
        }
        var next = context.after(fillingIn: hasFilledIn, onAnEarlierPage: filledIn.contains(app), typing: typedIn.contains(app))
        // What Wisp typed is known better than it can be read. Somebody else's line counts if it can be read, and has to if it may be there.
        if !mayHoldMore { next.line = typed.isEmpty ? next.line ?? "" : "" }
        return next
    }

    mutating func willDo(_ command: HandCommand, in context: ActionContext) {
        typed += command.typedText
        if command.typesWords, !RiskJudge.isSearch(context) { typedIn.insert(context.app?.bundleID ?? "") }
    }

    mutating func hasDone(_ command: HandCommand) {
        if command.pressesReturn {
            typed = command.typedAfterReturn
            mayHoldMore = typed.contains("\t")
        } else if command.fillsInUnknown {
            mayHoldMore = true
        }
    }

    /// The person said yes to this, and it was carried out. What comes after is something new.
    mutating func allowed(_ risk: Risk, in context: ActionContext) {
        let app = context.app?.bundleID ?? ""
        switch risk {
        case .submit, .pay: filledIn.remove(app)
        case .send: typedIn.remove(app)
        case .delete: break
        }
    }
}
