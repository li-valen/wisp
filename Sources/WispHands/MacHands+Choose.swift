import CoreGraphics
import WispHandsCore

/// Choosing from a pop-up button in one step, in the window that is in front. Its menu has the keyboard for as long as it is open, so Claude cannot be
/// asked in between.
extension MacHands {
    func choose(_ title: String, in button: Desktop.Node, at target: HandTarget, _ step: Step) async throws {
        let isInPage = try await probe.isInPage(button)
        if isInPage, probe.desktop.pagesTakeClicks {
            guard let app = try await probe.answer(probe.desktop.eventTarget) else { throw HandsFailure.gone }
            let keys = KeyWay(probe: probe, gate: step.gate, app: step.aim.context.app, target: .process(app))
            guard try await letters.choose(title, in: button, keys) else { throw HandsFailure.noSuchMenu }
            return
        }
        // It would close at their next click, and get their next key.
        guard step.mayTakeFront else { throw NeedsHands() }
        try await checkPaste(title, letter: nil, step)
        // Safari's menu hangs from nothing. It is found over the button that has the focus.
        if isInPage { _ = try await probe.takesFocus(button, through: step.gate) }
        if try !button.isPressed(through: step.gate) {
            try await checkInSight(button, at: step.aim.point)
            try await run(.click(target), step)
        }
        try await pick(title, from: button, step)
    }

    func popUp(at point: CGPoint?) async throws -> Desktop.Node {
        guard let point, let hit = try await probe.answer({ try probe.desktop.node(at: point) }),
              let control = try await probe.control(around: hit).0, control.outline.kind == .popup else { throw HandsFailure.gone }
        return control.node
    }

    /// Whatever goes wrong, the menu does not stay open: it would keep the person's keyboard.
    private func pick(_ title: String, from button: Desktop.Node, _ step: Step) async throws {
        var menu: Desktop.Node?
        do {
            menu = try await openMenu(of: button)
            guard let menu, let item = try await item(title, of: menu), try item.isPressed(through: step.gate) else { throw HandsFailure.noSuchMenu }
        } catch {
            await close(menu, step)
            throw error
        }
    }

    private func openMenu(of button: Desktop.Node) async throws -> Desktop.Node? {
        var menu: Desktop.Node?
        _ = try await probe.waits(HandsTiming.menu) {
            let own = try await probe.answer(button.outline).children.first, others = try await probe.answer(probe.desktop.openMenus)
            for node in [own].compactMap({ $0 }) + others {
                let outline = try await probe.answer(node.outline)
                guard outline.role == "AXMenu", !outline.children.isEmpty else { continue }
                menu = node
                return true
            }
            return false
        }
        return menu
    }

    /// Only the very title counts: nobody would see that it was another one.
    private func item(_ title: String, of menu: Desktop.Node) async throws -> Desktop.Node? {
        for item in try await probe.answer(menu.outline).children {
            let details = try await probe.answer(item.details)
            guard MenuPath.isSame(details.title, title) else { continue }
            guard details.isEnabled else { throw HandsFailure.dimmed }
            return item
        }
        return nil
    }

    /// With Esc, as somebody would. After a stop no key goes out any more, and then the menu is told itself: that undoes something and does nothing new.
    private func close(_ menu: Desktop.Node?, _ step: Step) async {
        guard menu != nil || loan.mac.isMenuOpen() else { return }  // or Esc would close the dialog around it
        let escape = InputPlanner.steps(for: .key(KeyChord(.named(.escape))), aim: Aim())
        do { try await InputRunner(gate: step.gate, sleep: InputRunner.exactSleep).run(escape) } catch {
            do { try menu?.dismiss() } catch {
                // It has closed by itself, as when the person clicks somewhere.
            }
        }
    }
}
