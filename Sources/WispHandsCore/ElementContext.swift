// The text of a dialog is put together as in Freefall's ElementContext.swift (MIT, see THIRD_PARTY.md).

extension ElementReader {
    /// What `RiskJudge` gets to know. The dialog and the personal details are only looked up for steps that set something off.
    func context(_ facts: ElementFacts?, around node: Node?, setsOff: Bool) throws -> ActionContext {
        let app = try desktop.frontApp()
        guard setsOff else { return ActionContext(app: app, kind: facts?.kind, name: facts?.name ?? "") }
        return ActionContext(
            app: app, kind: facts?.kind, name: facts?.name ?? "",
            dialog: try node.flatMap { node in try answer { try dialogText(around: node) } } ?? "",
            hasPersonalDetails: try hasPersonalDetails(app)
        )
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
    private func dialogText(around node: Node) throws -> String {
        let looks = looksForAim()
        var next: Node? = node
        for _ in 0..<AimLimits.levels {
            guard let node = next else { return "" }
            let outline = try looks.outline(of: node)
            if outline.isDialog { return try text(of: node, looks) }
            if outline.role == "AXWindow" { return "" }
            next = try node.parent()
        }
        return ""
    }

    private func text(of dialog: Node, _ looks: NodeLooks<Node>) throws -> String {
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
            } catch is NodeLooks<Node>.Spent {
                break
            }
        }
        let limit = AimLimits.dialogCharacters
        let lines = texts.map { ElementFacts.oneLine($0, limit: limit) }.filter { !$0.isEmpty }
        let unique = lines.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return String(unique.joined(separator: " ").prefix(limit))
    }

    /// Whether a field for a personal detail that this task has seen in the app is filled in now.
    private func hasPersonalDetails(_ app: FrontApp?) throws -> Bool {
        guard let app, app.bundleID == memory.personalApp else { return false }
        return try memory.personal.reversed().contains { node in
            // A form that was closed or handed in is gone.
            try answer {
                let looks = looksForAim(nodes: 1)
                guard try looks.outline(of: node).kind?.isText == true, let value = try looks.details(of: node).value else {
                    return false
                }
                return !ElementFacts.oneLine(value).isEmpty
            } ?? false
        }
    }
}
