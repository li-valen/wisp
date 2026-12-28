import CoreGraphics
import WispHandsCore

/// Clicking, dragging and choosing from the menu bar in the window that is in front.
extension MacHands {
    // MARK: - Click

    func click(_ target: HandTarget, _ kind: ClickKind, _ step: Step) async throws {
        guard case let .element(id) = target else {
            if step.aim.context.kind == .item { try await checkPaste(step.aim.context.name, letter: nil, step) }
            return try await run(.click(target, kind), step)
        }
        let node = try await node(id)
        let outline = try await probe.usable(node)
        if outline.kind == .item {
            let letter = try await probe.answer(node.shortcutLetter)
            try await checkPaste(step.aim.context.name, letter: letter, step)
        }
        if kind == .single {
            if outline.kind?.canBePressed == true, try node.isPressed(through: step.gate) { return }
            // Something is in front of it, so a click would hit that. A press still gets there, if it takes one.
            if let point = step.aim.point, try await probe.isCovered(node, at: point) {
                guard try node.isPressed(through: step.gate) else { throw HandsFailure.covered }
                return
            }
        } else {
            try await checkInSight(node, at: step.aim.point)
        }
        try checkQuestion(at: step.aim.point)
        try await run(.click(target, kind), step)
    }

    func checkInSight(_ node: Desktop.Node, at point: CGPoint?) async throws {
        guard let point else { throw HandsFailure.offScreen }
        if try await probe.isCovered(node, at: point) { throw HandsFailure.covered }
    }

    // MARK: - Drag

    /// Both ends have to be free: what lies on top of the second one would get what is dropped. Looks once more before letting
    /// go, and then only for another app's window. The picture of the thing that is dragged lies there as well.
    func drag(_ from: HandTarget, _ to: HandTarget, _ step: Step) async throws {
        try checkQuestion(at: step.aim.point, step.aim.end)
        if case let .element(id) = from { try await checkInSight(try await node(id), at: step.aim.point) }
        guard case let .element(id) = to, let end = step.aim.end else {
            return try await run(.drag(from: from, to: to), step) {
                try await checkPointer(step)
                try checkIsOurs(step.aim.end, step)
            }
        }
        let target = try await node(id)
        try await checkInSight(target, at: end)
        var known = [try await probe.root(of: target)]
        if let start = step.aim.point, let thing = try await probe.answer({ try probe.desktop.node(at: start) }) {
            known.append(try await probe.root(of: thing))
        }
        try await run(.drag(from: from, to: to), step) {
            try await checkPointer(step)
            guard let cover = try await probe.cover(of: target, at: end) else { return }
            let root = try await probe.root(of: cover)
            if !known.contains(root) { throw HandsFailure.covered }
        }
    }

    /// If the person has moved the mouse, it would be let go wherever that is by now.
    private func checkPointer(_ step: Step) async throws {
        if let placed = step.gate.toScreen.pointer, await !loan.isAt(placed) { throw HandsFailure.interrupted }
    }

    // MARK: - Menus

    func choose(_ titles: [String], _ step: Step) async throws {
        guard try await probe.isInFront(step.aim.context.app) else { throw HandsFailure.gone }
        guard var parent = try await probe.answer(probe.desktop.menuBar) else { throw HandsFailure.noSuchMenu }
        for title in titles {
            parent = try await item(title, in: parent)
        }
        let letter = try await probe.answer(parent.shortcutLetter)
        try await checkPaste(step.aim.context.name, letter: letter, step)
        guard try parent.isPressed(through: step.gate) else { throw HandsFailure.noSuchMenu }
    }

    /// Pasting is typing: not into a password field.
    func checkPaste(_ title: String, letter: String?, _ step: Step) async throws {
        guard PasteItem.isPaste(title: title, letter: letter) else { return }
        _ = try await typist(for: step).place()
    }

    /// `parent` is the menu bar, or an item that has its own menu as its only child.
    private func item(_ title: String, in parent: Desktop.Node) async throws -> Desktop.Node {
        var items = try await probe.answer(parent.outline).children
        if let menu = items.first, items.count == 1 {
            let outline = try await probe.answer(menu.outline)
            if outline.role == "AXMenu" { items = outline.children }
        }
        var details: [NodeDetails] = []
        for item in items { details.append(try await probe.answer(item.details)) }
        guard let index = MenuPath.index(of: title, in: details.map(\.name)) else { throw HandsFailure.noSuchMenu }
        guard details[index].isEnabled else { throw HandsFailure.dimmed }
        return items[index]
    }
}

extension AccessNode {
    /// False when it cannot be pressed, and then nothing has happened. An app that is busy got the press: it is opening a
    /// menu or a dialog and answers when that is closed.
    func isPressed(through gate: InputGate) throws -> Bool {
        try gate.check()
        do {
            try press()
            gate.notesPress()
            return true
        } catch AccessError.busy {
            gate.notesPress()
            return true
        } catch AccessError.unsupported {
            return false
        }
    }
}

extension ElementKind {
    /// Whether a press through accessibility does what a click does, at least as fast. It needs no free view of the element
    /// and leaves the mouse alone. A click on a field or a row does something else: it places the cursor or selects. A pop-up
    /// button answers a press only once its menu is closed again, which would cost `HandsTiming.accessCall` each time.
    var canBePressed: Bool {
        switch self {
        case .button, .link, .checkbox, .switch, .radio, .tab, .item, .disclosure: return true
        case .popup, .field, .search, .area, .password, .combo, .slider, .stepper, .row, .cell: return false
        }
    }
}
