import WispHandsCore

/// Letters and keys for a window that is not in front. They go to the process, so the person can go on typing.
extension BehindHands {
    /// How long an app may take to give its keys to another one of its windows.
    private static var takingKeys: Duration { .milliseconds(100) }
    /// How long after its first letters a field may still say what it said before.
    private static var arriving: Duration { .milliseconds(300) }

    // MARK: - Typing

    func type(_ text: String, into target: HandTarget?) async throws {
        let field = try await control(at: target)
        if let field, field.outline.kind == .popup { return try await choose(text, in: field.node) }
        if let field, let kind = field.outline.kind, kind.takesNumber { return try await NumberSetter(probe: probe, gate: step.gate).set(text, on: field.node, kind: kind) }
        if let field { try checkTakesText(field) }
        do { try await field == nil ? takeKeysForFocus(.type(text: text)) : takeKeys(for: field) } catch is NeedsHands {
            guard let field, sight != .behind else { throw NeedsHands() }
            return try await fills(text, in: field)
        }
        if let field {
            guard try await takesFocus(field) else { throw NeedsHands() }
        } else if try await probe.focus() == nil {
            throw NeedsHands()  // nobody can say where the letters would land
        }
        let isReplacing = field?.outline.kind?.isOneLine == true
        let typist = Typist(keys: try await keys(), pauseInputMethod: { nil })
        guard isReplacing, let field, case .element? = target else {
            return try await typist.type(text, in: field?.node, replacing: isReplacing)
        }
        let before = try await probe.answer(field.node.details).value ?? ""
        try await typist.type(text, in: field.node, replacing: true) { try await checkArrival(of: text, in: field.node, before: before) }
    }

    /// Its menu would have the person's keyboard, so it waits for their hands. A page of Chromium takes letters instead, also behind.
    private func choose(_ title: String, in button: Node) async throws {
        guard try await takesEvents(button) else { throw NeedsHands() }
        // By its window as a whole: a click would open the menu, and that brings the window up over theirs.
        try await takeKeys(for: nil)
        guard try await letters.choose(title, in: button, keys()) else { throw NeedsHands() }
    }

    /// What the target names. Nil without a target.
    private func control(at target: HandTarget?) async throws -> Control? {
        let control: Control?
        switch target {
        case nil: return nil
        case let .element(id):
            let node = try await node(id)
            control = (node, try await probe.usable(node))
        case .named: throw HandsFailure.notThere
        case .pixel:
            guard let point = step.aim.point, let hit = try await probe.answer({ try probe.desktop.node(at: point) }) else { throw NeedsHands() }
            control = try await probe.control(around: hit).0
        }
        guard let control else { throw NeedsHands() }
        return control
    }

    private func checkTakesText(_ control: Control) throws {
        if control.outline.isPassword { throw HandsFailure.passwordField }
        guard control.outline.kind?.mayHoldText == true else { throw HandsFailure.noFocus }
    }

    private func takesFocus(_ field: Control) async throws -> Bool {
        if try await probe.takesFocus(field.node, through: step.gate) { return true }
        guard field.outline.kind?.isOneLine == true, try await takesEvents(field.node) else { return false }
        // Only here: in a longer text a click would move the cursor.
        try await sendClick(.single)
        return try await probe.getsFocus(field.node)
    }

    /// Some fields answer "ok" to everything and take nothing. Then the real keyboard has to do it, which replaces whatever is there.
    private func checkArrival(of text: String, in field: Node, before: String) async throws {
        // On another desktop a page of Chromium may sleep, and then it still says what it said before.
        if sight != .behind, probe.desktop.pagesTakeClicks { return }
        let words = InputPlanner.firstWords(of: text)
        let hasArrived = try await probe.waits(Self.arriving) {
            try await probe.answer(probe.desktop.refresh)
            let now = try await probe.answer(field.details).value ?? ""
            return now != before || now == words
        }
        if !hasArrived { throw NeedsHands() }
    }

    // MARK: - Keys

    func press(_ chord: KeyChord, _ command: HandCommand) async throws {
        if step.aim.context.shortcutItem(as: Node.self) != nil, case let .key(_, times) = command { return try await choose(for: times) }
        let isSelectAll = chord == KeyChord(.character("a"), .command)
        guard isSelectAll || chord.isPlain || chord.movesInText else { throw NeedsHands() }
        try await takeKeysForFocus(command)
        if case let .named(key) = chord.key, chord.modifiers.isEmpty, try await pressesDialogButton(for: key) { return }
        let keys = try await keys()
        if !chord.isPlain {
            // Without a text they are items of a menu, which would do nothing: in the Finder cmd+down opens and cmd+delete throws away.
            guard let focus = try await probe.focus(), focus.outline.kind?.isText == true else { throw NeedsHands() }
            if isSelectAll {
                guard try await keys.selectsAll(in: focus.node) else { throw NeedsHands() }
                return
            }
        }
        if chord.putsInText { _ = try await Typist(keys: keys, pauseInputMethod: { nil }).place() }
        try await keys.run(InputPlanner.stepsForProcess(for: command, aim: step.aim))
    }

    /// A Return or Esc that is sent to a sheet goes nowhere. In a longer text and in a page they mean something else.
    private func pressesDialogButton(for key: NamedKey) async throws -> Bool {
        guard [.enter, .escape].contains(key), let window = try await probe.answer(probe.desktop.frontWindow),
              try await probe.answer(window.outline).isDialog else { return false }
        if let focus = try await probe.focus() {
            if focus.outline.kind == .area { return false }
            if try await probe.isInPage(focus.node) { return false }
        }
        let button = try await probe.answer(key == .enter ? probe.desktop.defaultButton : probe.desktop.cancelButton)
        guard let button else { return false }
        try await checkIsNotTheirApp()
        _ = try await probe.usable(button)
        guard try button.isPressed(through: step.gate) else { throw NeedsHands() }
        return true
    }

    // MARK: - Where keys go

    /// For what goes to whatever has the focus. While another window of the app had the keys, that could not be known, so a Return is aimed at and judged
    /// once more.
    private func takeKeysForFocus(_ command: HandCommand) async throws {
        if try await probe.answer(probe.desktop.hasKeys) { return }
        try await takeKeys(for: nil)
        if command.pressesFocus { throw NeedsHands() }
    }

    private func keys() async throws -> KeyWay<Desktop> {
        guard let app = try await probe.answer(probe.desktop.eventTarget) else { throw NeedsHands() }
        return KeyWay(probe: probe, gate: step.gate, app: step.aim.context.app, target: .process(app)) {
            try await pressesDialogButton(for: .enter)
        }
    }

    private func getsKeys() async throws -> Bool {
        try await probe.waits(Self.takingKeys) { try await probe.answer(probe.desktop.hasKeys) }
    }

    /// Whatever they are addressed to, keys go to the window that the app names as its focused one. If that is another one, the window of the task
    /// takes them, but never from the person: not in the app that they are using, and not on another desktop, where they could be taken along.
    func takeKeys(for field: Control?) async throws {
        if try await probe.answer(probe.desktop.hasKeys) { return }
        guard sight == .behind, try await !isTheirApp() else { throw NeedsHands() }
        if let app = try await probe.answer(probe.desktop.eventTarget), keeper.notes(app.pid, giving: app.window) { probe.desktop.forgetTyping() }
        if let field, field.outline.kind?.isOneLine == true, try await takesEvents(field.node) {
            // This leaves the order of the windows as it is.
            try await sendClick(.single)
        } else {
            try step.gate.check()
            try probe.desktop.takeKeys()
        }
        if try await getsKeys() { return }
        // Some windows only become the first of their app when they are raised. That puts none over the app in front.
        guard field == nil, let window = try await probe.answer(probe.desktop.frontWindow), try window.does(.raise, through: step.gate), try await getsKeys() else { throw NeedsHands() }
    }
}

private extension KeyChord {
    /// No shortcut: letters, Return, Tab, arrows and the like, with Shift or Option too.
    var isPlain: Bool { modifiers.isDisjoint(with: [.command, .control]) }
}
