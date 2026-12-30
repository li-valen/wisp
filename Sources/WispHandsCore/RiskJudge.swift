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
        switch command.meaning(in: context) {
        case .click(_, .right) where context.kind != .item:
            return []
        case .click:
            return press(in: context)
        case .menu(let titles):
            // The full title, when the reader has found the item: Claude may have shortened it.
            let names = [titles.last ?? "", context.kind == .item ? context.name : ""]
            return names.reduce(into: []) { $0.formUnion(risks(ofName: $1, in: context)) }
        case let .key(chord, _):
            // A shortcut does what its item does, and that says what it is.
            let item = context.onShortcut.map { risks(ofName: $0.name, in: $0) } ?? []
            return risks(of: chord, in: context, typed: typed).union(item)
        case let .type(text, _):
            let lines = (typed + text).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).dropLast()
            return lines.reduce(into: []) { $0.formUnion(risksOfReturn(in: context, line: String($1))) }
        case .open, .scroll, .drag, .wait, .focus, .done:
            return []
        }
    }

    // MARK: - Pressing something with a name

    static let pressable: Set<ElementKind?> = [.button, .link, .item, .popup, nil]
    /// As wide as so many Latin letters. A longer link is a headline, not a button.
    private static let longestLink = 50
    /// A dialog that asks something is short. In a longer one the words can be about anything.
    private static let longestQuestion = 250

    private static func press(in context: ActionContext) -> Set<Risk> {
        guard pressable.contains(context.kind) else { return [] }
        if [.link, nil].contains(context.kind), isLong(context.name) { return [] }
        let (raw, name) = (RiskText(context.name), RiskText(context.name).withoutHarmless())
        var found = risks(ofName: context.name, in: context)
        if name.hasAny(RiskWords.confirm), cannotBeUndone(context.dialog) { found.insert(.delete) }
        if raw.hasPhrase(of: RiskWords.givesUp), RiskText(context.dialog).hasPhrase(of: RiskWords.getsLost) { found.insert(.delete) }
        if name.isAny(of: RiskWords.goAhead) { found.formUnion(risks(ofQuestion: context.dialog)) }
        if goesOn(name), isCharged(context.dialog) { found.insert(.pay) }
        return found
    }

    /// Chinese, Japanese and Korean signs count twice: they are as wide as two letters and say as much.
    private static func isLong(_ name: String) -> Bool {
        var width = 0
        for scalar in name.unicodeScalars {
            width += scalar.value >= 0x1100 ? 2 : 1
            if width > longestLink { return true }
        }
        return false
    }

    private static func risks(ofName text: String, in context: ActionContext) -> Set<Risk> {
        let name = RiskText(text).withoutHarmless()
        // "Comment" alone is a button, and "Comment payer ?" a French headline.
        if name.isAny(of: RiskWords.publishing) { return publishes(in: context) ? [.send] : [] }
        guard let first = name.firstWord, !RiskWords.titles.contains(first) else { return [] }
        let pays = name.hasAny(RiskWords.pay)
            || (name.hasAny(RiskWords.subscribe) && (hasMoney(text) || hasMoney(context.dialog))) || spends(text, name, in: context)
        let deletes = name.hasAny(RiskWords.eraseForGood)
            || (name.hasAny(RiskWords.delete) && name.hasAny(RiskWords.forGood))
        let sends = name.hasAny(RiskWords.send) || name.hasOrder(RiskWords.sendingOrders)
            || (publishes(in: context) && name.begins(with: RiskWords.publishing))
        let submits = (context.hasPersonalDetails || context.hadPersonalDetails) && name.hasAny(RiskWords.submit)
            || !context.extras.hasSigned && signs(name, in: context)
        let checks: [(Risk, Bool)] = [(.pay, pays), (.delete, deletes), (.send, sends), (.submit, submits)]
        return Set(checks.filter(\.1).map(\.0))
    }

    /// Whether something that Wisp typed goes out with "Reply" or "Comment". In a mail app that only opens a draft.
    private static func publishes(in context: ActionContext) -> Bool { context.hasTyped && !isMail(context) }

    /// What a yes to this dialog sets off: "Pay $49.00 now?" with nothing but "OK" on its button.
    private static func risks(ofQuestion dialog: String) -> Set<Risk> {
        guard dialog.count <= longestQuestion, dialog.contains(where: { "?？".contains($0) }) else { return [] }
        let text = RiskText(dialog).withoutHarmless()
        let checks: [(Risk, Bool)] = [(.pay, text.hasAny(RiskWords.pay)), (.send, text.hasAny(RiskWords.send))]
        return Set(checks.filter(\.1).map(\.0))
    }

    private static func hasMoney(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.properties.generalCategory == .currencySymbol } || RiskText(text).hasAny(RiskWords.money)
    }

    private static func cannotBeUndone(_ dialog: String) -> Bool {
        guard !dialog.isEmpty else { return false }
        let text = RiskText(dialog)
        if text.hasPhrase(of: RiskWords.cannotUndo) { return true }
        return text.hasAny(RiskWords.forGood) && text.hasWord(startingWith: RiskWords.deleting) && !text.hasAny(RiskWords.days)
    }

    // MARK: - Things without a name

    /// Whether the step presses something that says nothing about itself, so that only Claude, who sees it, can tell what it does. In a chat
    /// that is also a place about which the app says nothing at all.
    static func isUnknown(_ command: HandCommand, in context: ActionContext) -> Bool {
        switch command {
        case .click(_, .right): return false
        case .click: break
        case let .key(chord, _): guard chord.isReturn || chord == KeyChord(.named(.space)), context.kind != nil else { return false }
        default: return false
        }
        // A pop-up button only opens its menu, and in many forms nothing says what it is for.
        guard pressable.contains(context.kind), context.kind != .popup, RiskText(context.name).isBlank else { return false }
        return context.isUnnamed || (context.kind == nil && isChatApp(context))
    }

    // MARK: - Keys

    private static func risks(of chord: KeyChord, in context: ActionContext, typed: String) -> Set<Risk> {
        switch chord.key {
        case .named(.enter) where chord.modifiers.isEmpty || isTerminal(context):
            return risksOfReturn(in: context, line: typed)
        // In a field of one line it starts no new one, so it does what Return does. In a chat it does start one.
        case .named(.enter) where chord.modifiers == .shift && context.kind?.isOneLine == true && !isChat(context):
            return risksOfReturn(in: context, line: typed)
        case .named(.enter) where !chord.modifiers.isDisjoint(with: [.command, .control]):
            return sendsWithCommand(in: context) ? [.send] : []
        case .named(.space) where pressable.contains(context.kind):
            return press(in: context)
        case .named(.delete) where isDontSave(chord), .character("d") where isDontSave(chord) && losesChanges(context):
            return losesChanges(context) ? [.delete] : []
        case .named(.delete):
            let deletesForGood = chord.modifiers.contains(.command) && !chord.modifiers.isDisjoint(with: [.option, .shift])
            return deletesForGood && context.app?.bundleID == "com.apple.finder" ? [.delete] : []
        case .character("d") where chord.modifiers == [.command, .shift]:
            return isMailApp(context) ? [.send] : []
        default:
            return []
        }
    }

    /// In a sheet that asks whether to save, Command+Delete presses "Don't Save", and in older ones Command+D.
    private static func isDontSave(_ chord: KeyChord) -> Bool { chord.modifiers == .command && [.named(.delete), .character("d")].contains(chord.key) }
    private static func losesChanges(_ context: ActionContext) -> Bool { RiskText(context.dialog).hasPhrase(of: RiskWords.getsLost) }

    // MARK: - Return

    /// Where Return hands in the form around it. In a text area it starts a new line, in a list it opens something.
    private static let formKinds: Set<ElementKind?> = [.field, .combo, .password, .checkbox, .radio, nil]

    private static func risksOfReturn(in context: ActionContext, line: String) -> Set<Risk> {
        if isTerminal(context) { return [line, context.line ?? ""].contains(where: ShellLine.deletesForGood) ? [.delete] : [] }
        if let kind = context.kind, pressable.contains(kind) { return press(in: context) }
        if isSearch(context) || isRecipient(context) { return [] }
        if takesMessages(context) { return [.send] }
        // Many pages draw a button as a plain box, and Return presses that as well.
        let own = context.kind == nil ? press(in: context) : []
        let button = pressesDefaultButton(in: context) ? press(in: context.onDefaultButton) : []
        guard formKinds.contains(context.kind) else { return own.union(button) }
        let form = (cannotBeUndone(context.dialog) ? [.delete] : []) + (context.hasPersonalDetails ? [Risk.submit] : [])
        return own.union(button).union(form)
    }

    /// Everywhere but in a text area, where it starts a new line.
    private static func pressesDefaultButton(in context: ActionContext) -> Bool { context.kind != .area }

    // MARK: - What it needs to know

    enum ReturnKey: Equatable {
        /// Sets nothing off, whatever was typed, as in a text area.
        case harmless
        /// Runs a command. Only what was typed counts.
        case runsTheLine
        /// Sets nothing off itself, but leads on to a field where the next one may.
        case movesOn
        /// Depends on the button, chat or form that has the focus when it is pressed.
        case unclear
    }

    static func returnKey(in context: ActionContext) -> ReturnKey {
        if isTerminal(context) { return .runsTheLine }
        if let kind = context.kind, pressable.contains(kind) { return .unclear }
        if isSearch(context) { return .harmless }
        if isRecipient(context) { return .movesOn }
        if takesMessages(context) { return .unclear }
        return formKinds.contains(context.kind) ? .unclear : .harmless
    }

    /// What could make this step risky. Finding out costs many calls.
    struct Needs: Equatable {
        /// The dialog around it, and what is personal in the form.
        var dialog = false, details = false
        var defaultButton = false
    }

    static func needs(_ command: HandCommand, in context: ActionContext) -> Needs {
        switch command.meaning(in: context) {
        case .click(_, .right) where context.kind != .item: return Needs()
        case .click: return needsOfPress(in: context)
        case .key(KeyChord(.named(.space)), _) where pressable.contains(context.kind): return needsOfPress(in: context)
        case let .key(chord, _) where chord.isReturn: return needsOfReturn(in: context)
        case let .key(chord, _) where isDontSave(chord): return Needs(dialog: true)
        case let .type(text, _) where text.contains(where: \.isNewline): return needsOfReturn(in: context)
        case .type, .key, .open, .scroll, .drag, .wait, .menu, .focus, .done: return Needs()
        }
    }

    private static func needsOfPress(in context: ActionContext) -> Needs {
        guard pressable.contains(context.kind) else { return Needs() }
        let (raw, name) = (RiskText(context.name), RiskText(context.name).withoutHarmless())
        let asks = name.hasAny(RiskWords.confirm) || name.isAny(of: RiskWords.goAhead) || name.hasAny(RiskWords.subscribe)
            || raw.hasPhrase(of: RiskWords.givesUp) || goesOn(name) || SystemItems.needsDialog(context)
        return Needs(dialog: asks, details: name.hasAny(RiskWords.submit))
    }

    private static func needsOfReturn(in context: ActionContext) -> Needs {
        let key = returnKey(in: context)
        if let kind = context.kind, pressable.contains(kind) { return needsOfPress(in: context) }
        guard ![.runsTheLine, .movesOn].contains(key), !isSearch(context), !takesMessages(context) else { return Needs() }
        let isInForm = formKinds.contains(context.kind)
        return Needs(dialog: isInForm, details: isInForm, defaultButton: pressesDefaultButton(in: context))
    }
}

extension ActionContext {
    /// What Return presses in a dialog, as if it were clicked.
    fileprivate var onDefaultButton: ActionContext {
        ActionContext(app: app, kind: .button, name: defaultButton, dialog: dialog, hasPersonalDetails: hasPersonalDetails)
    }
}

extension KeyChord {
    /// Return, also with Shift, which only starts a new line where there can be one.
    var isReturn: Bool { key == .named(.enter) && (modifiers.isEmpty || modifiers == .shift) }
}
