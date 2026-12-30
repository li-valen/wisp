// Getting along with the person at the Mac, who goes on with their own work.
extension StepRunner {
    /// Thrown when they kept using the window of the task for too long.
    struct WindowIsInUse: Error {}

    /// Between two looks at what they do.
    private static let betweenLooks: Duration = .milliseconds(200)

    // MARK: - What they are doing

    /// For `open` and `focus`, whether the app may come forward and stay there. For all others, whether their hands are at rest.
    func mayTakeFront(for command: HandCommand, isInFront: Bool, hasGoneOn: Bool) -> Bool {
        command.standsAlone ? [.atOnce, .ifTheyRest].contains(settings.showing) && !hasGoneOn : rested(for: command) >= Self.rest(for: command, isInFront: isInFront)
    }

    /// How long they have touched nothing that the step is in the way of.
    private func rested(for command: HandCommand) -> Duration { isBeside(command) ? parts.person.mouseQuiet() : parts.person.quiet() }

    /// Whether the wheel turns over something else than the window that they write in, such as the article beside the essay.
    func isBeside(_ command: HandCommand) -> Bool {
        guard case let .scroll(_, _, .pixel(pixel)?) = command, let window = view?.frame,
              let place = screens.lazy.compactMap({ $0.point(of: pixel) }).first else { return false }
        return !window.contains(place)
    }

    func theirHands(for command: HandCommand, in context: ActionContext, isInFront: Bool, hasGoneOn: Bool) async -> TheirHands {
        let hasInput = parts.person.sinceInput() < theirs.askedAt.duration(to: now())
        let mayUse = isInFront && command.mayBringSomethingUp && !command.standsAlone && !command.opensMenu(on: context) && hasInput
        let useWindow = mayUse ? await parts.listing.isUsed() : false
        return TheirHands(areWaiting: !hasGoneOn && settings.showing != .never, useWindow: useWindow, areBeside: isBeside(command))
    }

    /// How long they have to have touched nothing for this step. In the window in front a click only takes a moment, and somebody who watches may have a
    /// hand on the mouse.
    private static func rest(for command: HandCommand, isInFront: Bool) -> Duration {
        isInFront && command.isShortWithTheMouse ? HandsTiming.shortRest : HandsTiming.rest
    }

    /// Whether they have gone on with something else since the question. A window that lies over the one of the task is no sign of it if nobody has
    /// touched anything: then it has come up by itself.
    func hasGoneOn() async -> Bool {
        // In this order: what they did to ask lies only a few milliseconds before the question.
        let age = theirs.askedAt.duration(to: now())
        if parts.person.sinceUse() < age { return true }
        guard parts.person.sinceSwitch() < age else { return false }
        return ![.inFront, .closed].contains(await parts.listing.sight())
    }

    /// Whether they have done anything at all since the question. If not, nobody says that they did.
    var haveTouchedAnything: Bool {
        min(parts.person.sinceUse(), parts.person.sinceSwitch()) < theirs.askedAt.duration(to: now())
    }

    var haveTyped: Bool { parts.person.sinceTyping() < theirs.askedAt.duration(to: now()) }

    /// Whether they were in the window of the task since then and pressed or clicked something.
    func haveUsedWindow(since begin: ContinuousClock.Instant) async -> Bool {
        let age = begin.duration(to: now())
        guard parts.person.sinceInput() < age else { return false }
        if await parts.listing.isUsed() { return true }
        // Somebody who uses another window of the app is in it all the time.
        guard let front = await parts.listing.inFront(), let view, !front.isSame(as: view) else { return false }
        return await parts.listing.hasVisited(since: begin)
    }

    // MARK: - Waiting

    /// Returns once they do not talk to Wisp any more, nor have it do something in between. The task's time stands still meanwhile.
    /// - Throws: `TheySpoke` if that was for the task.
    func rests() async throws {
        guard parts.rest.isOn || parts.rest.breaksOff else { return }
        clock.pause()
        defer { clock.start() }
        try await parts.rest.isOver { try stop.gate.check() }
    }

    /// Call it before a step and before a look. If they use the very window that the task works in, it waits until they pause. After that Claude has
    /// to see what they did, and `needsLook` says so.
    /// - Returns: Whether they did.
    @discardableResult
    func makeRoom() async throws -> Bool {
        try await rests()
        // What they did before the task went on to this window was somewhere else.
        let person = parts.person, age = max(theirs.seenAt, movedAt ?? theirs.seenAt).duration(to: now()), sinceInput = person.sinceInput()
        guard min(sinceInput, person.sinceScroll()) < age else { return false }
        // Whoever they are typing for, it can be heard from here on that they want Wisp to stop.
        try await startActing()
        guard await parts.listing.isUsed() else { return await noteWhatTheyLeft() }
        if sinceInput < age { theirs = theirs.withCursor(isTheirs: true) }
        needsLook = true
        try await wait(for: .window, atMost: limits.patience, orThrow: WindowIsInUse()) {
            guard await parts.listing.isUsed() else { return .zero }
            return (isOftenDisturbed ? HandsTiming.longRest : HandsTiming.rest) - min(person.sinceInput(), person.sinceScroll())
        }
        return true
    }

    /// They were in the window, wrote something and went on. Nobody has to be waited for, but Claude has not seen it, and the cursor is where they left it.
    private func noteWhatTheyLeft() async -> Bool {
        guard await parts.listing.hasTyped(since: theirs.seenAt) else { return false }
        (theirs, needsLook) = (theirs.withCursor(isTheirs: true), true)
        return true
    }

    /// While Claude was thinking about the first step, nobody listened: they may have clicked on another chat or written half a sentence and gone on to
    /// something else, and many chats have one title for all of them. So before a message goes there Claude looks once more. That happens once in a task,
    /// because from then on it is known what they do in that window.
    func mayBeAnotherChat(for command: HandCommand, in context: ActionContext) -> Bool {
        hasUnheardInput && canLookAgain && !ShortDoing.isOn && (command.isTyping || command.pressesReturn) && RiskJudge.takesMessages(context)
    }

    /// For a step that they have asked for themselves a moment ago. It goes wherever their cursor and pointer are, so nobody has to look again. But no text comes
    /// into the middle of a word, and no click while they move the mouse.
    /// - Returns: Whether it had to wait for them.
    func letsThemFinish(before command: HandCommand) async throws -> Bool {
        let person = parts.person, age = theirs.askedAt.duration(to: now())
        guard !command.standsAlone, person.quiet() < age else { return false }
        try await startActing()
        if !isBeside(command), person.sinceInput() < age, await parts.listing.isUsed() {
            try await wait(for: .window, atMost: limits.patience, orThrow: WindowIsInUse()) {
                await parts.listing.isUsed() ? HandsTiming.rest - person.sinceInput() : .zero
            }
            return true
        }
        guard command.usesPointer, rested(for: command) < HandsTiming.shortRest else { return false }
        try await wait(for: .hands, atMost: limits.patience, orThrow: HandsFailure.mouseMoves) { HandsTiming.shortRest - rested(for: command) }
        return true
    }

    /// Returns once they have touched nothing for a second. If they go on for too long, the step fails, and Claude tries another way or asks them.
    /// - Parameter begin: When the step was tried first.
    func waitForHands(since begin: ContinuousClock.Instant, for command: HandCommand, isInFront: Bool) async throws {
        let age = begin.duration(to: now()), left = limits.patience - age, rest = Self.rest(for: command, isInFront: isInFront)
        let failure: HandsFailure = command.standsAlone ? .theirWindow : isInFront && rested(for: command) < HandsTiming.rest ? .mouseMoves : .onlyInFront
        if min(age, rested(for: command)) >= HandsTiming.noUse { throw failure }
        // Also if they rest already: a menu may be open, or Wisp's own panel has the keyboard. After a short rest the next move may be about to come.
        if rest == HandsTiming.rest || rested(for: command) >= rest { try await Task.sleep(for: Self.betweenLooks) }
        try await wait(for: .hands, atMost: left, since: begin, orThrow: failure) { rest - rested(for: command) }
    }

    /// The task's time stands still meanwhile. After a few seconds, or at once if this happens again and again, Wisp says what it waits for.
    private func wait(
        for wait: HandsWait, atMost limit: Duration, since: ContinuousClock.Instant? = nil, orThrow error: any Error, _ missing: () async -> Duration
    ) async throws {
        clock.pause()
        defer { clock.start() }
        let begin = now(), noted = since ?? begin
        while true {
            try checkGate()
            if parts.rest.breaksOff { throw TheySpoke() }
            guard begin.duration(to: now()) < limit else { throw error }
            let time = await missing()
            guard time > .zero else { break }
            if isOftenDisturbed || noted.duration(to: now()) >= HandsTiming.waitNote { parts.stage.waits(for: wait) }
            try await Task.sleep(for: min(time, Self.betweenLooks))
        }
        // With somebody who comes between all the time it stays, until a step has worked.
        if !isOftenDisturbed { parts.stage.waits(for: nil) }
    }

    /// Wisp's own windows let everything through while a step may use the real mouse and keyboard.
    func lending<Value>(_ isLending: Bool, for aim: Aim, _ step: () async throws -> Value) async throws -> Value {
        guard isLending else { return try await step() }
        await parts.stage.lends(true, for: aim)
        do {
            let value = try await step()
            await parts.stage.lends(false, for: aim)
            return value
        } catch {
            await parts.stage.lends(false, for: aim)
            throw error
        }
    }

    // MARK: - What is theirs

    /// Every look but the first.
    /// - Parameter hasUsed: Whether they have used the window since the look before. A page can change its title by itself, and so can a step.
    func noteTab(in app: FrontApp?, hasUsed: Bool) {
        guard let app else { return }
        let isSameWindow = shown.map { $0.isIn(sameWindowAs: app) } ?? false, isSame = shown.map(app.mayShowSame) ?? true
        isTabTheirs = isSameWindow && !isSame && (isTabTheirs || hasUsed && !mayHaveChangedTab)
        if !isTabTheirs { shown = app }
    }

    /// The task is in its own tab again, and theirs is none of its business.
    func staysInTab(_ app: FrontApp?) {
        (isTabTheirs, shown) = (false, app ?? shown)
        theirs = theirs.withCursor(isTheirs: false)
    }

    /// A text without a target goes to wherever the cursor is, and the clipboard holds whatever was copied last.
    func checkIsOurs(_ command: HandCommand, _ context: ActionContext) throws {
        if isTabTheirs, command.changesTab(on: context) { throw HandsFailure.theirTab }
        if theirs.isCursorTheirs, command.goesToCursor(on: context) { throw HandsFailure.theirCursor }
        noteClipboard()
        if theirs.clipboard.isTheirs, command.usesClipboard(on: context) { throw HandsFailure.theirClipboard }
        // Whoever goes on working may be about to paste what they have copied before they asked. Nobody can look at it or keep it for them: for that macOS asks.
        if !settings.mayCopy, haveTouchedAnything, command.copies(on: context) { throw HandsFailure.theirClipboard }
    }

    /// Before a step, right after it and once the screen has settled: the less time lies in between, the surer it is who has copied something.
    func noteClipboard() {
        let person = parts.person
        theirs = theirs.found(person.clipboard(), at: now(), sinceInput: min(person.sinceInput(), person.sinceCopied()))
    }
}

extension HandCommand {
    /// A menu that stays open until something is chosen from it. It would close if their window got its keys back.
    fileprivate func opensMenu(on context: ActionContext) -> Bool {
        guard case let .click(_, kind) = self else { return false }
        return kind == .right || context.kind == .popup
    }

    /// Whether it does something where the cursor is.
    func goesToCursor(on context: ActionContext) -> Bool {
        switch self {
        case let .type(_, target): return target == nil
        case let .key(chord, _): return chord.goesToCursor
        case let .menu(titles): return PasteItem.isPaste(title: titles.last ?? "", letter: context.letter)
        case .click, .scroll, .drag, .open, .focus, .wait, .done: return false
        }
    }

    /// Whether the cursor is where Wisp has put it afterwards. Opening an app leaves it where it was.
    var placesCursor: Bool {
        switch self {
        case .click, .drag: return true
        case let .type(_, target): return target != nil
        case let .key(chord, _): return chord.placesCursor
        case .scroll, .menu, .open, .focus, .wait, .done: return false
        }
    }

    /// Whether the mouse is needed for a moment only, if at all.
    var isShortWithTheMouse: Bool {
        switch self {
        case .click, .scroll, .type: return true
        case .drag, .key, .menu, .open, .focus, .wait, .done: return false
        }
    }

    /// Whether it acts at a place on the screen, with the mouse if that is in front.
    var usesPointer: Bool {
        switch self {
        case .click, .scroll, .drag: return true
        case .type, .key, .menu, .open, .focus, .wait, .done: return false
        }
    }

    func usesClipboard(on context: ActionContext) -> Bool {
        if case let .key(chord, _) = self { return chord.usesClipboard("cxv") }
        return itemTitle(on: context).map { PasteItem.isPaste(title: $0, letter: context.letter) || PasteItem.isCopy(title: $0, letter: context.letter) } ?? false
    }

    /// Whether it puts something else on the clipboard.
    func copies(on context: ActionContext) -> Bool {
        if case let .key(chord, _) = self { return chord.usesClipboard("cx") }
        return itemTitle(on: context).map { PasteItem.isCopy(title: $0, letter: context.letter) } ?? false
    }

    private func itemTitle(on context: ActionContext) -> String? {
        switch self {
        case let .menu(titles): return titles.last ?? ""
        case .click where context.kind == .item: return context.name
        case .click, .key, .type, .scroll, .drag, .open, .focus, .wait, .done: return nil
        }
    }

    private static func isAddressBar(_ context: ActionContext) -> Bool { RiskJudge.isBrowser(context) && RiskJudge.isSearch(context) }

    /// Whether it shows something else in the window, or closes what is there.
    func changesTab(on context: ActionContext) -> Bool {
        switch self {
        case .click: return context.kind == .tab
        case let .key(chord, _): return chord.changesTab || chord.mayPress && Self.isAddressBar(context)
        case let .type(text, _): return Self.isAddressBar(context) && text.contains(where: \.isNewline)
        case .scroll, .drag, .menu, .open, .focus, .wait, .done: return false
        }
    }
}

extension KeyChord {
    fileprivate func usesClipboard(_ letters: String) -> Bool {
        guard modifiers.contains(.command), modifiers.isSubset(of: [.command, .shift, .option]), case let .character(letter) = key else { return false }
        return letters.contains(letter)
    }

    /// cmd+1 to 9, cmd+t, cmd+w, cmd+l, cmd+[ and ], and ctrl+tab.
    fileprivate var changesTab: Bool {
        switch key {
        case let .character(letter): return modifiers.contains(.command) && !modifiers.contains(.control) && "123456789twr[]".contains(letter)
        case let .named(key): return key == .tab && modifiers.contains(.control) || [.left, .right].contains(key) && modifiers == [.command, .option]
        }
    }

    var goesToCursor: Bool {
        if modifiers.contains(.control) { return false }
        guard !modifiers.contains(.command) else { return [.character("v"), .character("x"), .named(.delete)].contains(key) }
        switch key {
        case .character: return true
        case let .named(key): return [.enter, .tab, .space, .delete, .forwardDelete, .left, .right, .up, .down].contains(key)
        }
    }

    fileprivate var placesCursor: Bool {
        if case .named(.home) = key { return true }
        if case .named(.end) = key { return true }
        guard modifiers.contains(.command) else { return false }
        return [.character("a"), .named(.left), .named(.right), .named(.up), .named(.down)].contains(key)
    }
}
