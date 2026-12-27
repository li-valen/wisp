import CoreGraphics
import WispHandsCore

/// Carries out a step in the window of the task while something else is in front, so that the person can go on with their mouse and keyboard.
///
/// There are few ways, and only those that a test has seen working: press, select and focus through accessibility, letters and plain keys sent
/// to the process, and the wheel. In a page of Chromium a press does nothing, but a click sent to the process arrives. Everything else is
/// `NeedsHands`, and then nothing of the step has arrived anywhere. A shortcut or a menu item is always that: in an app that is not active the
/// items meant for a window answer "ok" and do nothing, and the next text would go to the wrong place.
struct BehindHands<Desktop: AccessDesktop>: Sendable {
    typealias Node = Desktop.Node
    typealias Control = (node: Node, outline: NodeOutline<Node>)

    /// How far up from a place the control is looked for.
    private static var levelsToControl: Int { 8 }
    /// How long a row may take to say that it is selected.
    private static var selecting: Duration { .milliseconds(100) }

    let probe: ScreenProbe<Desktop>
    let step: MacHands<Desktop>.Step
    let sight: Sight
    let waking: any WindowWaking
    let node: @Sendable (ElementID) async throws -> Node

    func carryOut(_ command: HandCommand) async throws {
        if probe.desktop.hasFilePanel() { throw NeedsHands() }
        switch command {
        case let .click(target, kind): try await click(target, kind)
        case let .type(text, target): try await type(text, into: target)
        case let .key(chord, _): try await press(chord, command)
        case let .scroll(_, _, target): try await scroll(command, at: target)
        case .drag: try await drag(command)
        case .menu, .open, .focus, .wait, .done: throw NeedsHands()
        }
    }

    // MARK: - Click

    private func click(_ target: HandTarget, _ kind: ClickKind) async throws {
        // Its menu would have the keyboard while Claude thinks.
        if kind == .right { throw HandsFailure.onlyInFront }
        switch target {
        case let .element(id):
            let node = try await node(id)
            try await click((node, try await probe.usable(node)), kind)
        case .pixel:
            guard let point = step.aim.point, let hit = try await probe.answer({ try probe.desktop.node(at: point) }) else { throw NeedsHands() }
            try await click(at: hit, kind)
        }
    }

    private func click(_ control: Control, _ kind: ClickKind) async throws {
        let (node, outline) = control
        if outline.kind == .popup { throw HandsFailure.opensMenu }
        if try await takesEvents(node) {
            if let point = step.aim.point, try await probe.isCovered(node, at: point) { throw HandsFailure.covered }
            return try await sendClick(kind)
        }
        guard kind == .single, let control = outline.kind else { throw NeedsHands() }
        switch control {
        case .item where PasteItem.isPaste(title: step.aim.context.name, letter: try await probe.answer(node.shortcutLetter)): throw NeedsHands()
        case .button, .link, .checkbox, .switch, .radio, .tab, .item, .disclosure: try press(node)
        case .row, .cell: try await probe.isInPage(node) ? press(node) : await select(node)
        case .field, .search, .area, .combo, .password:
            guard try await probe.takesFocus(node, through: step.gate) else { throw NeedsHands() }
        case .slider, .stepper, .popup: throw NeedsHands()
        }
    }

    /// What lies at the pixel in the window of the task, whatever lies over it.
    private func click(at hit: Node, _ kind: ClickKind) async throws {
        let (control, path) = try await control(around: hit)
        if let control {
            // The cursor goes where the click was, and nobody can say where that is in a text.
            if control.outline.kind == .area, try await !takesEvents(hit), try await !isEmpty(control.node) { throw NeedsHands() }
            return try await click(control, kind)
        }
        if try await takesEvents(hit) { return try await sendClick(kind) }
        // Many pages draw a button as a plain box, which takes a press all the same.
        guard kind == .single, try await probe.isInPage(hit),
              try path.contains(where: { try $0.isPressed(through: step.gate) }) else { throw NeedsHands() }
    }

    /// The control there or the nearest one around it, never past the page, and what was passed on the way.
    func control(around hit: Node) async throws -> (Control?, path: [Node]) {
        var path: [Node] = [], next: Node? = hit
        while let node = next, path.count < Self.levelsToControl {
            let outline = try await probe.answer(node.outline)
            if ["AXWebArea", "AXWindow"].contains(outline.role) { break }
            if outline.kind != nil { return ((node, try await probe.usable(node)), path) }
            path.append(node)
            next = try await probe.answer(node.parent)
        }
        return (nil, path)
    }

    private func press(_ node: Node) throws {
        guard try node.isPressed(through: step.gate) else { throw NeedsHands() }
    }

    private func select(_ node: Node) async throws {
        try step.gate.check()
        do { try node.select() } catch let error as AccessError where error != .gone && error != .notAllowed { throw NeedsHands() }
        guard try await probe.waits(Self.selecting, until: { try await probe.answer(node.details).isSelected }) else { throw NeedsHands() }
    }

    private func isEmpty(_ field: Node) async throws -> Bool { try await probe.answer(field.details).value?.isEmpty ?? true }

    // MARK: - The wheel and drags

    private func scroll(_ command: HandCommand, at target: HandTarget?) async throws {
        if case .pixel? = target, let point = step.aim.point, try await probe.answer({ try probe.desktop.node(at: point) }) == nil {
            throw NeedsHands()  // beside the window of the task
        }
        // Asleep, a page of Chromium does nothing with the wheel and does not say so.
        if probe.desktop.pagesTakeClicks {
            guard let window = try await probe.answer(probe.desktop.coveredWindow), await waking.wake(window) else { throw NeedsHands() }
        }
        try await send(InputPlanner.stepsForProcess(for: command, aim: step.aim))
    }

    private func drag(_ command: HandCommand) async throws {
        for point in [step.aim.point, step.aim.end] {
            guard let point, let hit = try await probe.answer({ try probe.desktop.node(at: point) }),
                  try await takesEvents(hit) else { throw NeedsHands() }
        }
        try await send(InputPlanner.stepsForProcess(for: command, aim: step.aim))
    }

    // MARK: - Events to the process

    /// Whether it is something in a page of Chromium that this app shows in the window of the task.
    func takesEvents(_ node: Node) async throws -> Bool {
        guard probe.desktop.pagesTakeClicks, try await probe.answer({ try probe.desktop.isInWorkplace(node) }) else { return false }
        return try await probe.isInPage(node)
    }

    /// Where it was aimed at.
    func sendClick(_ kind: ClickKind) async throws {
        try await send(step.aim.point.map { InputPlanner.clicksForProcess(kind, at: $0) } ?? [])
    }

    /// Clicks, drags and the wheel. Without the number of a window that is on the screen they are lost.
    private func send(_ steps: [InputStep]) async throws {
        guard sight == .behind, let app = try await probe.answer(probe.desktop.eventTarget), app.window != nil else { throw NeedsHands() }
        // In Chromium a click would take the keys from the window they are using, and one that lies wholly under it goes on sleeping.
        if probe.desktop.pagesTakeClicks, try await isTheirApp() { throw NeedsHands() }
        guard !steps.isEmpty else { throw HandsFailure.offScreen }
        try await InputRunner(gate: step.gate, sleep: probe.sleep).run(steps, to: .process(app))
    }

    /// Whether the person uses another window of the same app.
    func isTheirApp() async throws -> Bool {
        guard let theirs = try await probe.answer(probe.desktop.personsApp), let own = try await probe.answer(probe.desktop.eventTarget) else {
            return false
        }
        return theirs.pid == own.pid
    }
}
