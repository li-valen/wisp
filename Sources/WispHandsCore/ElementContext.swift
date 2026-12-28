// The text of a dialog is put together as in Freefall's ElementContext.swift (MIT, see THIRD_PARTY.md).

extension ElementReader {
    /// What `RiskJudge` gets to know. The dialog, the personal details and the default button are only looked up for a step that they can
    /// make risky: they cost many calls to the app.
    /// - Parameters:
    ///   - owner: Whose element it is, if it is one of the list. Another app may be in front.
    ///   - place: The app of the task, if it was asked for a moment ago.
    func context(
        for command: HandCommand, kind: ElementKind?, name: String, around node: Node?, of owner: FrontApp? = nil, in place: FrontApp? = nil,
        _ looks: Looks
    ) throws -> ActionContext {
        let front = try place ?? desktop.frontApp()
        // The one in front knows best what its window is called by now.
        let isOwnerInFront = owner.flatMap { owner in front.map(owner.isSame) } ?? true
        let app = isOwnerInFront ? front ?? owner : owner
        var plain = ActionContext(app: app, kind: kind, name: name)
        guard asksBeforeRisky else { return plain }
        if command.pressesReturn, RiskJudge.isTerminal(plain) {
            let text = try node.flatMap { node in try answer { try looks.details(of: node).value ?? "" } }
            plain.line = text.flatMap { ShellLine.last(in: $0) }
            return plain
        }
        let needs = RiskJudge.needs(command, in: plain)
        let isPersonal = try node.map { try notesPersonalField($0, kind: kind, name: name, command, app, looks) } ?? false
        // What the step types into such a field will be there before its own Return.
        let fillsIn = isPersonal && command.typesWords
        let button = try needs.defaultButton ? defaultButton(looks) : ""
        guard needs.dialog || needs.details || fillsIn || !button.isEmpty else { return plain }
        let start = try node ?? desktop.frontWindow()
        let asksAround = needs.dialog || !button.isEmpty
        var context = ActionContext(
            app: app, kind: kind, name: name,
            dialog: try asksAround ? start.flatMap { node in try answer { try dialogText(around: node, looks) } } ?? "" : "",
            hasPersonalDetails: try fillsIn || needs.details && hasPersonalDetails(app, looks)
        )
        context.defaultButton = button
        return context
    }

    /// What Return presses in the window or sheet in front, by name.
    private func defaultButton(_ looks: Looks) throws -> String {
        try answer {
            guard let button = try desktop.defaultButton(), let kind = try looks.outline(of: button).kind else { return "" }
            return try looks.facts(of: button, kind: kind).name
        } ?? ""
    }

    /// Nil when an element on the way is gone or odd. An app that does not answer at all is an error: something that sets
    /// things off should not happen without knowing what is around it.
    private func answer<Value>(_ ask: () throws -> Value) throws -> Value? {
        do { return try ask() } catch let error as AccessError {
            if error == .busy || error == .notAllowed { throw error }
            return nil
        }
    }

    /// The title and text of the sheet or dialog that is or holds the node, or "".
    private func dialogText(around node: Node, _ looks: Looks) throws -> String {
        var next: Node? = node
        for _ in 0..<AimLimits.levels {
            guard let node = next else { return "" }
            let outline = try looks.outline(of: node)
            if outline.isDialog { return try text(of: node, looks) }
            if outline.role == "AXWindow" { return "" }
            next = try looks.parent(of: node)
        }
        return ""
    }

    private func text(of dialog: Node, _ looks: Looks) throws -> String {
        var texts = [try looks.details(of: dialog).name]
        var stack = Array(try looks.outline(of: dialog).children.reversed())
        var asked = 0
        while let node = stack.popLast(), asked < AimLimits.dialogNodes {
            asked += 1
            do {
                let outline = try looks.outline(of: node)
                if outline.role == "AXStaticText" {
                    texts.append(try looks.text(of: node))
                } else if outline.kind == nil {
                    stack.append(contentsOf: outline.children.reversed())
                }
            } catch AccessError.gone {
                continue
            } catch is Looks.Spent {
                break
            }
        }
        let limit = AimLimits.dialogCharacters
        let lines = texts.map { ElementFacts.oneLine($0, limit: limit) }.filter { !$0.isEmpty }
        let unique = lines.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return String(unique.joined(separator: " ").prefix(limit))
    }

    // MARK: - Personal details

    /// Whether the step is about a field that asks for a personal detail. Such a field is noted: it may be newer than the
    /// last list.
    private func notesPersonalField(
        _ node: Node, kind: ElementKind?, name: String, _ command: HandCommand, _ app: FrontApp?, _ looks: Looks
    ) throws -> Bool {
        switch command {
        case .type: break
        case let .key(chord, _) where chord.isReturn: break
        default: return false
        }
        guard let app, let kind, kind.isText, kind != .search, PersonalField.isAsked(by: name, isInPage: true) else {
            return false
        }
        let isInPage = try answer { try self.isInPage(node, looks) } ?? false
        guard isInPage || !memory.hasPage, PersonalField.isAsked(by: name, isInPage: isInPage) else { return false }
        memory.note(personal: [node], app: app.bundleID)
        return true
    }

    private func isInPage(_ node: Node, _ looks: Looks) throws -> Bool {
        var next: Node? = node
        for _ in 0..<AimLimits.levels {
            guard let node = next else { return false }
            let outline = try looks.outline(of: node)
            if outline.isPage { return true }
            if outline.role == "AXWindow" { return false }
            next = try looks.parent(of: node)
        }
        return false
    }

    /// Whether a field for a personal detail that this task has seen in the app is filled in now.
    private func hasPersonalDetails(_ app: FrontApp?, _ looks: Looks) throws -> Bool {
        guard let app, app.bundleID == memory.personalApp else { return false }
        return try memory.personal.reversed().contains { node in
            // A form that was closed or handed in is gone.
            try answer {
                guard try looks.outline(of: node).kind?.isText == true, let value = try looks.details(of: node).value else {
                    return false
                }
                return !ElementFacts.oneLine(value).isEmpty
            } ?? false
        }
    }
}
