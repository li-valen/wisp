import CoreGraphics

/// One request from the first look to the outcome, turn by turn. What was typed and said is gone with it.
@MainActor
final class HandsTask {
    let stop: TaskStop
    private let parts: HandsParts
    private let limits: HandsLimits
    private let mark: StepMark
    private let clock: TaskClock
    private let runner: StepRunner
    private var work: Task<HandsOutcome, Error>?

    init(parts: HandsParts, settings: HandsSettings, limits: HandsLimits, mark: StepMark) {
        self.parts = parts
        self.limits = limits
        self.mark = mark
        stop = TaskStop(gate: InputGate(poster: parts.poster))
        clock = TaskClock(limit: limits.time, stop: stop)
        runner = StepRunner(parts: parts, settings: settings, stop: stop, clock: clock)
    }

    var isActing: Bool { runner.isActing }

    /// `list` is one that was read ahead of time.
    func begin(
        _ request: String, pictures: [HandsPicture], list: Task<ElementList, Error>?, after earlier: HandsTask?
    ) -> Task<HandsOutcome, Error> {
        let work = Task {
            // Both use the same watcher and listeners, so the earlier task has to be done with them.
            await earlier?.isOver()
            return try await run(request, pictures: pictures, list: list)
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
        _ request: String, pictures: [HandsPicture], list: Task<ElementList, Error>?
    ) async throws -> HandsOutcome {
        clock.start()
        let result: Result<HandsOutcome, Error>
        do {
            result = .success(try await takeTurns(request, on: try await firstLook(pictures, list)))
        } catch {
            result = .failure(error)
        }
        let reason = stop.gate.stopReason
        await end()
        if let error = stop.releaseError { throw error }
        switch result {
        case let .success(outcome): return outcome
        case .failure where clock.isOver: return .gaveUp(.time)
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
        var look = first
        var results: [StepResult] = []
        var earlier: [TurnRecord] = []
        var failedInARow = 0
        for number in 1...max(limits.turns, 1) {
            try stop.gate.check()
            let turn = HandsTurn(number: number, request: request, look: look, results: results, earlier: earlier)
            let player = ReplyPlayer(
                brain: parts.brain, stage: parts.stage, runner: runner, stepLimit: limits.stepsPerTurn, mark: mark
            )
            runner.screens = look.screens
            if let outcome = try await player.play(turn) { return outcome }

            failedInARow = player.hasFailed ? failedInARow + 1 : 0
            if failedInARow >= limits.failedTurnsInARow { return .gaveUp(.failures) }
            if number >= limits.turns { break }
            results = player.results
            earlier += [HandsPrompt.record(of: turn, reply: player.text)]
            try await runner.settle(.endOfTurn)
            look = try await lookAgain(on: look.screens)
        }
        return .gaveUp(.turns)
    }

    // MARK: - Looking

    private func firstLook(_ pictures: [HandsPicture], _ list: Task<ElementList, Error>?) async throws -> ScreenLook {
        let screens = pictures.map(\.screen)
        if let list { return ScreenLook(pictures: pictures, screens: screens, list: try await list.value) }
        await parts.listing.begin()
        return ScreenLook(pictures: pictures, screens: screens, list: try await parts.listing.read())
    }

    /// Takes only the picture of the screen in use: each one costs time and tokens.
    private func lookAgain(on screens: [ScreenFrame]) async throws -> ScreenLook {
        try stop.gate.check()
        let (listing, camera) = (parts.listing, parts.pictures)
        guard let screen = screens.count == 1 ? screens[0].number : screens.number(at: runner.lastPlace) else {
            // The step had no place of its own, so the list says which screen it was about.
            let list = try await listing.read()
            let place = list.elements.first.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
            let pictures = try await camera.pictures(of: screens.number(at: place))
            return ScreenLook(pictures: pictures, screens: screens.updated(from: pictures), list: list)
        }
        async let reading = listing.read()
        async let taking = camera.pictures(of: screen)
        let (list, pictures) = try await (reading, taking)
        return ScreenLook(pictures: pictures, screens: screens.updated(from: pictures), list: list)
    }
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
