import CoreGraphics

/// Carries out the steps of one task, one after the other: aims, asks if the step is risky, shows it, acts.
@MainActor
final class StepRunner {
    /// Wisp cannot act at all, as without the permission. No other way that Claude could try would help, so the task ends.
    struct CannotStart: Error { let reason: any Error }

    /// Nothing of the step was done yet, and something is there that Claude has to see first. That is no failure.
    struct HasToLook: Error {
        /// Whether the person has used the window meanwhile. Otherwise another window or app has come up.
        var isTheirDoing = true
    }

    /// Where the last step acted. Nil when it had no place, such as a key.
    private(set) var lastPlace: CGPoint?
    /// The app and window that the task works in: what Claude saw, or what a step of this reply has led to since. Nil when that is not
    /// known.
    var view: FrontApp?
    /// Whether something was opened that is not there yet, or something has come up that Claude has not seen.
    var needsLook = false
    /// How many programs of Claude's this task has had, and how long they went on.
    var reflexes = (count: 0, corrected: 0, seconds: 0.0)
    private(set) var isActing = false
    let parts: HandsParts
    let now: @Sendable () -> ContinuousClock.Instant
    let limits: HandsLimits
    let stop: TaskStop
    let clock: TaskClock
    private(set) var settings: HandsSettings
    /// What they say in the middle of it.
    let words: TaskWords
    /// Whether a part of the step that is being carried out is done.
    private var isPartDone = false
    /// Every screen, as in the pictures Claude is looking at.
    private(set) var screens: [ScreenFrame] = []
    /// The numbers of those that Claude got a picture of this time. Nil if it knows them all, because nothing on them has changed.
    private(set) var pictured: Set<Int>?
    /// The app and window in that picture. A pixel only means something there, whatever a step has brought up since.
    private(set) var seen: FrontApp?
    /// Whether a step has done something since Claude looked. Titles may be different because of it.
    private(set) var hasActed = false
    /// When a step has failed because the window was called something else. Some pages change their title all the time, "Messenger" and "Anna
    /// messaged you", so that counts once in a task before the first step of a reply, and once after a yes. After that Claude has looked
    /// again, and the app decides.
    var doubts: Set<Doubt> = []
    enum Doubt { case firstStep, yes }
    /// How things were before the last step that may bring something up, or when Claude looked after it.
    var begun: Begun?
    /// When the task went on to another app or window than the one that Claude saw.
    var movedAt: ContinuousClock.Instant?
    /// The window that a step has brought up behind theirs, in the app that they use. Nobody but Wisp has been in it.
    var broughtUp: Int?
    /// What the window of the task showed when it was last Claude's to use, and whether the person has it show something else now.
    var shown: FrontApp?, isTabTheirs = false
    /// Whether a step since the last look can have changed that.
    var mayHaveChangedTab = false
    /// A yes to a step that could not be done then, because it needed their hands. Nothing of it has arrived anywhere.
    private var unusedYes: UnusedYes?
    /// What the step under way sets off, with the question turned off.
    private var unaskedRisk: Risk?
    /// Whether they have copied something that a step of Wisp's has replaced.
    private var hasCopied = false
    private let clipboardBefore: Int
    /// Which app has come up by itself in the middle of what they were typing, and is behind again.
    let sentBack = SentBack()
    /// Where the step that is being carried out has typed the first part of its text.
    private(set) var typedInto: HandTarget?
    /// What the last step has opened, if that lies behind what the person has gone on with.
    var openedBehind: OpenedBehind?
    /// What the person has done meanwhile, as far as steps have to know it.
    var theirs: TheirDoing
    /// Whether the last replies ended because they use the window. Then Wisp says at once that it waits, and waits for longer.
    var isOftenDisturbed = false
    var memory = StepMemory()
    private var isWatching = false
    /// Whether an app was asked to show what is in its windows.
    var hasAskedForPage = false
    /// Whether they have pressed or clicked something since Claude's picture and before anybody listened, so that nobody knows where that was.
    private(set) var hasUnheardInput = false
    /// Whether Claude can look once more and write new steps, or all of them are there from the start.
    var canLookAgain = true
    /// The last step that chose from a pop-up, as Claude wrote it, and what it came to.
    private var chosen: (command: HandCommand, meaning: HandCommand)?
    /// The last step whose target Claude has only named, as it was written and as it was done, and whether there was one since Claude looked.
    var numbered: (written: HandCommand, done: HandCommand)?, goesByNames = false
    /// What it has chosen from a list.
    var hasChosen: String?
    /// What it has typed into fields.
    var filled = FilledFields()
    /// What the list of the first turn still has to do, if the question went out without waiting for it.
    private var opening: Opening?

    struct Opening {
        /// Done once the numbers of the last task are forgotten.
        let isReady: Task<Void, Never>
        /// Says what was in front, when Claude had to do without the list.
        let late: EarlyList?
    }

    /// - Parameter canAct: Whether there can be a step at all. Without one, nothing is asked about the person.
    init(
        parts: HandsParts, settings: HandsSettings, limits: HandsLimits, stop: TaskStop, clock: TaskClock, words: TaskWords? = nil,
        canAct: Bool = true, now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
        self.parts = parts
        self.now = now
        self.limits = limits
        self.settings = settings
        self.stop = stop
        self.clock = clock
        self.words = words ?? TaskWords(rest: parts.rest)
        clipboardBefore = canAct ? parts.person.clipboard() : 0
        theirs = TheirDoing(at: now(), clipboard: clipboardBefore)
    }

    /// They have said something to the task, and want something else or something more now.
    func hears(_ later: HandsSettings) {
        settings = settings.adding(later)
        theirs = theirs.spoke(at: now(), asksToSee: later.showing == .atOnce)
    }

    /// Much may have changed: nothing is as Claude has seen it, and what was typed before may be sent.
    func didReflex() { (hasActed, needsLook, mayHaveChangedTab, isOftenDisturbed, filled) = (true, true, true, false, FilledFields()) }

    func checkGate() throws {
        try stop.gate.check()
    }

    /// Call it before the first step of each reply, with what Claude answers to.
    func begin(on look: ScreenLook) {
        if shown == nil { shown = look.list.app }
        openedBehind?.isSeen = true
        (mayHaveChangedTab, goesByNames, hasChosen, filled) = (false, false, nil, FilledFields())
        screens = look.screens
        pictured = look.pictures.isEmpty && !look.isBlind ? nil : Set(look.pictures.map(\.screen.number))
        // An app that was busy just then says nothing about itself, and is still the one of the task.
        view = look.list.app ?? view
        (seen, needsLook, hasActed, movedAt, hasUnheardInput) = (view, false, false, nil, false)
        theirs = theirs.seen(at: look.takenAt)
        beginsWithQuestion(at: look.takenAt)
        memory.saw(look.list)
    }

    /// What was in front when they asked. What comes up before the first step counts as well.
    private func beginsWithQuestion(at moment: ContinuousClock.Instant) {
        guard begun == nil, let view else { return }
        begun = Begun(at: moment, step: nil, front: view, isElsewhere: false, other: nil, isSeen: true)
    }

    /// The question has gone out before the reader was ready for it.
    func expect(_ opening: Opening) { self.opening = opening }

    /// Returns once numbers mean what they do in this task. Call it before anything is aimed at or listed again.
    func finishOpening() async {
        guard let opening else { return }
        self.opening = nil
        await opening.isReady.value
        guard view == nil, let late = opening.late else { return }
        let list = await late.finished()
        (view, seen) = (list.app, list.app)
        beginsWithQuestion(at: theirs.seenAt)
        memory.saw(list)
    }

    /// Returns once the step is carried out. The caller settles afterwards, so that trouble there does not count as a
    /// failed step: Claude would do it a second time.
    /// - Parameters:
    ///   - leave: Whether it may come from a page that Claude has read, so that it can only look, or the person has to say yes to it.
    ///   - isOnlyAsked: Whether they plainly only wanted to know something, so that nothing risky is meant.
    ///   - onlyLooks: Whether all that a part of it does is to look.
    /// - Returns: Whether they were asked because it may come from a page.
    @discardableResult
    func run(
        _ step: HandStep, after leave: StepLeave = .free, isOnlyAsked: Bool = false, onlyLooks: OnlyLooks = { _, _ in false }
    ) async throws -> Bool {
        try checkGate()
        do { return try await carryOut(step, after: leave, isOnlyAsked: isOnlyAsked, onlyLooks) } catch HandsFailure.gone {
            throw await parts.listing.sight() == .closed ? HandsFailure.windowClosed : .gone
        } catch is TheySpoke where isPartDone { throw HandsFailure.theySpoke }
    }

    typealias OnlyLooks = (HandCommand, ActionContext) -> Bool

    private func carryOut(_ written: HandStep, after leave: StepLeave, isOnlyAsked: Bool, _ onlyLooks: OnlyLooks) async throws -> Bool {
        (lastPlace, typedInto, isPartDone) = (nil, nil, false)
        memory.stepBegins()
        try await rests()
        try await begins(with: written.command)
        await asksForPage(before: written.command)
        let step = try await withNumber(written)
        if case let .wait(seconds) = step.command {
            try await wait(seconds)
            return false
        }

        var cutter = StepParts()
        var left: HandStep? = step
        let asks = settings.askBeforeRisky
        var isAllowed = false, hasAsked = false, isDoubted = leave == .doubted && asks
        while let all = left {
            let first = try await aim(all, isFirst: all == step), whole = all.holdingLines(in: first.context)
            if all == step, mayBeAnotherChat(for: step.command, in: first.context) { throw HasToLook(isTheirDoing: false) }
            // A name in a chat leads on to the message, so what comes behind it is aimed at anew also if nobody is asked.
            let (part, rest) = isAllowed || !asks && !RiskJudge.isRecipient(first.context) ? (whole, nil) : cutter.next(of: whole, in: first.context)
            if !isAllowed { try checkIsKnown(part, of: step, in: first.context) }
            let found = isAllowed ? nil : concern(of: part, in: first.context)
            if isOnlyAsked, found != nil { throw HandsFailure.onlyAsked }
            try checkIsSeen(found, in: first.context)
            let isLook = onlyLooks(part.command, first.context)
            if leave == .looking, !isLook { throw HandsFailure.onlyAsked }
            if !asks { try checkIsWanted(found) }
            // With the question turned off nobody is asked, but Wisp knows what it has done.
            let concern = asks ? found : nil
            unaskedRisk = concern == nil ? found.flatMap { risk(of: $0, in: first.context) } : nil
            // One yes is for the whole step.
            isAllowed = isAllowed || concern != nil
            let asked = concern == nil ? step.command : part.command
            let hasSaidYes = concern.map { unusedYes?.holds(for: part.command, $0, in: first.context) ?? false } ?? false
            let isInDoubt = isDoubted && !isLook, isAsked = concern != nil && !hasSaidYes || isInDoubt
            let question = isAsked ? RiskQuestion(concern, command: asked, aim: first, typed: memory.typed(before: first.context)) : nil
            (isDoubted, hasAsked) = (isDoubted && isLook, hasAsked || isInDoubt)
            let last = try await ready(part, first, question, concern, isFirst: all == step)
            unusedYes = concern.map { UnusedYes(command: part.command, concern: $0, context: last.context) } ?? unusedYes
            let done = try await act(part, last, concern: concern, isFirst: all == step)
            if let found { memory.allowed(found, in: done.context) }
            left = rest
            guard rest != nil else { return hasAsked }
            isPartDone = true
            if case let .type(_, target?) = part.command { typedInto = target }
            // An app reacts to Return as to a key, and to letters more quickly.
            try await settle(.after(part.command.pressesReturn ? .key(KeyChord(.named(.enter))) : part.command))
        }
        return hasAsked
    }

    /// It can take a while until the first step may be done: an app has to show its page, or they have begun to talk to Wisp. Whoever has asked for the step a
    /// moment ago means whatever is there now.
    private func begins(with command: HandCommand) async throws {
        guard !isActing else { return }
        try await startActing(with: command)
        if !ShortDoing.isOn, !command.standsAlone, try await makeRoom() { throw HasToLook() }
    }

    private func aim(_ step: HandStep, isFirst: Bool) async throws -> Aim {
        do { return try await aim(step.command) } catch let look as HasToLook {
            throw isFirst ? look : HandsFailure.focusLeft
        }
    }

    func settle(_ moment: SettleMoment) async throws {
        guard isActing else { return }
        guard case let .after(written) = moment else {
            try await parts.settling.settle(moment)
            return try checkGate()
        }
        let done = numbered.flatMap { $0.written == written ? $0.done : nil } ?? written
        let command = chosen.flatMap { $0.command == done ? $0.meaning : nil } ?? done
        let isWait = if case .wait = command { true } else { false }
        if isWait {
            try await words.cutting { [settling = parts.settling] in try await settling.settle(.after(command)) }
        } else {
            try await parts.settling.settle(.after(command))
        }
        try checkGate()
        noteClipboard()
        // A wait can take long, and so can an app until it is open. Nobody knows who has brought up what comes up then.
        if isWait || command.mayBringSomethingUp { await follow(isWait || command.standsAlone ? .afterWait : .afterStep) }
    }

    func end() async {
        stopWatching()
        parts.stage.waits(for: nil)
        guard isActing else { return }
        isActing = false
        await parts.settling.end()
        await parts.hands.taskEnds()
        if hasCopied, !settings.mayCopy, !theirs.clipboard.isTheirs, parts.person.clipboard() != clipboardBefore { parts.stage.hasReplacedClipboard() }
        await parts.listing.work(in: nil)
    }

    // MARK: - Watching for a stop

    /// - Parameter command: The first step, if that is known.
    func startActing(with command: HandCommand? = nil) async throws {
        guard !isActing else { return }
        do { try startWatching() } catch { throw CannotStart(reason: error) }
        isActing = true
        await finishOpening()
        try checkGate()
        await parts.stage.willAct()
        try checkGate()
        // Before anybody listens to the app or asks it for its page.
        let place = if let view { view } else { await parts.listing.inFront() }
        await parts.listing.work(in: place)
        await parts.listing.judges(settings.askBeforeRisky || !ShortDoing.isOn)
        if let command { await asksForPage(before: command) }
        await parts.hands.taskBegins(at: theirs.askedAt) { [weak self, sentBack] app, moment in
            sentBack.note(app, at: moment)
            Task { @MainActor in self?.tellWhatWentBack() }
        }
        await parts.settling.begin()
    }

    private func startWatching() throws {
        try parts.watcher.start { [stop] in stop.halt($0) }
        (isWatching, hasUnheardInput) = (true, parts.person.sinceInput() < theirs.seenAt.duration(to: now()))
    }

    private func stopWatching() {
        guard isWatching else { return }
        isWatching = false
        parts.watcher.stop()
    }

    // MARK: - Acting

    /// Returns where that was in the end: a step that needs the person's hands waits for them, and meanwhile things move.
    private func act(_ step: HandStep, _ first: Aim, concern: Concern?, isFirst: Bool) async throws -> Aim {
        let begin = now()
        var aim = first
        while true {
            do {
                if try await parts.rest.unlessOn(for: step.command, { try await perform(step.command, at: aim) }) != nil { return aim }
                try await rests()
            } catch is NeedsHands { try await waitForHands(since: begin, for: step.command, isInFront: aim.isInFront) }
            // To what is only opened, it makes no difference what they do there.
            if !step.command.standsAlone, await haveUsedWindow(since: begin) {
                (theirs, needsLook) = (theirs.withCursor(isTheirs: true), true)
                throw isFirst ? HasToLook() : HandsFailure.interrupted
            }
            aim = try await self.aim(step, isFirst: isFirst)
            // As after a yes: it may have taken a minute.
            guard isStillRight(step, first.context, aim.context, concern) else { throw HandsFailure.gone }
            lastPlace = aim.end ?? aim.point ?? lastPlace
        }
    }

    private func perform(_ command: HandCommand, at aim: Aim) async throws {
        try checkGate()
        let hasGoneOn = command.standsAlone ? await hasGoneOn() : false
        let before = (memory, hasActed, begun, unusedYes), mayTakeFront = mayTakeFront(for: command, isInFront: aim.isInFront, hasGoneOn: hasGoneOn)
        let meaning = command.meaning(in: aim.context)
        chosen = meaning == command ? nil : (command, meaning)
        let theirHands = await theirHands(for: meaning, in: aim.context, isInFront: aim.isInFront, hasGoneOn: hasGoneOn)
        await noteBegun(before: meaning, isElsewhere: command.standsAlone ? !mayTakeFront : nil, isBehind: !aim.isInFront, isInUse: theirHands.useWindow)
        // Noted first, because it may fail with half of the text typed.
        hasActed = true
        memory.willDo(meaning, in: aim.context)
        // From here on it may have been sent, also if it breaks off. Then they are asked anew.
        if !command.onlyLooks { unusedYes = nil }
        let effect: HandsEffect
        do {
            // Not while an app starts: Stop has to take a click then.
            effect = try await lending(mayTakeFront && !command.standsAlone, for: aim) {
                try await parts.hands.perform(command, aim: aim.with(theirHands, unaskedRisk), mayTakeFront: mayTakeFront, through: stop.gate)
            }
        } catch let error as NeedsHands {
            (memory, hasActed, begun, unusedYes) = before  // nothing of it has arrived anywhere
            throw error
        }
        memory.hasDone(meaning, in: aim.context)
        filled.note(command, in: aim.context)
        noteChoice(command, in: aim.context)
        if meaning.mayBringSomethingUp { noteEnd() }
        if meaning.placesCursor { theirs = theirs.withCursor(isTheirs: false) }
        noteClipboard()
        isOftenDisturbed = false
        if meaning.mayBringSomethingUp { mayHaveChangedTab = true }
        if meaning.copies(on: aim.context) { hasCopied = true }
        parts.stage.waits(for: nil)
        await moveOn(to: effect, of: command, hasGoneOn: hasGoneOn)
        // They may also have gone on while it was opening.
        openedBehind = command.standsAlone && (!mayTakeFront || haveTouchedAnything) ? view.map { OpenedBehind(app: $0) } : nil
    }

    /// Shows and asks. While the user thinks and the companion flies, things move, vanish or turn into something else, so it
    /// aims again right before acting. Looking is quick and safe to repeat. Acting is never repeated.
    /// - Parameter concern: What makes it risky, also if they have said yes to that already.
    private func ready(_ step: HandStep, _ first: Aim, _ question: RiskQuestion?, _ concern: Concern?, isFirst: Bool) async throws -> Aim {
        try await rests()  // nothing flies off or is asked in the middle of what they say
        if isFirst {
            // The title in the menu bar says nothing about where the app is.
            if case .menu = step.command {} else { lastPlace = first.end ?? first.point }
            var shown = first
            shown.isAskedAbout = question != nil
            await show(shown, for: step.command)
        }
        if let question { try await ask(question) }
        guard question != nil || step.command.hasTarget else { return first }

        let last = try await aim(step, isFirst: isFirst)
        guard isStillRight(step, first.context, last.context, concern) else { throw HandsFailure.gone }
        lastPlace = last.end ?? last.point ?? lastPlace
        // What was marked before the question may go now, and the ember is there already.
        if question != nil { await show(last, for: step.command) }
        return last
    }
}
