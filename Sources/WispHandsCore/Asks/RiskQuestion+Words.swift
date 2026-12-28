/// What else there is to say in a question before a step.
public struct RiskNote: Equatable, Sendable {
    /// What the step would change about the Mac itself, if that is why Wisp asks.
    public var change: MacChange?
    /// Whether the same was sent already.
    public var isAgain = false
    public var isSigning = false
    /// Whether it only leads to spending money.
    public var mayCost = false
    /// The command that Return would run in a terminal. Only shown: neither Claude nor the list of questions gets it.
    public var command = ""

    public init(change: MacChange? = nil, isAgain: Bool = false, isSigning: Bool = false, mayCost: Bool = false, command: String = "") {
        (self.change, self.isAgain, self.isSigning, self.mayCost, self.command) = (change, isAgain, isSigning, mayCost, command)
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
        note.mayCost = risk == .pay && PriceTag(endOf: aim.context.name) == nil && RiskJudge.mayCost(label, in: aim.context)
        // Ten documents can wait to be signed.
        if note.isSigning { window = Self.short(aim.context.app?.window ?? "") }
        if RiskJudge.isTerminal(aim.context) { note.command = Self.cut(RiskJudge.riskyCommands(of: command, in: aim.context, typed: typed)) }
    }

    /// Long ones lose their middle: the address begins with whose it is, and the end says what becomes of it.
    private static func cut(_ line: String) -> String {
        let line = ElementListText.oneLine(line, limit: 2_000).filter { !"“”".contains($0) }
        guard line.count > longestCommand else { return line }
        return line.prefix(longestCommand * 2 / 3) + "…" + line.suffix(longestCommand / 3)
    }

    private static let longestCommand = 160

    // MARK: - In words

    /// The question without the command, for whoever shows that beside it. `text` has all of it in one sentence.
    public var words: String {
        guard !note.command.isEmpty, let ending else { return text }
        return "This command\(app.isEmpty ? "" : " in \(app)") \(ending). Go ahead?"
    }

    /// What the step is called, and where it is.
    var what: String {
        if !note.command.isEmpty { return "“\(note.command)”" + (app.isEmpty ? "" : " in \(app)") }
        if note.change?.isAboutTheWholeMac == true { return "“\(name)”" }
        return "“\(name)”" + (app.isEmpty ? "" : " in \(app)") + (window.isEmpty ? "" : " (\(window))")
    }

    /// What it does, if there is more to say than for every step of its kind.
    var ending: String? {
        if let change = note.change { return "\(change.words), and you didn't ask for that" }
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
        isTerminal(context) ? riskyCommands(of: command, in: context, typed: typed) : context.name
    }

    /// The commands that make the step worth a question. One yes is for all of them, so all of them are named.
    static func riskyCommands(of command: HandCommand, in context: ActionContext, typed: String) -> String {
        let isRisky = { (line: String) in ShellLine.deletesForGood(line) || !ShellCommands.changes(of: line).isEmpty }
        let entered = (command.isTyping ? enteredLines(of: command, typed: typed) : [typed]).filter(isRisky)
        return (entered.isEmpty ? [context.line].compactMap { $0 }.filter(isRisky) : entered).joined(separator: "; ")
    }
}
