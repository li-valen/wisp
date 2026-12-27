// The order of the checks follows Freefall's Executor.swift (MIT, see THIRD_PARTY.md).
import CoreGraphics
import WispHandsCore

/// Carries out commands: through accessibility where that does the same as the mouse or keyboard, else with events.
/// Everything that acts goes through the gate, and nothing acts twice to make sure.
public struct MacHands<Desktop: AccessDesktop>: HandsActing {
    typealias FindNode = @Sendable (ElementID) async -> Desktop.Node?

    /// How long a field may take to get the focus. Web pages answer from another process.
    private static var focusTime: Duration { .milliseconds(200) }

    private let probe: ScreenProbe<Desktop>
    private let findNode: FindNode
    private let apps: any AppOpening
    private let pauseInputMethod: Typist<Desktop>.PauseInputMethod

    /// The reader has to be the one that lists the elements, because it knows their numbers.
    public init(reader: ElementReader<Desktop>, desktop: Desktop) {
        self.init(
            desktop: desktop, node: { await reader.node(for: $0) }, apps: AppLauncher(),
            pauseInputMethod: { try await InputMethod.pause() }
        )
    }

    init(
        desktop: Desktop, node: @escaping FindNode, apps: any AppOpening,
        pauseInputMethod: @escaping Typist<Desktop>.PauseInputMethod, sleep: @escaping InputRunner.Sleep = InputRunner.exactSleep
    ) {
        probe = ScreenProbe(desktop: desktop, sleep: sleep)
        findNode = node
        self.apps = apps
        self.pauseInputMethod = pauseInputMethod
    }

    public func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        do {
            try gate.check()
            return try await carryOut(command, aim: aim, gate: gate)
        } catch {
            try gate.check()  // after a stop that is the reason, whatever went wrong because of it
            throw Self.failure(from: error)
        }
    }

    private func carryOut(_ command: HandCommand, aim: Aim, gate: InputGate) async throws -> HandsEffect {
        switch command {
        case let .open(text): return try await apps.open(try OpenRequest.reading(text), through: gate)
        case let .focus(name): return try await apps.focus(name, through: gate)
        case let .click(target, kind): try await click(target, kind, aim: aim, gate: gate)
        case let .type(text, target): try await type(text, into: target, aim: aim, gate: gate)
        case let .key(chord, _):
            try await checkKey(chord, aim: aim, gate: gate)
            try await run(command, aim: aim, gate: gate)
        case .scroll: try await run(command, aim: aim, gate: gate)
        case let .drag(from, _):
            if case let .element(id) = from { try await checkInSight(try await node(id), aim: aim) }
            try await run(command, aim: aim, gate: gate)
        case let .menu(titles): try await choose(titles, aim: aim, gate: gate)
        case .wait, .done: break
        }
        return .done
    }

    /// Posts what `InputPlanner` makes of it. It makes nothing of a command that lacks its place.
    private func run(_ command: HandCommand, aim: Aim, gate: InputGate) async throws {
        let steps = InputPlanner.steps(for: command, aim: aim)
        guard !steps.isEmpty else { throw HandsFailure.offScreen }
        try await InputRunner(gate: gate, sleep: probe.sleep).run(steps)
    }

    private func node(_ id: ElementID) async throws -> Desktop.Node {
        guard let node = await findNode(id) else { throw HandsFailure.gone }
        return node
    }

    // MARK: - Click

    private func click(_ target: HandTarget, _ kind: ClickKind, aim: Aim, gate: InputGate) async throws {
        guard case let .element(id) = target else { return try await run(.click(target, kind), aim: aim, gate: gate) }
        let node = try await node(id)
        let outline = try await usable(node)
        if kind == .single {
            if outline.kind?.canBePressed == true, try press(node, gate: gate) { return }
            // Something is in front of it, so a click would hit that. A press still gets there, if it takes one.
            if let point = aim.point, try await probe.isCovered(node, at: point) {
                guard try press(node, gate: gate) else { throw HandsFailure.covered }
                return
            }
        } else {
            try await checkInSight(node, aim: aim)
        }
        try await run(.click(target, kind), aim: aim, gate: gate)
    }

    /// False when it cannot be pressed, and then nothing has happened. An app that is busy got the press: it is opening a
    /// menu or a dialog and answers when that is closed.
    private func press(_ node: Desktop.Node, gate: InputGate) throws -> Bool {
        try gate.check()
        do {
            try node.press()
            return true
        } catch AccessError.busy {
            return true
        } catch AccessError.unsupported {
            return false
        }
    }

    /// Its outline, if it is not dimmed. A password field is not asked.
    private func usable(_ node: Desktop.Node) async throws -> NodeOutline<Desktop.Node> {
        let outline = try await probe.answer(node.outline)
        if outline.isPassword { return outline }
        guard try await probe.answer(node.details).isEnabled else { throw HandsFailure.dimmed }
        return outline
    }

    private func checkInSight(_ node: Desktop.Node, aim: Aim) async throws {
        guard let point = aim.point else { throw HandsFailure.offScreen }
        if try await probe.isCovered(node, at: point) { throw HandsFailure.covered }
    }

    // MARK: - Keyboard

    private func type(_ text: String, into target: HandTarget?, aim: Aim, gate: InputGate) async throws {
        let typist = typist(for: aim, gate: gate)
        switch target {
        case nil: try await typist.type(text)
        case let .element(id):
            let node = try await node(id)
            let outline = try await usable(node)
            if outline.isPassword { throw HandsFailure.passwordField }
            if try await !takesFocus(node, gate: gate) {
                try await checkInSight(node, aim: aim)
                try await run(.click(.element(id)), aim: aim, gate: gate)
                guard try await getsFocus(node) else { throw HandsFailure.noFocus }
            }
            try await typist.type(text, in: node, replacing: outline.kind?.isOneLine == true)
        case let .pixel(pixel):
            if aim.context.kind == .password { throw HandsFailure.passwordField }
            try await run(.click(.pixel(pixel)), aim: aim, gate: gate)
            let field = try await focusedField(at: aim.point)
            // An app that does not say where the focus is gets the text all the same, but nothing there is replaced.
            if field == nil, aim.context.kind?.isText == true { throw HandsFailure.noFocus }
            try await typist.type(text, in: field?.node, replacing: field?.outline.kind?.isOneLine == true)
        }
    }

    private func typist(for aim: Aim, gate: InputGate) -> Typist<Desktop> {
        Typist(
            probe: probe, runner: InputRunner(gate: gate, sleep: probe.sleep), app: aim.context.app,
            pauseInputMethod: pauseInputMethod
        )
    }

    /// Without the mouse, because a click also moves the cursor in the text.
    private func takesFocus(_ node: Desktop.Node, gate: InputGate) async throws -> Bool {
        if try await hasFocus(node) { return true }
        try gate.check()
        do {
            try node.takeFocus()
        } catch AccessError.busy {
            // It may come all the same, so look.
        } catch AccessError.unsupported, AccessError.other {
            return false
        }
        return try await getsFocus(node)
    }

    private func getsFocus(_ node: Desktop.Node) async throws -> Bool {
        try await probe.waits(Self.focusTime) { try await hasFocus(node) }
    }

    private func hasFocus(_ node: Desktop.Node) async throws -> Bool {
        guard let focus = try await probe.focus() else { return false }
        return try await probe.isInside(focus.node, node)
    }

    /// The text field at that place, once it has the focus.
    private func focusedField(at point: CGPoint?) async throws -> ScreenProbe<Desktop>.Focus? {
        var field: ScreenProbe<Desktop>.Focus?
        _ = try await probe.waits(Self.focusTime) {
            let focus = try await probe.focus()
            let isThere = point.flatMap { focus?.outline.frame?.contains($0) } ?? false
            field = isThere && focus?.outline.kind?.isText == true ? focus : nil
            return field != nil || focus?.outline.isPassword == true
        }
        return field
    }

    private func checkKey(_ chord: KeyChord, aim: Aim, gate: InputGate) async throws {
        if chord.putsInText {
            _ = try await typist(for: aim, gate: gate).place()
        } else if try await !probe.isInFront(aim.context.app) {
            throw HandsFailure.noFocus
        }
    }

    // MARK: - Menus

    private func choose(_ titles: [String], aim: Aim, gate: InputGate) async throws {
        guard try await probe.isInFront(aim.context.app) else { throw HandsFailure.gone }
        guard var parent = try await probe.answer(probe.desktop.menuBar) else { throw HandsFailure.noSuchMenu }
        for title in titles {
            parent = try await item(title, in: parent)
        }
        guard try press(parent, gate: gate) else { throw HandsFailure.noSuchMenu }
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

    // MARK: - Errors

    private static func failure(from error: any Error) -> any Error {
        switch error as? AccessError {
        case nil: return error
        case .gone: return HandsFailure.gone
        case .busy: return HandsFailure.notAnswering
        case .notAllowed: return HandsFailure.system("Wisp has no Accessibility permission")
        case .unsupported: return HandsFailure.system("the app does not allow this")
        case let .other(code): return HandsFailure.system("accessibility error \(code)")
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

extension KeyChord {
    /// Whether it puts something into a text, as a letter does and cmd+v too. Other shortcuts do not, and neither do Return
    /// and Tab in a password field.
    var putsInText: Bool {
        if modifiers.contains(.command) { return key == .character("v") }
        if modifiers.contains(.control) { return false }
        switch key {
        case .character, .named(.space): return true
        case .named: return false
        }
    }
}
