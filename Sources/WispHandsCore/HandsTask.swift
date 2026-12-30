import CoreGraphics
import HeadStartCore

/// One request from the first look to the outcome, turn by turn. What was typed and said is gone with it.
@MainActor
final class HandsTask {
    let stop: TaskStop
    private let parts: HandsParts
    private let limits: HandsLimits
    private let mark: StepMark
    private let canAct: Bool
    private let looksAhead: Bool, catchesExcuses: Bool
    /// Also once they have asked for it in the middle of the task.
    private var mayReflex: Bool, solving: SolvingHelp?
    /// What Claude hears of solvers once a game is in front, whatever they have called it.
    private let solvingOnceSeen: SolvingHelp?
    /// The pages that Claude reads for this answer.
    private let reading: TaskReading
    private let openConnection: @MainActor () -> Void
    private let clock: TaskClock
    private let runner: StepRunner
    private let words: TaskWords
    private var work: Task<HandsOutcome, Error>?
    /// Tells the reader what numbers mean in this task. Nobody waits for it but the first step.
    private var opening: Task<Void, Never>?

    init(
        parts: HandsParts, settings: HandsSettings, limits: HandsLimits, mark: StepMark, canAct: Bool, reading: TaskReading,
        openConnection: @escaping @MainActor () -> Void = {}
    ) {
        (looksAhead, self.openConnection) = (settings.looksAhead, openConnection)
        (mayReflex, catchesExcuses) = (canAct && settings.mayReflex, canAct && settings.catchesExcuses)
        (solving, solvingOnceSeen) = canAct ? (settings.solving, settings.solvingOnceSeen) : (nil, nil)
        self.parts = parts
        self.reading = reading
        self.limits = limits
        self.mark = mark
        self.canAct = canAct
        stop = TaskStop(gate: InputGate(poster: parts.poster, rest: parts.rest))
        clock = TaskClock(limit: limits.time, stop: stop)
        words = TaskWords(rest: parts.rest)
        runner = StepRunner(parts: parts, settings: settings, limits: limits, stop: stop, clock: clock, words: words, canAct: canAct)
    }

    var isActing: Bool { runner.isActing }

    /// They say something to it. False if it has not begun to act, or is over: then it is no part of it.
    func hear(_ theirs: TheirWords, _ settings: HandsSettings, canWait: Bool) -> Bool {
        guard isActing, words.hear(theirs, canWait: canWait) else { return false }
        runner.hears(settings)
        mayReflex = mayReflex || canAct && settings.mayReflex
        solving = solving ?? (canAct ? settings.solving : nil)
        reading.hears(theirs.text)
        clock.startAnew()
        return true
    }

    /// `list` is one that was read ahead of time, and `takenAt` the moment that it and the pictures show.
    func begin(
        _ request: String, pictures: [HandsPicture], list: EarlyList?, takenAt: ContinuousClock.Instant, after earlier: HandsTask?
    ) -> Task<HandsOutcome, Error> {
        let work = Task {
            // Both use the same watcher and listeners, so the earlier task has to be done with them.
            await earlier?.isOver()
            return try await run(request, look: { try await firstLook(pictures, list, takenAt, after: earlier?.opening) })
        }
        self.work = work
        stop.cancels(work)
        return work
    }

    /// Returns once nothing of it is left running.
    func isOver() async {
        _ = await work?.result
    }

    private func run(
        _ request: String, look: () async throws -> ScreenLook
    ) async throws -> HandsOutcome {
        clock.start()
        let result: Result<HandsOutcome, Error>
        do {
            let outcome = try await takeTurns(request, on: try await look())
            switch outcome {
            case .answered, .done: await runner.showWhatWasOpened()
            case .stopped, .gaveUp: break
            }
            result = .success(outcome)
        } catch {
            result = .failure(error)
        }
        let reason = stop.gate.stopReason
        await end()
        if let error = stop.releaseError { throw error }
        switch result {
        case let .success(outcome): return outcome
        case .failure where clock.isOver: return .gaveUp(.time)
        case let .failure(error) where error is StepRunner.WindowIsInUse && reason == nil: return .gaveUp(.busy)
        case let .failure(error):
            // After a stop, every error is only a sign of it.
            guard let reason else { throw error }
            return .stopped(reason)
        }
    }

    private func end() async {
        clock.pause()
        stop.shut(.app)
        await runner.end()
    }

    // MARK: - Turns

    private func takeTurns(_ request: String, on first: ScreenLook) async throws -> HandsOutcome {
        defer { words.close() }
        var (look, tally) = (first, TurnTally(limits))
        var results: [StepResult] = [], earlier: [TurnRecord] = [], said: [TheirWords] = []
        var reflex: ReflexReport?
        // Only the first reply can be an excuse. What Claude says once it has read or done something is a report, and nobody may lose that.
        var isSecondTry = false
        while true {
            try stop.gate.check()
            if words.areNew { (said, tally) = (said + words.take(), tally.anew) }
            var turn = HandsTurn(
                number: tally.number, request: request, look: look, results: results, earlier: earlier, isAgain: tally.isAgain, isSecondTry: isSecondTry, said: said
            )
            if solving == nil, turn.number > 1, let title = look.list.app?.window, SolverWords.isGame(title) { solving = solvingOnceSeen }
            (turn.mayReflex, turn.solving, turn.reflex) = (mayReflex, solving, reflex)
            let ending = ReplyEnding(), overlap = overlap(on: look.screens, after: ending)
            defer { overlap.stop() }
            let player = ReplyPlayer(
                brain: parts.brain, stage: parts.stage, runner: runner, stepLimit: limits.stepsPerTurn, mark: mark, canAct: canAct,
                reading: reading, overlap: overlap, ending: ending, net: catchesExcuses && turn.number == 1 ? AnswerNet(for: reading.words) : nil
            )
            runner.begin(on: look)
            reading.saw(look)
            let outcome = try await words.during { try await player.play(turn) } orElse: { player.breaksOff() }
            if let outcome, !words.areNew { return outcome }

            if let limit = tally.ends(player, isBrokenOff: words.areNew) { return .gaveUp(limit) }
            runner.isOftenDisturbed = tally.isDisturbed
            isSecondTry = player.isExcuse
            let isUnheard = player.isUnheard, keepsLook = isSecondTry || (isUnheard ? turn.hasOnlyRead : player.hasOnlyRead)
            if !isUnheard {
                (results, said, reflex) = (player.results, [], player.reflex)
                earlier += [HandsPrompt.record(of: turn, reply: player.text)]
            }
            // Reading changes nothing, so the pictures and the numbers in the list are still right.
            if !keepsLook {
                look = try await overlap.nextLook()
                if tally.goesInCircles(player.commands, look), !words.areNew { return .gaveUp(.circles) }
            }
            if let wish = player.wish { results = results.bringing(await reading.answer(to: wish, on: look, isActing: runner.isActing)) }
        }
    }

    // MARK: - Looking

    /// Never waits for a list that is still being read: the reader does one thing after the other, so telling it anything would wait as well.
    /// Most questions need no step, and the first step waits.
    private func firstLook(
        _ pictures: [HandsPicture], _ early: EarlyList?, _ takenAt: ContinuousClock.Instant, after earlier: Task<Void, Never>?
    ) async throws -> ScreenLook {
        opening = earlier
        guard canAct else { return .withoutList(pictures) }
        if let early {
            let look = early.look(with: pictures, takenAt: takenAt), isHere = early.list != nil
            let ready = Task { [listing = parts.listing] in
                // The one before may not have come through yet, and must not be the last to say what numbers mean.
                await earlier?.value
                // What is not here yet has no numbers that Claude could use, and those of the last task are over.
                if isHere { await listing.adopt(look.list) } else { await listing.begin() }
            }
            opening = ready
            runner.expect(StepRunner.Opening(isReady: ready, late: isHere ? nil : early))
            return look
        }
        await earlier?.value
        await parts.listing.begin()
        return ScreenLook(pictures: pictures, screens: pictures.map(\.screen), list: try await parts.listing.read(), takenAt: takenAt)
    }

    /// For the look after one turn: settles and looks, and with the setting both at once where that is safe.
    private func overlap(on screens: [ScreenFrame], after ending: ReplyEnding) -> TurnOverlap<ScreenLook> {
        let clock = SystemClock()
        let (settling, listing, runner) = (parts.settling, parts.listing, runner)
        return TurnOverlap(
            isOn: looksAhead, clock: clock, settle: { try await runner.settlesAtTheEnd(isWait: ending.isWait) },
            lastChange: { await settling.lastChange().map(clock.moment(of:)) },
            look: { [self] in try await lookAgain(on: screens) },
            adopt: { await listing.adopt($0.list) }, openConnection: openConnection
        )
    }

    /// Takes only the pictures of the screens in use: each one costs time and tokens. The first one is taken together with the
    /// list, before that can say where the front window is, because the guess is mostly right.
    private func lookAgain(on screens: [ScreenFrame]) async throws -> ScreenLook {
        try stop.gate.check()
        await runner.finishOpening()
        // Nobody wants to be looked at in the middle of a word.
        let hasUsed = try await runner.makeRoom()
        // A link takes longer to bring up the browser than a step waits, and longer than a look sometimes.
        await runner.follow(.beforeLook)
        let takenAt = ContinuousClock.now, isInFront = await parts.listing.sight() == .inFront
        await runner.noteLook(isBehind: !isInFront)
        let ahead = isInFront ? try await lookInFront(on: screens, at: takenAt) : nil
        var look = if let ahead { ahead } else { try await lookBehind(on: screens, at: takenAt) }
        runner.noteTab(in: look.list.app, hasUsed: hasUsed)
        // They have put another tab in front. Where the browser lets it, the task goes on in its own one behind that.
        if runner.isTabTheirs, await parts.listing.staysInTab() {
            await runner.noteLook(isBehind: true)
            look = try await lookBehind(on: screens, at: takenAt)
            runner.staysInTab(look.list.app)
        }
        look.isTabTheirs = runner.isTabTheirs
        return look
    }

    /// Nil if something else is in front by the time the pictures are there. They could show that, and are thrown away.
    private func lookInFront(on screens: [ScreenFrame], at takenAt: ContinuousClock.Instant) async throws -> ScreenLook? {
        let (listing, camera) = (parts.listing, parts.pictures), acted = screens.number(at: runner.lastPlace)
        let guess = acted ?? screens.number(at: runner.view?.frame?.middle) ?? screens.first?.number
        async let reading = listing.preview(isNew: false)
        async let taking = camera.pictures(of: guess)
        let (list, guessed) = try await (reading, taking)

        var pictures = guessed
        let inFront = screens.number(at: list.app?.frame?.middle ?? list.elements.first?.frame.middle)
        // An app that says nothing could be on any of them.
        let wanted = inFront.map { [acted, $0].compactMap { $0 } } ?? screens.map(\.number)
        for number in Set(wanted).subtracting([guess].compactMap { $0 }).sorted() {
            pictures += try await camera.pictures(of: number)
        }
        guard (list.app?.sight ?? .inFront) == .inFront, await listing.sight() == .inFront else { return nil }
        // A guess that was wrong only costs tokens.
        let needed = pictures.filter { wanted.isEmpty || wanted.contains($0.screen.number) }
        return noting(ScreenLook(pictures: needed, screens: screens.updated(from: pictures), list: list, takenAt: takenAt))
    }

    /// The person has something else in front. That is none of Claude's business: it gets the window of the task alone, if anybody can see that. The
    /// list comes first, because it waits until a page is quiet.
    private func lookBehind(on screens: [ScreenFrame], at takenAt: ContinuousClock.Instant) async throws -> ScreenLook {
        try await parts.pictures.isStillAllowed()
        let canBeSeen = await parts.listing.canBeSeen()
        let list = try await parts.listing.preview(isNew: false)
        var pictures: [HandsPicture] = []
        if canBeSeen, let number = screens.number(at: list.app?.frame?.middle), let window = list.app?.windowNumber {
            pictures = try await parts.pictures.pictures(of: number, only: window)
        }
        var look = noting(ScreenLook(pictures: pictures, screens: screens.updated(from: pictures), list: list, takenAt: takenAt))
        look.isBlind = pictures.isEmpty
        return look
    }

    /// With what the person has done meanwhile.
    private func noting(_ look: ScreenLook) -> ScreenLook {
        var look = look
        (look.isCursorTheirs, look.isTheirDoing) = (runner.theirs.isCursorTheirs, runner.haveTouchedAnything)
        return look
    }
}

private extension CGRect {
    var middle: CGPoint { CGPoint(x: midX, y: midY) }
}

private extension [ScreenFrame] {
    func number(at place: CGPoint?) -> Int? {
        place.flatMap { place in first { $0.frame.contains(place) }?.number }
    }

    /// Claude's pixels are those of the newest picture, whose size may have changed with the display settings.
    func updated(from pictures: [HandsPicture]) -> [ScreenFrame] {
        map { screen in pictures.first { $0.screen.number == screen.number }?.screen ?? screen }
    }
}
