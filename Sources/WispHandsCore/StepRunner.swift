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
    private(set) var isActing = false
    let parts: HandsParts
    let now: @Sendable () -> ContinuousClock.Instant
    let limits: HandsLimits
    let stop: TaskStop
    let clock: TaskClock
    let settings: HandsSettings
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
    /// Whether they have copied something that a step of Wisp's has replaced.
    private var hasCopied = false
    private let clipboardBefore: Int
    /// Which app has come up by itself in the middle of what they were typing, and is behind again.
    let sentBack = SentBack()
    /// Where the step that is being carried out has typed the first part of its text.
    private(set) var typedInto: HandTarget?
    /// What the last step has opened, if that lies behind what the person has gone on with.
    var openedBehind: FrontApp?
    /// What the person has done meanwhile, as far as steps have to know it.
    var theirs: TheirDoing
    /// Whether the last replies ended because they use the window. Then Wisp says at once that it waits, and waits for longer.
    var isOftenDisturbed = false
    var memory = StepMemory()
    private var isWatching = false
    /// The last step that chose from a pop-up, as Claude wrote it, and what it came to.
    private var chosen: (command: HandCommand, meaning: HandCommand)?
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
        parts: HandsParts, settings: HandsSettings, limits: HandsLimits, stop: TaskStop, clock: TaskClock, canAct: Bool = true,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
        self.parts = parts
        self.now = now
        self.limits = limits
        self.settings = settings
        self.stop = stop
        self.clock = clock
        clipboardBefore = canAct ? parts.person.clipboard() : 0
        theirs = TheirDoing(at: now(), clipboard: clipboardBefore)
    }

    func checkGate() throws {
        try stop.gate.check()
    }

    /// Call it before the first step of each reply, with what Claude answers to.
    func begin(on look: ScreenLook) {
        if shown == nil { shown = look.list.app }
        mayHaveChangedTab = false
        screens = look.screens
        pictured = look.pictures.isEmpty && !look.isBlind ? nil : Set(look.pictures.map(\.screen.number))
        // An app that was busy just then says nothing about itself, and is still the one of the task.
        view = look.list.app ?? view
        (seen, needsLook, hasActed, movedAt) = (view, false, false, nil)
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
    /// - Parameter isDoubted: Whether it may come from a page that Claude has read, so that the person has to say yes to it.
    func run(_ step: HandStep, isDoubted: Bool = false) async throws {
        try checkGate()
        do { try await carryOut(step, isDoubted: isDoubted) } catch HandsFailure.gone {
            throw await parts.listing.sight() == .closed ? HandsFailure.windowClosed : .gone
        }
    }

    private func carryOut(_ step: HandStep, isDoubted: Bool) async throws {
        (lastPlace, typedInto) = (nil, nil)
        memory.stepBegins()
        try await rests()
        try await begins(with: step.command)
        if case let .wait(seconds) = step.command { return try await wait(seconds) }

        var cutter = StepParts()
        var left: HandStep? = step
        var isAllowed = !settings.askBeforeRisky, isDoubted = isDoubted && !isAllowed
        while let all = left {
            let first = try await aim(all, isFirst: all == step)
            let (part, rest) = isAllowed ? (all, nil) : cutter.next(of: all, in: first.context)
            if !isAllowed { try checkIsKnown(part, of: step, in: first.context) }
            let concern = isAllowed ? nil : concern(of: part, in: first.context)
            // One yes is for the whole step.
            isAllowed = isAllowed || concern != nil
            let asked = concern == nil ? step.command : part.command
            let hasSaidYes = concern.map { unusedYes?.holds(for: part.command, $0, in: first.context) ?? false } ?? false
            let isAsked = concern != nil && !hasSaidYes || isDoubted
            let question = isAsked ? RiskQuestion(concern, command: asked, aim: first, typed: memory.typed(before: first.context)) : nil
            isDoubted = false
            let last = try await ready(part, first, question, concern, isFirst: all == step)
            unusedYes = concern.map { UnusedYes(command: part.command, concern: $0, context: last.context) } ?? unusedYes
            let done = try await act(part, last, concern: concern, isFirst: all == step)
            if let concern { memory.allowed(concern, in: done.context) }
            left = rest
            guard rest != nil else { return }
            if case let .type(_, target?) = part.command { typedInto = target }
            // An app reacts to Return as to a key, and to letters more quickly.
            try await settle(.after(part.command.pressesReturn ? .key(KeyChord(.named(.enter))) : part.command))
        }
    }

    /// It can take a while until the first step may be done: an app has to show its page, or they have begun to talk to Wisp. Whoever has asked for the step a
    /// moment ago means whatever is there now.
    private func begins(with command: HandCommand) async throws {
        guard !isActing else { return }
        try await startActing()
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
        let command = chosen.flatMap { $0.command == written ? $0.meaning : nil } ?? written
        try await parts.settling.settle(.after(command))
        try checkGate()
        noteClipboard()
        // A wait can take long, and so can an app until it is open. Nobody knows who has brought up what comes up then.
        let isWait = if case .wait = command { true } else { false }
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

    func startActing() async throws {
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
        await parts.listing.judges(settings.askBeforeRisky)
        await parts.listing.taskBegins()
        await parts.hands.taskBegins(at: theirs.askedAt) { [weak self, sentBack] app, moment in
            sentBack.note(app, at: moment)
            Task { @MainActor in self?.tellWhatWentBack() }
        }
        await parts.settling.begin()
    }

    private func startWatching() throws {
        try parts.watcher.start { [stop] in stop.halt($0) }
        isWatching = true
    }

    private func stopWatching() {
        guard isWatching else { return }
        isWatching = false
        parts.watcher.stop()
    }

    // MARK: - Acting

    private func wait(_ seconds: Double?) async throws {
        await show(Aim(), for: .wait(seconds: seconds))
        // Without a number, settling after the step is the wait.
        if let seconds { try await Task.sleep(for: .seconds(seconds)) }
    }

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
                try await parts.hands.perform(command, aim: aim.with(theirHands), mayTakeFront: mayTakeFront, through: stop.gate)
            }
        } catch let error as NeedsHands {
            (memory, hasActed, begun, unusedYes) = before  // nothing of it has arrived anywhere
            throw error
        }
        memory.hasDone(meaning, in: aim.context)
        if meaning.mayBringSomethingUp { noteEnd() }
        if meaning.placesCursor { theirs = theirs.withCursor(isTheirs: false) }
        noteClipboard()
        isOftenDisturbed = false
        if meaning.mayBringSomethingUp { mayHaveChangedTab = true }
        if meaning.copies(on: aim.context) { hasCopied = true }
        parts.stage.waits(for: nil)
        await moveOn(to: effect, of: command, hasGoneOn: hasGoneOn)
        // They may also have gone on while it was opening.
        openedBehind = command.standsAlone && (!mayTakeFront || haveTouchedAnything) ? view : nil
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

    /// A yes is for what was asked about, and what has only now become risky was never asked about.
    private func isStillRight(_ step: HandStep, _ first: ActionContext, _ last: ActionContext, _ concern: Concern?) -> Bool {
        let now = settings.askBeforeRisky ? self.concern(of: step, in: last) : nil
        if let concern {
            guard now == concern, last.isSamePlace(as: first), last.hasSameFocus(as: first) else { return false }
            return (concern != .risk(.send) || last.hasSameDraft(as: first)) && isSameByTitle(last.showsSame(as: first), .yes)
        }
        return now == nil && (!step.command.hasPixel || last.isSameThing(as: first))
    }

    private func show(_ aim: Aim, for command: HandCommand) async {
        let stage = parts.stage
        await outcome(within: HandsTiming.flight) { await stage.approach(aim, for: command) }
    }

    // MARK: - Asking

    private func concern(of step: HandStep, in context: ActionContext) -> Concern? {
        let typed = memory.typed(before: context)
        if let risk = RiskJudge.risk(of: step, in: context, typed: typed) { return .risk(risk) }
        return memory.yes.missing(RiskJudge.changes(by: step.command, in: context, typed: typed), asked: settings.asked) {
            RiskJudge.thing(of: step.command, in: context, typed: typed)
        }.map(Concern.change)
    }

    /// Wisp cannot tell what it would do, so Claude has to say it, who sees the thing. That costs a look, and asks the person nothing.
    private func checkIsKnown(_ part: HandStep, of step: HandStep, in context: ActionContext) throws {
        guard step.risk == nil, !step.isSafe else { return }
        if RiskJudge.isUnknown(part.command, in: context) { throw HandsFailure.noName }
        if part.command.pressesReturn, context.line == nil, RiskJudge.isTerminal(context) { throw HandsFailure.unknownLine }
    }

    /// Returns after a yes. Meanwhile the task's time stands still, and Esc stops it as ever.
    private func ask(_ question: RiskQuestion) async throws {
        let hasGoneOn = await hasGoneOn()
        clock.pause()
        let stage = parts.stage
        let hands = parts.hands
        let answer = await outcome(within: limits.answer) { await stage.confirm(question) { await hands.comeForward() } }
        guard answer == true else {
            let reason: StopReason = answer == nil ? .unanswered : .declined
            // If the task was stopped in the meantime, that reason stays.
            stop.halt(reason)
            throw HandsStopped(reason: reason)
        }
        clock.start()
        // The click on it is no sign that they do something else, and what they did before it was no secret to them.
        theirs = theirs.answered(at: now(), hadGoneOn: hasGoneOn)
    }
}

extension Aim {
    var isInFront: Bool { (context.app?.sight ?? .inFront) == .inFront }

    func with(_ hands: TheirHands) -> Aim {
        var next = self
        next.theirHands = hands
        return next
    }
}
