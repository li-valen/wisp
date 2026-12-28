/// What a step changes about the Mac itself, by the names of things and by what stands on the line of a terminal.
extension RiskJudge {
    static func changes(by command: HandCommand, in context: ActionContext, typed: String) -> [MacChange] {
        switch command {
        case .click(_, .right) where context.kind != .item: return []
        case .click: return pressed(context)
        case let .menu(titles):
            guard RiskText(titles.first ?? "").isAny(of: appleMenu) else { return [] }
            return [SystemItems.change(named: context.kind == .item && !context.name.isEmpty ? context.name : titles.last ?? "")].compactMap { $0 }
        case .key(KeyChord(.named(.space)), _): return pressed(context)
        case let .key(chord, _) where chord.isReturn && isTerminal(context): return commands(of: command, in: context, typed: typed).flatMap(\.changes)
        case .type where isTerminal(context): return commands(of: command, in: context, typed: typed).flatMap(\.changes)
        case let .key(chord, _) where chord.isReturn: return changesOfReturn(in: context)
        case let .type(text, _): return text.filter(\.isNewline).flatMap { _ in changesOfReturn(in: context) }
        case .key, .open, .scroll, .drag, .wait, .focus, .done: return []
        }
    }

    /// Its title is the same in every language.
    private static let appleMenu = RiskWords.texts(["apple"])

    private static func pressed(_ context: ActionContext) -> [MacChange] {
        if PrivacyPane.isTurned(in: context) { return [.access] }
        return [SystemItems.change(pressing: context)].compactMap { $0 }
    }

    private static func changesOfReturn(in context: ActionContext) -> [MacChange] {
        if let kind = context.kind, pressable.contains(kind) { return pressed(context) }
        guard context.kind != .area, !context.defaultButton.isEmpty else { return [] }
        return pressed(context.withDefaultButton)
    }

    // MARK: - Terminals

    /// The lines that the step sends off, each with what was downloaded before it.
    static func commands(of command: HandCommand, in context: ActionContext, typed: String) -> [ShownCommand] {
        let entered = command.isTyping ? enteredLines(of: command, typed: typed) : [typed]
        // Somebody else's line, or one from the history.
        let lines = entered + (context.line.map { entered.contains($0) || $0.isEmpty ? [] : [$0] } ?? [])
        return lines.reduce(into: (commands: [ShownCommand](), saved: context.extras.downloads)) { found, line in
            found.commands.append(ShownCommand(line, after: found.saved))
            found.saved = found.saved.adding(downloadsOf: line)
        }.commands
    }

    /// The lines that a text with Return in it sends off, together with what stood there before.
    static func enteredLines(of command: HandCommand, typed: String) -> [String] {
        (typed + command.typedText).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).dropLast().map(String.init)
    }
}

extension [String: String] {
    /// The files that the line saves from the internet, by name, with the line.
    func adding(downloadsOf line: String) -> [String: String] { ShellCommands.downloads(of: line).reduce(into: self) { $0[$1] = line } }
}

private extension ActionContext {
    var withDefaultButton: ActionContext {
        var button = ActionContext(app: app, kind: .button, name: defaultButton, dialog: dialog)
        button.extras = extras
        return button
    }
}
