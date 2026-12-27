// What the loop has to know about a command: where it acts, what it types, and what to call it in a question.

extension HandCommand {
    /// Whether it acts on something that can move away or change before the step runs.
    var hasTarget: Bool {
        switch self {
        case .click, .drag: return true
        case let .type(_, target): return target != nil
        // Scrolling does the same a little further on, and the others have no place.
        case .scroll, .key, .open, .wait, .menu, .focus, .done: return false
        }
    }

    /// Never logged.
    var typedText: String {
        if case let .type(text, _) = self { return text }
        return ""
    }

    var pressesReturn: Bool {
        switch self {
        case let .type(text, _): return text.contains(where: \.isNewline)
        case let .key(chord, _): return chord == KeyChord(.named(.enter))
        default: return false
        }
    }

    /// What is left standing behind the last Return of this step.
    var typedAfterReturn: String {
        typedText.lastIndex(where: \.isNewline).map { String(typedText[typedText.index(after: $0)...]) } ?? ""
    }
}

extension RiskQuestion {
    init(risk: Risk, command: HandCommand, aim: Aim) {
        self.init(risk: risk, app: aim.context.app?.name ?? "", name: Self.name(of: command, aim: aim))
    }

    /// The button or key that does it. Typed text is not shown.
    private static func name(of command: HandCommand, aim: Aim) -> String {
        switch command {
        case let .key(chord, _): return chord.spelledOut
        case let .type(text, _) where text.contains(where: \.isNewline): return KeyChord(.named(.enter)).spelledOut
        case .type: return "Typing"
        // Claude may have shortened the title.
        case .menu where aim.context.kind == .item && !aim.context.name.isEmpty: return short(aim.context.name)
        case let .menu(titles): return short(titles.last ?? "This menu item")
        case let .open(name), let .focus(app: name): return short(name)
        case .click: return short([aim.context.name, aim.label].first { !$0.isEmpty } ?? "This click")
        case .drag: return "This drag"
        case .scroll, .wait, .done: return "This step"
        }
    }

    private static func short(_ name: String) -> String {
        let line = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > ListLimits.nameCharacters else { return line }
        return line.prefix(ListLimits.nameCharacters - 1) + "…"
    }
}

private extension KeyChord {
    /// Such as "Command+Return".
    var spelledOut: String {
        let names: [(KeyModifiers, String)] = [
            (.control, "Control"), (.option, "Option"), (.shift, "Shift"), (.command, "Command"), (.fn, "Fn"),
        ]
        return (names.filter { modifiers.contains($0.0) }.map(\.1) + [key.spelledOut]).joined(separator: "+")
    }
}

private extension ChordKey {
    var spelledOut: String {
        switch self {
        case .named(.pageUp): return "Page Up"
        case .named(.pageDown): return "Page Down"
        case .named(.forwardDelete): return "Forward Delete"
        case let .named(key): return key.rawValue.capitalized
        case let .character(character): return character.uppercased()
        }
    }
}
