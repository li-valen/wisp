// The order of the checks follows Freefall's Executor.swift (MIT, see THIRD_PARTY.md).
import CoreGraphics
import Foundation
import WispHandsCore

/// Carries out commands: through accessibility where that does the same as the mouse or keyboard, else with events.
/// Everything that acts goes through the gate, and nothing acts twice to make sure.
///
/// Here is how a step gets to the window of the task. In front it is clicked and typed for real: MacHands+Click and MacHands+Keys. While the
/// person has something else in front, `BehindHands` does it without their mouse and keyboard, and `FrontLoan` borrows them for what is left.
public struct MacHands<Desktop: AccessDesktop>: HandsActing {
    typealias FindNode = @Sendable (ElementID) async -> Desktop.Node?

    /// What goes with a command.
    struct Step: Sendable {
        let aim: Aim
        let gate: InputGate
        /// Whether the person's hands are at rest, so that a click may go where they could be clicking themselves.
        let mayTakeFront: Bool
        /// Whether the window is only in front for this step. Then something else may lie over a place than when it was aimed at.
        var isLent = false

        var lent: Step { Step(aim: aim, gate: gate, mayTakeFront: mayTakeFront, isLent: true) }
    }

    /// How long a page may take to scroll to something.
    private static var scrolling: Duration { .milliseconds(300) }

    private(set) var probe: ScreenProbe<Desktop>
    let pauseInputMethod: Typist<Desktop>.PauseInputMethod
    private let findNode: FindNode
    private let apps: EarlyPage
    private let starting: StillStarting
    let loan: FrontLoan<Desktop>
    private let waking: any WindowWaking
    let letters = LetterChoice<Desktop.Node>()
    /// What pages have not reacted to.
    private let unmoved = UnmovedPresses()
    private let menus: OpenedMenus

    /// The reader has to be the one that lists the elements, because it knows their numbers.
    init(reader: ElementReader<Desktop>, desktop: Desktop, person: PersonWatch, waking: any WindowWaking = NoWaking()) {
        let lender = LoanMac.live(person), beside = OwnWindow(mac: lender, windows: .live, opens: Workspace.live.open, view: Workspace.live.view)
        let starting = StillStarting(), apps = AppLauncher(sinceInput: person.person.sinceUse, fronts: .live, starting: starting, beside: beside, behind: { desktop.opensBehind($0, in: $1) }) { OwnDocument.app(of: desktop) }
        self.init(
            desktop: desktop, node: { await reader.node(for: $0) }, apps: apps, starting: starting, fronts: .live, lender: lender, waking: waking,
            pauseInputMethod: { try await InputMethod.pause() }
        )
    }

    init(
        desktop: Desktop, node: @escaping FindNode, apps: any AppOpening, starting: StillStarting = StillStarting(), fronts: FrontSwitch = .none, lender: LoanMac = .none,
        waking: any WindowWaking = NoWaking(), pauseInputMethod: @escaping Typist<Desktop>.PauseInputMethod, sleep: @escaping InputRunner.Sleep = InputRunner.exactSleep
    ) {
        probe = ScreenProbe(desktop: desktop, sleep: sleep)
        findNode = node
        (self.apps, self.starting) = (EarlyPage(apps, sinceUse: lender.sinceUse), starting)
        loan = FrontLoan(probe: probe, fronts: fronts, mac: lender)
        menus = OpenedMenus(lender)
        starting.isWatched(by: loan.late)
        self.waking = waking
        self.pauseInputMethod = pauseInputMethod
    }

    public func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try await perform(command, aim: aim, mayTakeFront: true, through: gate)
    }

    public func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
        do {
            try gate.check()
            switch command {
            case let .open(text):
                let request = try OpenRequest.reading(text)
                // Whoever waits and has that very app in front is looking at it already.
                let comes = if mayTakeFront { true } else { aim.theirHands.areWaiting ? await apps.isInFront(request) : false }
                return try await opens(command, aim, comes) { try await apps.open(request, mayComeForward: comes, through: gate) }
            case let .focus(name):
                return try await opens(command, aim, mayTakeFront) { try await apps.focus(name, mayComeForward: mayTakeFront, through: gate) }
            case .wait, .done: return .done
            case .click, .type, .key, .scroll, .drag, .menu:
                return try await starting.during {
                    try await loan.keeper.during(command, at: aim) { try await reach(command, Step(aim: aim, gate: gate, mayTakeFront: mayTakeFront)) }
                }
            }
        } catch {
            try gate.check()  // after a stop that is the reason, whatever went wrong because of it
            throw Self.failure(from: error)
        }
    }

    private func opens(_ command: HandCommand, _ aim: Aim, _ mayComeForward: Bool, _ open: () async throws -> HandsEffect) async throws -> HandsEffect {
        starting.isOver()
        await loan.late.decides()
        if mayComeForward { loan.late.isOver() }
        let effect = try await loan.keeper.during(command, at: aim) {
            try await mayComeForward ? loan.late.comesForward(sinceUse: loan.mac.sinceUse, open) : loan.late.staysBehind(open)
        }
        loan.keeper.opened(effect.opener)
        // The task goes on with what that shows. Not before it is there: without its tab it would be in whatever window the person uses.
        if effect.opener != nil { probe.desktop.leavesTab() }
        return effect
    }

    /// See `AppLauncher.openAhead`.
    func openAhead(_ address: String) async { await apps.openAhead(address) }

    /// An app that is still starting stays behind.
    func dropStarting() { starting.isOver() }

    /// The person has just named this page and goes on talking.
    func open(early page: URL) async throws { try await apps.open(early: page) }

    /// Whatever was opened behind may come to the front from now on.
    func mayStay() {
        loan.late.isOver()
        loan.keeper.letsStay()
    }

    public func giveFront(to app: FrontApp) async {
        guard let pid = app.pid else { return }
        loan.keeper.expects(pid)
        if let window = app.windowNumber { loan.fronts.give(window, of: pid) } else { await loan.fronts.give(to: pid) }
    }

    public func takeKeys(through gate: InputGate) async throws -> Bool {
        do {
            let sight = try await probe.answer(probe.desktop.sight)
            try await behind(Step(aim: Aim(), gate: gate, mayTakeFront: false), sight).takeKeys(for: nil)
            return true
        } catch is NeedsHands { return false } catch let error as AccessError { throw Self.failure(from: error) }
    }

    public func taskBegins(at moment: ContinuousClock.Instant, onReturn: @escaping @Sendable (Int32, ContinuousClock.Instant) -> Void) async {
        loan.keeper.begins(at: moment, onReturn: onReturn)
    }

    public func taskEnds() async {
        menus.close()
        await loan.keeper.ends()
    }

    public func comeForward() async {
        loan.late.isOver()
        do { loan.keeper.expects(try probe.desktop.eventTarget()?.pid) } catch {
            // It hangs, and so it does not come.
        }
        do { try probe.desktop.comeForward() } catch {
            // It has quit or been closed. The question stays, and the step finds out.
        }
    }

    public func bringIntoSight(_ element: ElementID, through gate: InputGate) async throws -> Bool {
        do {
            guard try await probe.answer(probe.desktop.sight) != .inFront, probe.desktop.pagesTakeClicks || probe.desktop.isInTab else { return false }
            let node = try await node(element)
            guard let page = try await probe.page(around: node).frame else { return false }
            try gate.check()
            try node.scrollIntoSight()
            return try await probe.waits(Self.scrolling) {
                try await probe.answer(probe.desktop.refresh)
                return try await probe.answer(node.outline).frame.map { page.contains(CGPoint(x: $0.midX, y: $0.midY)) } ?? false
            }
        } catch is AccessError { return false }
    }

    func node(_ id: ElementID) async throws -> Desktop.Node {
        guard let node = await findNode(id) else { throw HandsFailure.gone }
        return node
    }

    // MARK: - Where the window is

    private func reach(_ command: HandCommand, _ step: Step) async throws -> HandsEffect {
        var sight = try await probe.answer(probe.desktop.sight)
        if sight == .inFront, await loan.late.decides() { sight = try await probe.answer(probe.desktop.sight) }
        if sight == .closed { throw HandsFailure.gone }
        // A window of Wisp's own can have the keyboard, although the app is in front. Then the keys have to be sent there, and a click elsewhere would
        // close Wisp's panel in the middle of a question.
        if sight == .inFront, try await probe.isKeyboardFree() {
            // A window that comes up there would keep the keys of somebody who writes in this one.
            if step.aim.theirHands.useWindow { return try await inTheirWindow(command, step) }
            try await loan.inPlace(step.gate, returnsPointer: !command.isDrag, isBesideThem: step.aim.theirHands.areBeside) {
                try await pausing($0).carryOut(command, step)
            }
            return .done
        }
        do {
            try await fromBehind(command, step, sight)
            return .done
        } catch is NeedsHands {
            // Bringing it up would move the person's whole screen to another desktop.
            if [.elsewhere, .hidden].contains(sight) { throw outOfReach(step) }
            guard sight == .behind, step.mayTakeFront, try await !probe.answer(probe.desktop.isKeyboardTaken) else { throw NeedsHands() }
            return try await lent(command, step.lent)
        }
    }

    /// Events that are sent to the app are as good as real ones, so a page gets those where they arrive. In Chromium they do not on another desktop.
    private func fromBehind(_ command: HandCommand, _ step: Step, _ sight: Sight) async throws {
        unmoved.trouble = nil
        let page = PageHands(probe: probe, step: step, sight: sight, unmoved: unmoved, node: { try await node($0) }), isInTab = probe.desktop.isInTab
        let isPageFirst = isInTab || sight != .behind && probe.desktop.pagesTakeClicks
        do { try await isPageFirst ? page.carryOut(command) : behind(step, sight).carryOut(command) } catch is NeedsHands {
            if isInTab { throw NeedsHands() }
            try await isPageFirst ? behind(step, sight).carryOut(command) : page.carryOut(command)
        } catch HandsFailure.opensMenu where !isPageFirst && probe.desktop.takesScripts {
            // Many menus are drawn by the page itself, and take nobody's keyboard. For a real one it says the same again.
            try await page.carryOut(command)
        }
    }

    /// Why a step in a window on another desktop cannot be done, and what would help.
    private func outOfReach(_ step: Step) -> HandsFailure {
        guard let trouble = unmoved.trouble, let app = step.aim.context.app else { return .onlyInFront }
        return .pageIsShut(trouble, in: app.bundleID) ?? .onlyInFront
    }

    private func lent(_ command: HandCommand, _ step: Step) async throws -> HandsEffect {
        let window = try await loan.run(step.gate) { try await pausing($0).carryOut(command, step) }
        guard let window, let app = try await probe.answer(probe.desktop.eventTarget) else { return .done }
        return .opened(app.pid, window: window)
    }

    /// As in a loan: their keys are held back, and go to their own window again before anything of what they have typed goes out.
    private func inTheirWindow(_ command: HandCommand, _ step: Step) async throws -> HandsEffect {
        guard step.mayTakeFront else { throw NeedsHands() }
        return try await lent(command, step)
    }

    private func behind(_ step: Step, _ sight: Sight) -> BehindHands<Desktop> {
        BehindHands(probe: probe, step: step, sight: sight, waking: waking, letters: letters, keeper: loan.keeper, unmoved: unmoved, menus: menus,
                             watchesFront: { [self] in watchFront(sight) }, counts: { [loan] in [loan.mac.copies(), loan.late.returns] }, node: { try await node($0) })
    }

    /// An item of a menu may bring its app forward by itself, now or in a moment. Then the person gets back what they had in front.
    private func watchFront(_ sight: Sight) {
        do {
            guard let theirs = loan.fronts.front(), let own = try probe.desktop.eventTarget()?.pid, own != theirs else { return }
            loan.late.watch(own, for: HandsTiming.late, since: .now, theirs: theirs, toldWithin: sight == .behind ? .zero : HandsTiming.desktop)
        } catch {
            // It does not answer, and so the step does not begin either.
        }
    }

    /// The same hands, whose pauses are those of a loan.
    private func pausing(_ sleep: @escaping InputRunner.Sleep) -> MacHands {
        var hands = self
        hands.probe = probe.with(sleep)
        return hands
    }

    /// In front.
    private func carryOut(_ command: HandCommand, _ step: Step) async throws {
        switch command {
        case let .click(target, kind): try await click(target, kind, step)
        case let .type(text, target): try await type(text, into: target, step)
        case let .key(chord, _): try await press(chord, command, step)
        case let .scroll(_, _, target):
            // Without a target it is meant for the window that was in front.
            if target == nil, try await !probe.isInFront(step.aim.context.app) { throw HandsFailure.gone }
            try await run(command, step)
        case let .drag(from, to): try await drag(from, to, step)
        case let .menu(titles): try await choose(titles, step)
        case .open, .focus, .wait, .done: break
        }
    }

    /// Posts what `InputPlanner` makes of it. It makes nothing of a command that lacks its place.
    func run(_ command: HandCommand, _ step: Step, beforeLast: () async throws -> Void = {}) async throws {
        if command.usesMouse {
            guard step.mayTakeFront else { throw NeedsHands() }
            for point in [step.aim.point, step.aim.end] { try checkIsOurs(point, step) }
        }
        let steps = InputPlanner.steps(for: command, aim: step.aim)
        guard !steps.isEmpty else { throw HandsFailure.offScreen }
        try await InputRunner(gate: step.gate, sleep: probe.sleep).run(steps, beforeLast: beforeLast)
    }

    /// In a loan, whether the window on top there belongs to the app of the task. Beside its window lies whatever the person has there by now.
    func checkIsOurs(_ point: CGPoint?, _ step: Step) throws {
        guard step.isLent, let point, let windows = probe.desktop.windowOwners(), let own = step.aim.context.app?.pid else { return }
        if windows.owner(point) != own { throw HandsFailure.covered }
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

private extension HandCommand {
    /// Whether something may still go by the pointer once its last event is out.
    var isDrag: Bool {
        if case .drag = self { return true }
        return false
    }

    /// Whether its events move the pointer.
    var usesMouse: Bool {
        switch self {
        case .click, .scroll, .drag: return true
        case .type, .key, .menu, .open, .focus, .wait, .done: return false
        }
    }
}
