// Where the task works on after a step: in the same app and window, or in what the step has brought up.
extension StepRunner {
    struct Begun {
        let at: ContinuousClock.Instant
        /// What the person had in front.
        let front: FrontApp?
        /// Whether that was something else than the window of the task, so that they get it back.
        let isElsewhere: Bool
        /// The window that the app of the task named then, if that was another one than the task's: one that the person uses or has used.
        let other: Int?
    }

    /// Call it right before a step.
    /// - Parameters:
    ///   - isElsewhere: Whether they have gone on with something else, if that is known. Otherwise what is in front says so.
    ///   - isBehind: Whether the window of the task is not in front. They may use another one of the same app then, and only then it can name another one.
    func noteBegun(before command: HandCommand, isElsewhere: Bool? = nil, isBehind: Bool = false) async {
        guard command.mayBringSomethingUp else { return }
        let at = now(), front = await parts.listing.inFront(), named = await isBehind ? parts.listing.namedWindow() : nil
        begun = Begun(
            at: at, front: front, isElsewhere: isElsewhere ?? (isBehind || front.flatMap { front in view.map { !front.isSame(as: $0) } } ?? false),
            other: named.flatMap { $0 == view?.windowNumber ? nil : $0 }
        )
    }

    /// What was opened is where the task works from now on. Hands that do not say which process that is have it in front.
    func moveOn(to effect: HandsEffect, of command: HandCommand) async {
        needsLook = false
        switch effect {
        case .done where command.standsAlone: await work(in: await parts.listing.inFront()?.withoutWindow)
        case .done: break
        case let .opened(app, window):
            await work(in: FrontApp(name: "", bundleID: "", pid: app, windowNumber: window))
            // It lies behind their own window of that app, and that is the one the app names by now.
            if window != nil { begun = nil }
        case let .notInSight(app, window):
            await work(in: app.map { FrontApp(name: "", bundleID: "", pid: $0, windowNumber: window) })
            needsLook = true
        }
    }

    private func work(in app: FrontApp?) async {
        guard let app else { return }
        await parts.listing.work(in: app)
        view = await parts.listing.workplace() ?? view
        theirs = theirs.withCursor(isTheirs: false)
    }

    /// Looks what the last step that may bring something up has brought up. Another app comes from the step, unless the person could have
    /// changed apps themselves: typing and moving the mouse cannot do that. Another window of the same app does as well, unless they were in
    /// that app since and touched something, or the app has named it all the time.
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
        } else if await mayBeNew(begun, isOurs: isOurs, age: age) {
            await parts.listing.work(in: view.withoutWindow)
        }
        if isOurs { await giveBack(begun, now: front) }
        self.view = await parts.listing.workplace() ?? view
    }

    /// Whether the window that the app of the task names now can come from the step.
    private func mayBeNew(_ begun: Begun, isOurs: Bool, age: Duration) async -> Bool {
        if let other = begun.other, await parts.listing.namedWindow() == other { return false }
        if isOurs || parts.person.sinceInput() >= age { return true }
        return await !parts.listing.hasVisited(since: begun.at)
    }

    /// Whether the task works in another window or app by now than it did.
    func hasMovedOn() async -> Bool {
        guard begun != nil, let before = view else { return false }
        await follow()
        return view.map { !$0.isSame(as: before) || $0.windowNumber != before.windowNumber } ?? false
    }

    /// They were in something else right before the step, so they get that back at once, also while they type. The next look asks from here on, or
    /// the moment in which the app of the task was in front would count as a visit of theirs.
    private func giveBack(_ begun: Begun, now front: FrontApp?) async {
        if begun.isElsewhere, let theirs = begun.front { await parts.hands.giveFront(to: theirs) }
        self.begun = Begun(at: now(), front: begun.isElsewhere ? begun.front : front, isElsewhere: begun.isElsewhere, other: begun.other)
    }
}
