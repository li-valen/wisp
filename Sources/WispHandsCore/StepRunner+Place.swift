// Where the task works on after a step: in the same app and window, or in what the step has brought up.
extension StepRunner {
    struct Begun {
        let at: ContinuousClock.Instant
        /// What the person had in front.
        let front: FrontApp?
        /// Whether that was another app than the one of the task, so that they get it back.
        let isElsewhere: Bool
    }

    /// Call it right before a step.
    func noteBegun(before command: HandCommand) async {
        guard command.mayBringSomethingUp else { return }
        let at = now(), front = await parts.listing.inFront()
        begun = Begun(at: at, front: front, isElsewhere: await isElsewhere(front, before: command))
    }

    /// Whoever has gone on with something else keeps the front, also when an app is opened. If the window of the task is gone, macOS has put
    /// something else in front, and not the person.
    private func isElsewhere(_ front: FrontApp?, before command: HandCommand) async -> Bool {
        if command.standsAlone { return ![.inFront, .closed].contains(await parts.listing.sight()) }
        guard let front, let view else { return false }
        return !front.isSame(as: view)
    }

    /// What was opened is where the task works from now on. Hands that do not say which process that is have it in front.
    func moveOn(to effect: HandsEffect, of command: HandCommand) async {
        needsLook = false
        switch effect {
        case .done where command.standsAlone: await work(in: await parts.listing.inFront()?.withoutWindow)
        case .done: break
        case let .opened(app): await work(in: FrontApp(name: "", bundleID: "", pid: app))
        case let .notInSight(app):
            needsLook = true
            await work(in: app.map { FrontApp(name: "", bundleID: "", pid: $0) })
        }
    }

    private func work(in app: FrontApp?) async {
        guard let app else { return }
        await parts.listing.work(in: app)
        view = await parts.listing.workplace() ?? view
    }

    /// Looks what the last step that may bring something up has brought up. Another app comes from the step, unless the person could have
    /// changed apps themselves: typing and moving the mouse cannot do that. Another window of the same app does as well, unless they were in
    /// that app since and touched something.
    /// - Parameter isWait: Whether it took long until now. Then nobody knows who has brought up another app, and Claude looks first.
    func follow(isWait: Bool = false) async {
        guard let begun, let view else { return }
        let age = begun.at.duration(to: now()), front = await parts.listing.inFront()
        // Nil in front: nobody can say, as while an app quits. Then everything stays.
        let hasChanged = front.map { front in begun.front.map { !front.isSame(as: $0) } ?? true } ?? false
        let isOurs = hasChanged && parts.person.sinceSwitch() > age + HandsTiming.before
        let isElsewhere = front.map { !$0.isSame(as: view) } ?? false
        if hasChanged, isElsewhere, !isOurs || isWait { needsLook = true }
        if let front, isOurs, isElsewhere {
            await parts.listing.work(in: front.withoutWindow)
        } else if isOurs || parts.person.sinceInput() >= age {
            await parts.listing.work(in: view.withoutWindow)
        } else if await !parts.listing.hasVisited(since: begun.at) {
            await parts.listing.work(in: view.withoutWindow)
        }
        if isOurs { await giveBack(begun, now: front) }
        self.view = await parts.listing.workplace() ?? view
    }

    /// Whether the task works in another window or app by now than it did.
    func hasMovedOn() async -> Bool {
        guard begun != nil, let before = view else { return false }
        await follow()
        return view.map { !$0.isSame(as: before) || $0.windowNumber != before.windowNumber } ?? false
    }

    /// They were in another app right before the step, so they get that back at once, also while they type. The next look asks from here on, or
    /// the moment in which the app of the task was in front would count as a visit of theirs.
    private func giveBack(_ begun: Begun, now front: FrontApp?) async {
        if begun.isElsewhere, let theirs = begun.front { await parts.hands.giveFront(to: theirs) }
        self.begun = Begun(at: now(), front: begun.isElsewhere ? begun.front : front, isElsewhere: begun.isElsewhere)
    }
}
