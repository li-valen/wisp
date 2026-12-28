/// What a step changes about the Mac itself. Like the four risks, this goes by words and by what is known already, and never by the grammar of a shell.
extension RiskJudge {
    static func changes(by command: HandCommand, in context: ActionContext, typed: String) -> [MacChange] {
        switch command {
        case .click(_, .right) where context.kind != .item: return []
        case .click: return pressed(context)
        case let .menu(titles):
            guard RiskText(titles.first ?? "").isAny(of: appleMenu) else { return [] }
            return [SystemItems.change(named: context.kind == .item && !context.name.isEmpty ? context.name : titles.last ?? "")].compactMap { $0 }
        case .key(KeyChord(.named(.space)), _): return pressed(context)
        case let .key(chord, _) where chord.isReturn: return changesOfReturn(in: context, line: typed)
        case .type: return enteredLines(of: command, typed: typed).flatMap { changesOfReturn(in: context, line: $0) }
        case .key, .open, .scroll, .drag, .wait, .focus, .done: return []
        }
    }

    /// Its title is the same in every language.
    private static let appleMenu = RiskWords.texts(["apple"])

    private static func pressed(_ context: ActionContext) -> [MacChange] {
        if PrivacyPane.isTurned(in: context) { return [.access] }
        return [SystemItems.change(pressing: context)].compactMap { $0 }
    }

    private static func changesOfReturn(in context: ActionContext, line: String) -> [MacChange] {
        if isTerminal(context) { return [line, context.line ?? ""].flatMap(ShellCommands.changes) }
        if let kind = context.kind, pressable.contains(kind) { return pressed(context) }
        guard context.kind != .area, !context.defaultButton.isEmpty else { return [] }
        return pressed(context.withDefaultButton)
    }

    /// The lines that a text with Return in it sends off, together with what stood there before.
    static func enteredLines(of command: HandCommand, typed: String) -> [String] {
        (typed + command.typedText).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).dropLast().map(String.init)
    }
}

private extension ActionContext {
    var withDefaultButton: ActionContext {
        var button = ActionContext(app: app, kind: .button, name: defaultButton, dialog: dialog)
        button.extras = extras
        return button
    }
}
