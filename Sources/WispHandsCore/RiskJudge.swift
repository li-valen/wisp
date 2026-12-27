import Foundation

/// Finds the steps that send, delete for good, pay or hand in personal details. It looks at what a step sets off: a click, a
/// menu item, a key, and a line break in typed text, which is a press of Return.
///
/// It has to miss little and still ask rarely. What it misses, Claude's own mark can catch: that always counts.
public enum RiskJudge {
    private static let order: [Risk] = [.pay, .delete, .send, .submit]

    /// `typed` is what this task has typed since the last Return, without the step itself.
    public static func risk(of step: HandStep, in context: ActionContext, typed: String) -> Risk? {
        let found = Set([step.risk].compactMap { $0 }).union(risks(of: step.command, in: context, typed: typed))
        return order.first(where: found.contains)
    }

    private static func risks(of command: HandCommand, in context: ActionContext, typed: String) -> Set<Risk> {
        switch command {
        case .click(_, .right) where context.kind != .item:
            return []
        case .click:
            return press(in: context)
        case .menu(let titles):
            // The full title, when the reader has found the item: Claude may have shortened it.
            let names = [titles.last ?? "", context.kind == .item ? context.name : ""]
            return names.reduce(into: []) { $0.formUnion(risks(ofName: $1, hasPersonalDetails: context.hasPersonalDetails)) }
        case let .key(chord, _):
            return risks(of: chord, in: context, typed: typed)
        case let .type(text, _):
            let lines = (typed + text).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).dropLast()
            return lines.reduce(into: []) { $0.formUnion(risksOfReturn(in: context, line: String($1))) }
        case .open, .scroll, .drag, .wait, .focus, .done:
            return []
        }
    }

    // MARK: - Pressing something with a name

    private static let pressable: Set<ElementKind?> = [.button, .link, .item, .popup, nil]
    /// In UTF-8 bytes. A longer link is a headline, not a button.
    private static let longestLink = 50

    private static func press(in context: ActionContext) -> Set<Risk> {
        guard pressable.contains(context.kind) else { return [] }
        if [.link, nil].contains(context.kind), context.name.utf8.count > longestLink { return [] }
        let found = risks(ofName: context.name, hasPersonalDetails: context.hasPersonalDetails)
        let confirms = RiskText(context.name).withoutHarmless().hasAny(RiskWords.confirm)
        return confirms && cannotBeUndone(context.dialog) ? found.union([.delete]) : found
    }

    private static func risks(ofName name: String, hasPersonalDetails: Bool) -> Set<Risk> {
        let name = RiskText(name).withoutHarmless()
        guard let first = name.firstWord, !RiskWords.titles.contains(first) else { return [] }
        let deletes = name.hasAny(RiskWords.eraseForGood)
            || (name.hasAny(RiskWords.delete) && name.hasAny(RiskWords.forGood))
        let sends = name.hasAny(RiskWords.send) || name.hasOrder(RiskWords.sendingOrders)
        let checks: [(Risk, Bool)] = [
            (.pay, name.hasAny(RiskWords.pay)), (.delete, deletes), (.send, sends),
            (.submit, hasPersonalDetails && name.hasAny(RiskWords.submit)),
        ]
        return Set(checks.filter(\.1).map(\.0))
    }

    private static func cannotBeUndone(_ dialog: String) -> Bool {
        guard !dialog.isEmpty else { return false }
        let text = RiskText(dialog)
        if RiskWords.cannotUndo.contains(where: text.hasPhrase) { return true }
        return text.hasAny(RiskWords.forGood) && text.hasWord(startingWith: RiskWords.deleting) && !text.hasAny(RiskWords.days)
    }

    // MARK: - Keys

    private static func risks(of chord: KeyChord, in context: ActionContext, typed: String) -> Set<Risk> {
        switch chord.key {
        case .named(.enter) where chord.modifiers.isEmpty || isTerminal(context):
            return risksOfReturn(in: context, line: typed)
        case .named(.enter) where chord.modifiers == .command:
            return isApp(context, RiskWords.mails, orID: "com.apple.mail") || isChat(context) ? [.send] : []
        case .named(.space) where context.kind == .button:
            return press(in: context)
        case .named(.delete):
            let deletesForGood = chord.modifiers.contains(.command) && !chord.modifiers.isDisjoint(with: [.option, .shift])
            return deletesForGood && context.app?.bundleID == "com.apple.finder" ? [.delete] : []
        case .character("d") where chord.modifiers == [.command, .shift]:
            return isApp(context, RiskWords.mails, orID: "com.apple.mail") ? [.send] : []
        default:
            return []
        }
    }

    // MARK: - Return

    /// Where Return hands in the form around it. In a text area it starts a new line, in a list it opens something.
    private static let formKinds: Set<ElementKind?> = [.field, .combo, .password, .checkbox, .radio, nil]

    private static func risksOfReturn(in context: ActionContext, line: String) -> Set<Risk> {
        if isTerminal(context) { return ShellLine.deletesForGood(line) ? [.delete] : [] }
        if let kind = context.kind, pressable.contains(kind) { return press(in: context) }
        if isSearch(context) { return [] }
        if isChat(context), context.kind?.isText ?? true { return [.send] }
        guard formKinds.contains(context.kind) else { return [] }
        // Return presses the default button of a dialog.
        return Set((cannotBeUndone(context.dialog) ? [.delete] : []) + (context.hasPersonalDetails ? [.submit] : []))
    }

    // MARK: - What it needs to know

    enum ReturnKey: Equatable {
        /// Sets nothing off, whatever was typed, as in a text area.
        case harmless
        /// Runs a command. Only what was typed counts.
        case runsTheLine
        /// Depends on the button, chat or form that has the focus when it is pressed.
        case unclear
    }

    static func returnKey(in context: ActionContext) -> ReturnKey {
        if isTerminal(context) { return .runsTheLine }
        if let kind = context.kind, pressable.contains(kind) { return .unclear }
        if isSearch(context) { return .harmless }
        if isChat(context), context.kind?.isText ?? true { return .unclear }
        return formKinds.contains(context.kind) ? .unclear : .harmless
    }

    /// Whether the dialog around it or the details in the form could make this step risky. Finding out costs many calls.
    static func needs(_ command: HandCommand, in context: ActionContext) -> (dialog: Bool, details: Bool) {
        switch command {
        case .click(_, .right) where context.kind != .item: return (false, false)
        case .click: return needsOfPress(in: context)
        case .key(KeyChord(.named(.space)), _) where context.kind == .button: return needsOfPress(in: context)
        case .key(KeyChord(.named(.enter)), _): return needsOfReturn(in: context)
        case let .type(text, _) where text.contains(where: \.isNewline): return needsOfReturn(in: context)
        case .type, .key, .open, .scroll, .drag, .wait, .menu, .focus, .done: return (false, false)
        }
    }

    private static func needsOfPress(in context: ActionContext) -> (dialog: Bool, details: Bool) {
        guard pressable.contains(context.kind) else { return (false, false) }
        let name = RiskText(context.name).withoutHarmless()
        return (name.hasAny(RiskWords.confirm), name.hasAny(RiskWords.submit))
    }

    private static func needsOfReturn(in context: ActionContext) -> (dialog: Bool, details: Bool) {
        guard returnKey(in: context) == .unclear else { return (false, false) }
        if let kind = context.kind, pressable.contains(kind) { return needsOfPress(in: context) }
        let isInForm = !isChat(context) && formKinds.contains(context.kind)
        return (isInForm, isInForm)
    }

    // MARK: - Where it happens

    private static func isChat(_ context: ActionContext) -> Bool {
        isChatApp(context) && !isSearch(context)
    }

    private static func isChatApp(_ context: ActionContext) -> Bool {
        isApp(context, RiskWords.chats, orID: "com.apple.MobileSMS")
    }

    /// The window of a code editor counts too, while its built-in terminal has the focus: that is called "Terminal 1, zsh".
    /// In a chat other people choose the names, as in "Message to terminal-users".
    private static func isTerminal(_ context: ActionContext) -> Bool {
        if isApp(context, RiskWords.terminals, orID: "com.apple.Terminal") { return true }
        guard !isChatApp(context), context.kind?.isText ?? true else { return false }
        return RiskText(context.name).firstWord == "terminal"
    }

    /// The address bar of a browser is one as well. In a chat only a name that begins like one: "Message to search-team" is
    /// no search field.
    private static func isSearch(_ context: ActionContext) -> Bool {
        if context.kind == .search { return true }
        let name = RiskText(context.name)
        return isChatApp(context) ? name.starts(with: RiskWords.search) : name.hasWord(startingWith: RiskWords.search)
    }

    /// Apple's apps have another name in every language, so their bundle id is looked at as well.
    private static func isApp(_ context: ActionContext, _ names: Set<String>, orID id: String) -> Bool {
        guard let app = context.app else { return false }
        return app.bundleID == id || RiskText(app.name).hasWord(of: names)
    }
}
