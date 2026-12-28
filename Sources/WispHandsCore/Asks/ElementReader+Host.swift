extension ElementReader {
    /// Adds whose the element really is. Throws if touching it would answer a question that macOS asks the person. Neither takes a call to an app:
    /// the element itself says which process it belongs to.
    func hosted(_ context: ActionContext, _ command: HandCommand, by node: Node?, _ looks: Looks) throws -> ActionContext {
        var next = context
        next.extras.host = node.flatMap { desktop.host(of: $0, unless: context.app?.pid) }
        guard !PermissionQuestion.isAnswered(by: command, name: context.name, host: next.host) else { throw HandsFailure.permissionQuestion }
        if asksBeforeRisky, context.kind == .item, let node, SystemItems.change(named: context.name) != nil {
            next.extras.isInAppleMenu = try isInAppleMenu(node, looks)
        }
        return next
    }

    /// The hit test may find nothing of the process that asks, and then the button of the app below it, or none. What lies on top there gets the click all
    /// the same. Behind, that would be a click on something nobody can see, so it is left as well.
    func checkIsNoQuestion(_ spot: Spot, _ command: HandCommand) throws {
        guard command.answers, PermissionQuestion.isShown(by: spot.top.flatMap(desktop.bundleID)) else { return }
        throw HandsFailure.permissionQuestion
    }

    /// An item hangs from its menu, and that from the title in the menu bar.
    private func isInAppleMenu(_ node: Node, _ looks: Looks) throws -> Bool {
        do {
            guard let menu = try looks.parent(of: node), let title = try looks.parent(of: menu), try looks.outline(of: title).role == "AXMenuBarItem" else { return false }
            return try looks.details(of: title).name == "Apple"
        } catch let error as AccessError where ![.busy, .notAllowed].contains(error) {
            return false
        }
    }
}

private extension HandCommand {
    /// Whether it could answer something that lies at its place.
    var answers: Bool {
        switch self {
        case .click, .type, .drag: return true
        case .key, .open, .scroll, .wait, .menu, .focus, .done: return false
        }
    }
}

extension AccessDesktop {
    public func host(of node: Node, unless app: Int32?) -> String? { nil }
    public func bundleID(of process: Int32) -> String? { nil }
}
