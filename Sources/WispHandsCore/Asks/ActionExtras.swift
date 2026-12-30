/// What else is known about the thing that a step touches.
struct ActionExtras: Equatable, Sendable {
    /// The bundle id of the process that shows it, if that is not the app of the step.
    var host: String?
    var isInAppleMenu = false
    /// Whether the person has let Wisp sign this document already. It can have ten places for it.
    var hasSigned = false
    /// Whether the very same button or key has sent something here before, and nothing new can have come since.
    var hasSent = false
    /// The files that this task has downloaded in a terminal, by name, with the line that did it.
    var downloads: [String: String] = [:]
    /// What the shortcut of the step stands for in the menus of an app that is not in front.
    var shortcut: ShortcutItem?
}

/// What the person has said yes to in one task, and how long that holds.
struct GivenYes: Equatable {
    private struct Signature: Equatable {
        let app: FrontApp
        /// Whether something was pressed since that may have led to another document.
        var hasMovedOn = false
    }

    private var changes: Set<MacChange> = []
    private var sent: [ActionContext] = []
    private var signed: [Signature] = []
    private var downloads: [String: String] = [:]

    func given(for concern: Concern, in context: ActionContext) -> GivenYes {
        var next = self
        switch concern {
        case let .change(change): next.changes.insert(change)
        case .risk(.send): next.sent.append(context)
        // The yes for the last button of a document is good for nothing more.
        case .risk(.submit) where RiskJudge.signs(RiskText(context.name).withoutHarmless(), in: context) && !RiskJudge.finishes(context):
            next.signed += context.app.map { [Signature(app: $0)] } ?? []
        case .risk: break
        }
        return next
    }

    /// A step is about to be done. Afterwards there may be another document to sign, or something new to send.
    /// - Parameter typed: What stands on the line of a terminal before it.
    func doing(_ command: HandCommand, in context: ActionContext, typed: String) -> GivenYes {
        guard !command.onlyLooks else { return self }
        var next = self
        if command.presses {
            if RiskJudge.finishes(context) { next.signed = [] }
            let isPlace = RiskJudge.signs(RiskText(context.name).withoutHarmless(), in: context) || RiskJudge.goesOnSigning(context)
            next.signed = next.signed.map { Signature(app: $0.app, hasMovedOn: $0.hasMovedOn || !isPlace) }
        } else if !command.isTyping {
            next.signed = next.signed.map { Signature(app: $0.app, hasMovedOn: true) }
        }
        next.sent = command.repeats(in: context) ? sent.filter { $0.isSamePlace(as: context) } : []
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
        next.extras.hasSigned = signed.contains { isSameDocument($0, context) }
        next.extras.hasSent = !hasTyped && sent.contains { $0.isSamePlace(as: context) && $0.showsSame(as: context) }
        return next
    }

    /// By the whole title, digits as well: "Lease 2026" and "Lease 2027" are two. Without a title nobody knows. If it names only the service, it is the
    /// same as long as nothing else was pressed, and "Sign" alone may stand in a list of documents: "Sign here" does not.
    private func isSameDocument(_ signature: Signature, _ context: ActionContext) -> Bool {
        guard let app = context.app, app.isSame(as: signature.app), app.window == signature.app.window, !app.window.allSatisfy(\.isWhitespace) else { return false }
        return !RiskJudge.isOnlyTheService(app.window) || !signature.hasMovedOn && !RiskJudge.isPlainSign(context)
    }

    /// The first of these that nobody has asked for or said yes to. `thing` is what it is about: a command, or the name of a switch.
    func missing(_ found: [MacChange], asked: AskedChanges, for thing: () -> String) -> MacChange? {
        found.first { !changes.contains($0) && !asked.includes($0, for: thing()) }
    }
}

extension HandCommand {
    /// Whether everything is as it was afterwards.
    var onlyLooks: Bool {
        switch self {
        case .scroll, .wait, .done: return true
        case let .key(chord, _): return [.named(.escape), .named(.tab), .named(.pageUp), .named(.pageDown)].contains(chord.key)
        case .click, .type, .open, .drag, .menu, .focus: return false
        }
    }

    /// Whether it does no more than press something, so that done twice it is the same again. Whatever else is done may put in something new: a paste, a
    /// file, a smiley, an older message.
    func repeats(in context: ActionContext) -> Bool {
        if case let .key(chord, _) = self { return chord.key == .named(.enter) || chord.mayPress && context.kind?.isText != true }
        return presses || pressesReturn && !typesWords
    }

    /// Whether it presses what it is about, and does not only put something there.
    var presses: Bool {
        switch self {
        case .click: return true
        case let .key(chord, _): return chord.mayPress
        case .type, .open, .drag, .menu, .focus, .scroll, .wait, .done: return false
        }
    }
}

extension HandsSettings {
    /// For what the person does themselves, with "click" or "press Return".
    static func ownDoing(asksBeforeRisky: Bool) -> HandsSettings {
        var settings = HandsSettings(askBeforeRisky: asksBeforeRisky)
        settings.asked = .everything
        return settings
    }

    /// Nobody at the Mac has asked for it or waits for it.
    static func forSomebodyElse(asksBeforeRisky: Bool) -> HandsSettings {
        var settings = HandsSettings(askBeforeRisky: asksBeforeRisky)
        (settings.showing, settings.mayCopy) = (.never, false)
        return settings
    }
}
