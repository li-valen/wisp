import WispHandsCore

/// Items of the menu bar, by their names or by their shortcuts, without opening a menu on the screen and without the app coming forward.
///
/// In an app that is not active, AppKit looks for whoever does something about an item only in the app itself, and not in its windows. An item that is meant for
/// a window is dimmed then, although it says "ok" to a press. So only an item that can be used right now is pressed, and all others need the front.
extension BehindHands {
    /// How long an app may take to show that something was chosen.
    private static var showing: Duration { .milliseconds(600) }

    func choose(_ titles: [String]) async throws {
        try checkHasOpenMenus()
        guard var item = try await probe.answer(probe.desktop.menuBar) else { throw NeedsHands() }
        do {
            for title in titles { item = try await probe.menuItem(title, in: item) }
        } catch HandsFailure.noSuchMenu, HandsFailure.dimmed {
            throw NeedsHands()  // it may look different once the app is in front
        }
        try await press(item, called: step.aim.context.name)
    }

    /// The item that has the shortcut. It was found when the step was aimed at, and the question before a risky step went by its name.
    func choose(for times: Int) async throws {
        try checkHasOpenMenus()
        guard let (item, name) = step.aim.context.shortcutItem(as: Node.self) else { throw NeedsHands() }
        for index in 0..<max(times, 1) {
            do { try await press(item, called: name) } catch is NeedsHands where index > 0 { throw HandsFailure.interrupted }
        }
    }

    /// Browsers are left to their pages, and an app for passwords to the person.
    private func checkHasOpenMenus() throws {
        guard !probe.desktop.takesScripts, let app = step.aim.context.app, !LeftOutApps.contains(app.bundleID) else { throw NeedsHands() }
    }

    private func press(_ item: Node, called name: String) async throws {
        let facts = try await probe.answer(item.menuItem)
        guard MenuPath.isSame(facts.title, name) else { throw HandsFailure.gone }
        // Pasting is typing, and in front it is asked first where that would go.
        guard facts.isEnabled, !PasteItem.isPaste(title: facts.title, letter: facts.modifiers == .command ? facts.letter : nil) else { throw NeedsHands() }
        guard try await probe.answer(item.outline).children.isEmpty else { throw HandsFailure.noSuchMenu }  // it would only open the next menu
        try await checkIsNotTheirApp()
        try await reachesWindow()
        let thing = ActionContext(app: step.aim.context.app, kind: .item, name: facts.title)
        if unmoved.has(thing) { throw NeedsHands() }
        try await sees(thing, item: item) {
            if try item.isPressed(through: step.gate) { return true }
            return try item.does(.pick, through: step.gate)
        }
    }

    /// Many apps do something about the window that had their keys last. That has to be the one of the task.
    private func reachesWindow() async throws {
        if try await probe.answer(probe.desktop.hasKeys) { return }
        // On another desktop many apps name neither a window nor what has the focus. Then nothing speaks for another one.
        if sight != .behind, try await probe.answer(probe.desktop.namedWindow) == nil, try await probe.focus() == nil { return }
        try await takeKeys(for: nil)
    }

    /// Does something once and looks whether anything has come of it. If nothing has, Claude hears that, and the next time it goes another way.
    /// - Parameter act: False if the app does not offer that, and then nothing has happened.
    func sees(_ thing: ActionContext, item: Node? = nil, node: Node? = nil, _ act: () throws -> Bool) async throws {
        let before = signs(item, node)
        watchesFront()
        guard try act() else { throw NeedsHands() }
        if try await probe.waits(Self.showing, until: { signs(item, node) != before }) { return }
        unmoved.note(thing)
        throw HandsFailure.unseen
    }

    private func signs(_ item: Node?, _ node: Node?) -> AppSigns<Node> { AppSigns(of: probe.desktop, item: item, node: node, counts: counts()) }
}

extension AccessNode {
    /// False when it does not offer that, and then nothing has happened. An app that is busy got it.
    func does(_ action: AccessAction, through gate: InputGate) throws -> Bool {
        try gate.check()
        do { try perform(action) } catch AccessError.unsupported { return false } catch AccessError.busy {
            // It has begun, and answers once whatever it has opened is closed.
        }
        gate.notesPress()
        return true
    }
}

extension ScreenProbe {
    /// `parent` is the menu bar, or an item that has its own menu as its only child.
    func menuItem(_ title: String, in parent: Node) async throws -> Node {
        let items = try await answer { try MenuTree.items(in: parent) }
        var details: [NodeDetails] = []
        for item in items { details.append(try await answer(item.details)) }
        guard let index = MenuPath.index(of: title, in: details.map(\.name)) else { throw HandsFailure.noSuchMenu }
        guard details[index].isEnabled else { throw HandsFailure.dimmed }
        return items[index]
    }
}
