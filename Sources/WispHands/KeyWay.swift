import WispHandsCore

/// How letters and keys get to the app that the task works in: through the screen, as if somebody typed them, or straight to its process while
/// the person goes on typing somewhere else.
struct KeyWay<Desktop: AccessDesktop>: Sendable {
    /// Presses what Return would press in a dialog. False if there is nothing like that, and the key has to go out.
    typealias PressReturn = @Sendable () async throws -> Bool

    /// How long an app may take to say that its text is selected.
    private static var selecting: Duration { .milliseconds(100) }

    let probe: ScreenProbe<Desktop>
    let gate: InputGate
    let runner: InputRunner
    /// The app the keys are meant for.
    let app: FrontApp?
    let target: EventTarget
    let pressReturn: PressReturn

    init(
        probe: ScreenProbe<Desktop>, gate: InputGate, app: FrontApp?, target: EventTarget = .screen,
        pressReturn: @escaping PressReturn = { false }
    ) {
        (self.probe, self.gate) = (probe, gate)
        runner = InputRunner(gate: gate, sleep: probe.sleep)
        self.app = app
        self.target = target
        self.pressReturn = pressReturn
    }

    var isToScreen: Bool { target == .screen }

    /// Throws unless a key would land in the app now, in the window of the task.
    func check() async throws {
        guard isToScreen else {
            guard try await probe.answer(probe.desktop.hasKeys) else { throw HandsFailure.noFocus }
            return
        }
        guard try await probe.isInFront(app) else { throw HandsFailure.noFocus }
        try await probe.getsKeyboard()
    }

    /// The person may take the keys to another window or app at any moment, and another app may come up by itself, so that is asked before each event. In
    /// front it costs the app no question.
    func run(_ steps: [InputStep]) async throws {
        guard !isToScreen else { return try await runner.run(steps, beforeEach: checkFront) }
        try await runner.run(steps, to: target, beforeEach: { _ in
            guard try await probe.answer(probe.desktop.hasKeys) else { throw HandsFailure.focusLeft }
        })
    }

    /// What goes down comes up again, wherever that is: the key itself may have brought the other app up.
    private func checkFront(before event: InputEvent) throws {
        switch event {
        case .text, .keyDown: if !probe.desktop.isAppInFront { throw HandsFailure.focusLeft }
        case .keyUp, .move, .buttonDown, .buttonUp, .drag, .scroll: break
        }
    }

    /// Selects what a one-line field holds, so that typing replaces it, and deletes it when there is nothing to type.
    func replace(in field: Desktop.Node?, with text: String) async throws {
        guard !isToScreen, let field else { return try await runner.run(InputPlanner.replacing(with: text), beforeEach: checkFront) }
        guard try await selectsAll(in: field) else { throw NeedsHands() }
        if text.isEmpty { try await run(InputPlanner.steps(for: .key(KeyChord(.named(.delete))), aim: Aim())) }
    }

    /// By its range. An app that is not in front does nothing with cmd+a.
    func selectsAll(in field: Desktop.Node) async throws -> Bool {
        do {
            return try await probe.waits(Self.selecting) { try await probe.answer(field.selectAll) }
        } catch let error as AccessError where error != .gone && error != .notAllowed {
            return false  // it takes no range, so it has to be done another way
        }
    }

    /// Return on a dialog that is behind goes nowhere, so its button is pressed.
    func press(_ stretch: InputPlanner.Stretch) async throws {
        if !isToScreen, stretch.key == .enter, try await pressReturn() { return }
        try await run(stretch.steps)
    }
}
