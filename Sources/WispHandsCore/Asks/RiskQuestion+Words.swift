import Foundation

/// What else there is to say in a question before a step.
public struct RiskNote: Equatable, Sendable {
    /// What the step would change about the Mac itself, if that is why Wisp asks.
    public var change: MacChange?
    /// Whether the same was sent already.
    public var isAgain = false
    public var isSigning = false
    /// Whether it only leads to spending money.
    public var mayCost = false
    /// The command that Return would run in a terminal, or several, each in a line of its own. Only shown: neither Claude nor the list of questions gets it.
    public var command = ""
    /// How many more there are than it shows.
    public var moreCommands = 0

    public init(change: MacChange? = nil, isAgain: Bool = false, isSigning: Bool = false, mayCost: Bool = false, command: String = "", moreCommands: Int = 0) {
        (self.change, self.isAgain, self.isSigning, self.mayCost, self.command, self.moreCommands) = (change, isAgain, isSigning, mayCost, command, moreCommands)
    }
}

extension RiskQuestion {
    var concern: Concern? { note.change.map(Concern.change) ?? risk.map(Concern.risk) }

    /// - Parameter typed: What stands on the line of a terminal before the step.
    init(_ concern: Concern?, command: HandCommand, aim: Aim, typed: String) {
        let risk: Risk? = if case let .risk(risk) = concern { risk } else { nil }
        self.init(risk: risk, command: command, aim: aim)
        guard let concern else { return }
        if case let .change(change) = concern { note.change = change }
        note.isAgain = risk == .send && aim.context.extras.hasSent
        let label = RiskText(aim.context.name).withoutHarmless()
        note.isSigning = risk == .submit && RiskJudge.signs(label, in: aim.context)
        note.mayCost = risk == .pay && RiskJudge.onlyMayCost(aim.context.name, in: aim.context)
        // Ten documents can wait to be signed.
        if note.isSigning { window = Self.short(aim.context.app?.window ?? "") }
        if RiskJudge.isTerminal(aim.context) {
            (note.command, note.moreCommands) = ShownCommand.text(of: RiskJudge.commands(of: command, in: aim.context, typed: typed))
        }
    }

    // MARK: - In words

    /// The question without the command, for whoever shows that beside it. `text` has all of it in one sentence.
    public var words: String {
        guard !note.command.isEmpty, let ending else { return text }
        let place = app.isEmpty ? "" : " in \(app)"
        guard note.command.contains("\n"), let verb = ending.split(separator: " ").first else { return "\(sender)This command\(place) \(ending). Go ahead?" }
        // "runs", "deletes" and all the others lose their "s".
        return "\(sender)These commands\(place) \(verb.dropLast())\(ending.dropFirst(verb.count)). Go ahead?"
    }

    /// The command can be something that the person has typed, so nobody but them gets it.
    public var withoutCommand: RiskQuestion {
        var next = self
        (next.note.command, next.note.moreCommands) = ("", 0)
        return next
    }

    /// Stands in front of everything that is asked for another program.
    var sender: String { asker.map { "For \($0): " } ?? "" }

    /// What the step is called, and where it is.
    var what: String {
        if !note.command.isEmpty {
            let more = note.moreCommands == 0 ? "" : " and \(note.moreCommands) more"
            return "“\(note.command.replacingOccurrences(of: "\n", with: "; "))”" + more + (app.isEmpty ? "" : " in \(app)")
        }
        if note.change?.isAboutTheWholeMac == true { return "“\(name)”" }
        return "“\(name)”" + (app.isEmpty ? "" : " in \(app)") + (window.isEmpty ? "" : " (\(window))")
    }

    /// What it does, if there is more to say than for every step of its kind.
    var ending: String? {
        // Whoever has asked stands in front then.
        if let change = note.change { return change.words + (asker == nil ? ", and you didn't ask for that" : "") }
        if note.isAgain { return "sends this again" }
        if note.isSigning { return "signs this for you" }
        if note.mayCost { return "can cost you money" }
        return risk == .delete && !note.command.isEmpty ? "deletes something for good" : nil
    }

    /// "I didn't ..., because you didn't answer."
    public var deed: String {
        if let change = note.change { return change.deed }
        switch risk {
        case .send: return "send it"
        case .delete: return "delete it"
        case .pay: return "pay"
        case .submit: return note.isSigning ? "sign it" : "hand it in"
        case nil: return "do it"
        }
    }
}

extension RiskJudge {
    /// What a change of the Mac is about: the command that is run, or the name of what is pressed.
    static func thing(of command: HandCommand, in context: ActionContext, typed: String) -> String {
        guard isTerminal(context) else { return context.name }
        return commands(of: command, in: context, typed: typed).filter(\.isRisky).flatMap(\.pieces).filter { $0 != ShownCommand.gap }.joined(separator: "; ")
    }
}
