// Where the task works on after a step: in the same app and window, or in what has come up since.
extension StepRunner {
    /// How things were at one moment, to see later what has come up since.
    struct Begun {
        let at: ContinuousClock.Instant
        /// When the last step ended that can bring something up, or when it began, as long as it is not over. Nil if there was none yet.
        let step: ContinuousClock.Instant?
        /// What the person had in front.
        let front: FrontApp?
        /// Whether that was something else than the window of the task, so that they get it back.
        let isElsewhere: Bool
        /// The window that the app of the task named then, if that was another one than the task's: one that the person uses or has used.
        let other: Int?
        /// Whether Claude has looked at that moment. What comes up after it, Claude does not know.
        let isSeen: Bool

        func with(step: ContinuousClock.Instant?) -> Begun {
            Begun(at: at, step: step, front: front, isElsewhere: isElsewhere, other: other, isSeen: isSeen)
        }
    }

    /// Where another app comes from that is in front now.
    private enum Origin {
        /// It is the one from before, or nobody can say, as while an app quits.
        case nowhere
        case step
        /// Nobody has done anything that brings one up.
        case itself
        /// They could have changed apps themselves, or it cannot be told.
        case person
    }

    enum Moment {
        case afterStep, beforeStep, beforeLook
        /// It took long until now, as while an app opens. Whoever has brought something up, Claude looks first.
        case afterWait
    }

    // MARK: - Noting

    /// Call it right before a step.
    /// - Parameters:
    ///   - isElsewhere: Whether they have gone on with something else, if that is known. Otherwise what is in front says so.
    ///   - isBehind: Whether the window of the task is not in front. They may use another one of the same app then, and only then it can name another one.
    ///   - isInUse: Whether they write in that very window. Then it gets its keys back from whatever comes up.
    func noteBegun(before command: HandCommand, isElsewhere: Bool? = nil, isBehind: Bool = false, isInUse: Bool = false) async {
        guard command.mayBringSomethingUp else { return }
        begun = await noted(step: now(), isElsewhere: isElsewhere, isBehind: isBehind, isInUse: isInUse, isSeen: false)
    }

    /// Claude gets to see how things are now.
    func noteLook(isBehind: Bool) async {
        begun = await noted(step: begun?.step, isElsewhere: nil, isBehind: isBehind, isSeen: true)
    }

    private func noted(step: ContinuousClock.Instant?, isElsewhere: Bool?, isBehind: Bool, isInUse: Bool = false, isSeen: Bool) async -> Begun {
        let at = now(), front = await parts.listing.inFront(), named = await isBehind ? parts.listing.namedWindow() : nil
        return Begun(
            at: at, step: step, front: front,
            isElsewhere: isElsewhere ?? (isBehind || front.flatMap { front in view.map { !front.isSame(as: $0) } } ?? false),
            other: isInUse ? view?.windowNumber : named.flatMap { $0 == view?.windowNumber ? nil : $0 }, isSeen: isSeen
        )
    }

    /// The step is done. Some take a moment, and what it brings up can only come now.
    func noteEnd() { begun = begun.map { $0.with(step: $0.step.map { _ in now() }) } }

    // MARK: - What was opened

    struct OpenedBehind {
        let app: FrontApp
        /// Whether Claude has looked at it since.
        var isSeen = false
    }

    /// What was opened is where the task works from now on. Hands that do not say which process that is have it in front.
    /// - Parameter hasGoneOn: Whether the person has gone on with something else. If that is the very app, it is where they have put the cursor.
    func moveOn(to effect: HandsEffect, of command: HandCommand, hasGoneOn: Bool = false) async {
        needsLook = false
        switch effect {
        case .done where command.standsAlone: await work(in: await parts.listing.inFront()?.withoutWindow, hasGoneOn: hasGoneOn)
        case .done: break
        case let .opened(app, window):
            if !command.standsAlone { broughtUp = window }
            await work(in: FrontApp(name: "", bundleID: "", pid: app, windowNumber: window), hasGoneOn: hasGoneOn)
        case let .notInSight(app, window):
            await work(in: app.map { FrontApp(name: "", bundleID: "", pid: $0, windowNumber: window) }, hasGoneOn: hasGoneOn)
            needsLook = true
        }
    }

    /// The last thing that a step did was to open something, and that lies behind what the person has in front. If they have asked for it, it comes forward: at
    /// once for somebody who has touched nothing since, and once their hands rest for somebody who has only clicked or scrolled. Whoever has typed is in the
    /// middle of a text, and thinks about the next sentence when they pause. Otherwise they are told where it is.
    ///
    /// If Claude has looked at it and told them something, that was what they wanted, unless they have asked to see it. Then it stays where it is, and nobody
    /// speaks of it.
    /// - Returns: Whether it comes forward.
    @discardableResult
    func showWhatWasOpened() async -> Bool {
        guard let openedBehind, !(openedBehind.isSeen && settings.showing == .atTheEnd) else { return false }
        let app = openedBehind.app, sight = await parts.listing.sight()
        guard [.behind, .elsewhere, .hidden].contains(sight) else { return false }
        if sight == .behind, await mayShow(app) {
            await parts.hands.comeForward()
            return true
        }
        parts.stage.isOutOfSight(app.name, sight)
        return false
    }

    /// Not over a window of the very app that they are using, and never across desktops: that would move the whole screen.
    private func mayShow(_ app: FrontApp) async -> Bool {
        guard settings.showing != .never else { return false }
        if !haveTouchedAnything { return true }
        let isInTheirApp = await parts.listing.inFront()?.isSame(as: app) ?? false
        return !isInTheirApp && !haveTyped && parts.person.quiet() >= HandsTiming.rest
    }

    private func work(in app: FrontApp?, hasGoneOn: Bool) async {
        guard let app else { return }
        await parts.listing.work(in: app)
        view = await parts.listing.workplace() ?? view
        movedAt = now()
        let front = await parts.listing.inFront(), isTheirs = hasGoneOn && app.windowNumber == nil && front?.isSame(as: app) == true
        theirs = theirs.withCursor(isTheirs: isTheirs)
        needsLook = needsLook || isTheirs
        // It lies behind their own window of that app, and that is the one the app names by now.
        if app.windowNumber != nil { begun = await noted(step: begun?.step, isElsewhere: true, isBehind: true, isSeen: false) }
    }

    /// An element of the list can belong to the very app that the person uses, while the task works in another one by now. What it brings up there would
    /// have their keys, and only in the app of the task somebody gives them back. So the task goes there.
    /// - Returns: Whether it did.
    func goesBack(to app: FrontApp?) async -> Bool {
        guard let app, let view, !app.isSame(as: view), await parts.listing.inFront()?.isSame(as: app) == true else { return false }
        await parts.listing.work(in: app)
        self.view = await parts.listing.workplace() ?? app
        await noteLook(isBehind: parts.listing.sight() != .inFront)
        return true
    }

    // MARK: - What has come up

    /// Looks what has come up since the last step that can do that, or since Claude looked.
    /// - *Another app* comes from the step if it was there soon after it, unless the person could have changed apps themselves. One that comes later is
    ///   taken only when Claude is about to look, and only if nobody has touched anything: then nobody else uses the Mac.
    /// - *Another window of the same app* is taken, unless they were in that app since and pressed something that can bring one up, or the app has
    ///   named it all the time.
    func follow(_ moment: Moment = .afterStep) async {
        guard let begun, let view else { return }
        var front = await parts.listing.inFront()
        // It has gone back already, and is what the step has brought up all the same.
        if let back = sentBack.app(since: begun.at), origin(of: back, since: begun) == .step { front = back }
        var origin = origin(of: front, since: begun)
        while origin == .step, await hasJustCome(front, since: begun) {
            let before = front
            front = await parts.listing.inFront()
            origin = self.origin(of: front, since: begun)
            // They may have swiped on in the meantime, and macOS has to tell of that as well.
            guard let front, let before, !front.isSame(as: before) else { break }
        }
        if origin == .nowhere, await parts.listing.sight() == .inFront { return }
        let isElsewhere = front.map { !$0.isSame(as: view) } ?? false, named = await parts.listing.namedWindow()
        if let front, isElsewhere, await takes(origin, moment, begun) {
            await parts.listing.work(in: front.withoutWindow)
            movedAt = now()
        } else if await mayBeNew(named, origin, begun) {
            await parts.listing.work(in: view.withoutWindow)
            // It has come up in the very app that they use, and has their keys now.
            if !isElsewhere, let other = begun.other, let named, ![other, view.windowNumber].contains(named) {
                await parts.hands.giveFront(to: view.with(window: other))
            }
        }
        // A call or a reminder stays where they see it, also if it came in the very moment of a step.
        let kind = front.flatMap { ComingApps.kind(of: $0.name, $0.bundleID) }, isForThem = isElsewhere && (kind == .call || kind == .reminder)
        if origin == .step, !isForThem { await giveBack(begun, now: front) }
        self.view = await parts.listing.workplace() ?? view
        let isUnknown = isElsewhere && origin != .nowhere && (moment == .afterWait || origin != .step && !begun.isSeen)
        if isUnknown || begun.isSeen && hasMoved(from: view) { needsLook = true }
    }

    /// Not if a step has brought it up: then it is a part of the task.
    func tellWhatWentBack() {
        guard isActing, let begun, let app = sentBack.app(since: begun.at), origin(of: app, since: begun) != .step, let pid = app.pid else { return }
        parts.stage.wentBack(pid)
    }

    private func origin(of front: FrontApp?, since begun: Begun) -> Origin {
        guard let front, begun.front.map({ !front.isSame(as: $0) }) ?? true else { return .nowhere }
        // Something they did half a second before can still be what brings an app up, but not what they pressed to say yes.
        if mayHaveSwitched(since: max(begun.at - HandsTiming.before, theirs.spokeAt)) { return .person }
        guard let step = begun.step, step.duration(to: moment(of: front, since: begun)) <= HandsTiming.effect else { return .itself }
        return .step
    }

    /// When it came to the front, which was not in front before. macOS tells of that a moment later. Until then only the time before is known.
    private func moment(of front: FrontApp?, since begun: Begun) -> ContinuousClock.Instant {
        front?.since.flatMap { $0 >= begun.at ? $0 : nil } ?? now()
    }

    /// Whether it was there so shortly that macOS may still have to tell that the desktop has changed with it. Then this returns once it would have.
    private func hasJustCome(_ front: FrontApp?, since begun: Begun) async -> Bool {
        let rest = HandsTiming.desktop - moment(of: front, since: begun).duration(to: now())
        guard rest > .zero else { return false }
        await DesktopNews.arrive(within: rest)
        return true
    }

    private func takes(_ origin: Origin, _ moment: Moment, _ begun: Begun) async -> Bool {
        if origin == .step { return true }
        guard origin == .itself, [.afterWait, .beforeLook].contains(moment), areHandsOff(since: begun.at) else { return false }
        // Whoever has gone somewhere else may only be reading there, and then it is for them.
        guard !begun.isElsewhere || !haveTouchedAnything else { return false }
        // Once the window of the task is gone, macOS puts something else in front, and nobody has asked for that.
        return await parts.listing.sight() != .closed
    }

    /// Whether the window that the app of the task names now can come from the step.
    private func mayBeNew(_ named: Int?, _ origin: Origin, _ begun: Begun) async -> Bool {
        if let other = begun.other, named == other { return false }
        if origin == .step { return true }
        if !mayHaveSwitched(since: begun.at) { return true }
        return await !parts.listing.hasVisited(since: begun.at)
    }

    /// Typing, scrolling and moving the mouse bring nothing up.
    private func mayHaveSwitched(since moment: ContinuousClock.Instant) -> Bool { parts.person.sinceSwitch() <= moment.duration(to: now()) }

    private func areHandsOff(since moment: ContinuousClock.Instant) -> Bool {
        let person = parts.person
        return min(person.sinceInput(), person.sinceScroll(), person.sinceSwitch()) > moment.duration(to: now())
    }

    private func hasMoved(from before: FrontApp) -> Bool {
        guard let view else { return false }
        return !view.isSame(as: before) || view.windowNumber.map { $0 != before.windowNumber } ?? false
    }

    /// Whether the task works in another window or app by now than it did. Then the step has to be aimed anew. If it was written for something that Claude
    /// has not seen, or would land in another app, Claude looks first. An element of the list is found wherever its app is.
    func hasMovedOn(before command: HandCommand) async throws -> Bool {
        guard let begun, let before = view else { return false }
        await follow(.beforeStep)
        guard let view, hasMoved(from: before) else { return false }
        guard command.element == nil, begun.isSeen || !view.isSame(as: before) else { return true }
        needsLook = true
        throw HasToLook(isTheirDoing: false)
    }

    /// They were in something else right before the step, so they get that back at once, also while they type. The next look asks from here on, or
    /// the moment in which the app of the task was in front would count as a visit of theirs.
    private func giveBack(_ begun: Begun, now front: FrontApp?) async {
        if begun.isElsewhere, let theirs = begun.front { await parts.hands.giveFront(to: theirs) }
        self.begun = Begun(
            at: now(), step: begun.step, front: begun.isElsewhere ? begun.front : front, isElsewhere: begun.isElsewhere, other: begun.other,
            isSeen: begun.isSeen
        )
    }
}
