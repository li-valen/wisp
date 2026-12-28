/// What else is known about the thing that a step touches.
struct ActionExtras: Equatable, Sendable {
    /// The bundle id of the process that shows it, if that is not the app of the step.
    var host: String?
    var isInAppleMenu = false
    /// Whether the person has let Wisp sign in this window already. A document can have ten places for it.
    var hasSigned = false
    /// Whether the very same button or key has sent something here before, and nothing was typed since.
    var hasSent = false
    /// The files that this task has downloaded in a terminal, by name, with the line that did it.
    var downloads: [String: String] = [:]
}

/// What the person has said yes to in one task.
struct GivenYes: Equatable {
    private var changes: Set<MacChange> = []
    private var sent: [ActionContext] = []
    private var signed: [FrontApp] = []
    private var downloads: [String: String] = [:]

    func given(for concern: Concern, in context: ActionContext) -> GivenYes {
        var next = self
        switch concern {
        case let .change(change): next.changes.insert(change)
        case .risk(.send): next.sent.append(context)
        case .risk(.submit) where RiskJudge.signs(RiskText(context.name).withoutHarmless(), in: context): next.signed += [context.app].compactMap { $0 }
        case .risk: break
        }
        return next
    }

    /// A step is about to be done.
    /// - Parameter typed: What stands on the line of a terminal before it.
    func doing(_ command: HandCommand, in context: ActionContext, typed: String) -> GivenYes {
        var next = self
        if command.pressesReturn, RiskJudge.isTerminal(context) {
            next.downloads = RiskJudge.commands(of: command, in: context, typed: typed).reduce(downloads) { $0.adding(downloadsOf: $1.line) }
        }
        return next
    }

    /// - Parameter hasTyped: Whether there is something new to send.
    func adding(to context: ActionContext, hasTyped: Bool) -> ActionContext {
        guard !sent.isEmpty || !signed.isEmpty || !downloads.isEmpty else { return context }
        var next = context
        next.extras.downloads = downloads
        next.extras.hasSigned = context.app.map { app in signed.contains { $0.showsSame(as: app) } } ?? false
        next.extras.hasSent = !hasTyped && sent.contains { $0.isSamePlace(as: context) && $0.showsSame(as: context) }
        return next
    }

    /// The first of these that nobody has asked for or said yes to. `thing` is what it is about: a command, or the name of a switch.
    func missing(_ found: [MacChange], asked: AskedChanges, for thing: () -> String) -> MacChange? {
        found.first { !changes.contains($0) && !asked.includes($0, for: thing()) }
    }
}

extension HandsSettings {
    /// For what the person does themselves, with "click" or "press Return".
    static func ownDoing(asksBeforeRisky: Bool) -> HandsSettings {
        var settings = HandsSettings(askBeforeRisky: asksBeforeRisky)
        settings.asked = .everything
        return settings
    }
}
