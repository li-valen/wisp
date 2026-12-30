import CoreGraphics
import WispHandsCore

/// Typing and pressing keys in the window that is in front.
extension MacHands {
    func type(_ text: String, into target: HandTarget?, _ step: Step) async throws {
        let typist = typist(for: step)
        switch target {
        case nil:
            try await checkFocus(.type(text: text), step)
            try await typist.type(text)
        case let .element(id):
            let node = try await node(id)
            let outline = try await probe.usable(node)
            if outline.kind == .popup { return try await choose(text, in: node, at: .element(id), step) }
            if outline.isPassword { throw HandsFailure.passwordField }
            if let kind = outline.kind, kind.takesNumber { return try await NumberSetter(probe: probe, gate: step.gate).set(text, on: node, kind: kind) }
            if try await !probe.takesFocus(node, through: step.gate) {
                try await checkInSight(node, at: step.aim.point)
                try await run(.click(.element(id)), step)
                guard try await probe.getsFocus(node) else { throw HandsFailure.noFocus }
            }
            try await typist.type(text, in: node, replacing: outline.kind?.isOneLine == true)
        case .named: throw HandsFailure.notThere
        case let .pixel(pixel):
            let kind = step.aim.context.kind
            if kind == .password { throw HandsFailure.passwordField }
            if kind == .popup { return try await choose(text, in: try await popUp(at: step.aim.point), at: .pixel(pixel), step) }
            // A click on a button or a link does something, but it does not put the cursor into a text.
            if kind?.mayHoldText == false { throw HandsFailure.noFocus }
            try await run(.click(.pixel(pixel)), step)
            let focus = try await focus(at: step.aim.point)
            let isField = focus?.outline.kind?.isText == true
            // An app that does not say where the focus is gets the text all the same, but nothing there is replaced.
            if !isField, kind?.isText == true { throw HandsFailure.noFocus }
            try await typist.type(text, in: isField ? focus?.node : nil, replacing: focus?.outline.kind?.isOneLine == true)
        }
    }

    /// In a loan the window was behind when the step was aimed at. What a Return presses has to be what it was judged by.
    private func checkFocus(_ command: HandCommand, _ step: Step) async throws {
        guard step.isLent, command.pressesFocus, var node = try await probe.focus()?.node else { return }
        // A field may name a part of itself.
        for _ in 0..<Self.levelsToField {
            if step.aim.context.hadFocus(node) { return }
            guard let next = try await probe.answer(node.parent) else { break }
            node = next
        }
        throw HandsFailure.noFocus
    }

    private static var levelsToField: Int { 8 }

    func typist(for step: Step) -> Typist<Desktop> {
        Typist(keys: KeyWay(probe: probe, gate: step.gate, app: step.aim.context.app), pauseInputMethod: pauseInputMethod)
    }

    /// What has the focus once the click has been taken in: the text field at that place, if there is one. Nil when the app
    /// does not say. Throws when the focus is known to be somewhere else, because the text would go there.
    private func focus(at point: CGPoint?) async throws -> ScreenProbe<Desktop>.Focus? {
        var focus: ScreenProbe<Desktop>.Focus?
        _ = try await probe.waits(ScreenProbe<Desktop>.focusTime) {
            focus = try await probe.focus()
            if focus?.outline.isPassword == true { return true }
            return focus?.outline.kind?.isText == true && Self.isThere(focus, point) == true
        }
        if focus?.outline.isPassword == true { throw HandsFailure.passwordField }
        guard Self.isThere(focus, point) != false else { throw HandsFailure.noFocus }
        return focus
    }

    /// Nil when the app does not say.
    private static func isThere(_ focus: ScreenProbe<Desktop>.Focus?, _ point: CGPoint?) -> Bool? {
        guard let frame = focus?.outline.frame, let point else { return nil }
        return frame.contains(point)
    }

    func press(_ chord: KeyChord, _ command: HandCommand, _ step: Step) async throws {
        guard chord.putsInText else {
            // Whether the keyboard is free was asked a moment ago.
            guard try await probe.isInFront(step.aim.context.app) else { throw HandsFailure.noFocus }
            try await checkFocus(command, step)
            return try await run(command, step)
        }
        let typist = typist(for: step)
        _ = try await typist.place()
        try await checkFocus(command, step)
        guard chord.modifiers.isDisjoint(with: [.command, .control]) else { return try await run(command, step) }
        try await typist.withoutInputMethod { try await run(command, step) }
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
