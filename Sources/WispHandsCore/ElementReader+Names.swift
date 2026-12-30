/// Finds something that Claude has only named, because it was not there yet when Claude looked.
extension ElementReader {
    /// A name is looked for in the whole window and not only among the 80 that a list has room for, or a second one could be missed.
    private static var nodes: Int { 5_000 }
    private static var time: Duration { .milliseconds(400) }

    public func number(of name: String, for command: HandCommand) async throws -> ElementID {
        try Task.checkCancellation()
        await wake()
        do {
            guard let app = try desktop.frontApp(), app.sight != .closed, !leavesOut(app.bundleID) else { throw HandsFailure.notThere }
            try desktop.showPage()
            let end = now() + Self.time, walk = try walk(try desktop.frontWindow(), looksForList(until: end, nodes: Self.nodes))
            let options = walk.found.filter { command.canUse($0.facts.kind) }
            let list = ElementList(app: app, elements: options.enumerated().map { index, one in
                ScreenElement(id: ElementID(index), kind: one.facts.kind, name: one.facts.name, states: one.facts.states, frame: one.frame)
            })
            // Where something was left out, nobody knows whether there is another one. In a page that is too long for that, waiting helps nobody.
            if walk.isCut, now() >= end { throw HandsFailure.system("too much is there to find it by its name: look, and use its id") }
            guard !walk.isCut, let found = NamedControl(nil, name).find(in: list) else { throw HandsFailure.notThere }
            guard !found.states.contains(.dimmed) else { throw HandsFailure.dimmed }
            // A form that Claude fills in without having seen it counts as much as any other.
            _ = memory.notePersonalFields(in: walk.found, app: app.bundleID)
            return memory.number(named: options[found.id.number], in: app)
        } catch let error as AccessError where error != .notAllowed { throw HandsFailure.notThere }
    }
}

private extension HandCommand {
    /// "Search" is often a field and the button beside it.
    func canUse(_ kind: ElementKind) -> Bool {
        if case .type = self { return kind.isText || kind == .popup || kind.takesNumber }
        return true
    }
}
