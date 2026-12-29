import CoreGraphics
import WispDoor
import WispHandsCore

/// Pictures and lists for somebody at the door, and the steps that they write for them.
extension Door {
    // MARK: - Looking

    func look(for visitor: DoorVisitor) async -> DoorReport {
        guard let state, state.shortcut != .locked else { return DoorReport(DoorWords.locked, hasFailed: true) }
        // Reading a list now would be about another window than the one that the task works in.
        guard !state.isActing else { return DoorReport("Wisp is in the middle of a task. Ask for its status, or look when it is over.", hasFailed: true) }
        return await newLook(for: visitor, in: nil)
    }

    /// - Parameter place: Where steps have led to. Nil for what is in front.
    func newLook(for visitor: DoorVisitor, in place: WispHandsCore.FrontApp?) async -> DoorReport {
        guard let state else { return DoorReport("Wisp is being closed.", hasFailed: true) }
        let listing = state.hands.plainTools.listing
        let count = place == nil ? 0 : 1
        looksBehind += count
        defer { looksBehind -= count }
        do {
            let inFront = await listing.inFront(), takenAt = ContinuousClock.now
            if let refusal = sight.refusal(for: inFront) ?? sight.refusal(for: place) { return refusal }
            let screens = Task { try await state.camera.capture() }, camera = TaskCamera(camera: state.camera)
            defer { screens.cancel() }
            var (all, shown): ([HandsPicture], [HandsPicture]) = ([], [])
            let found = try await listing.list(in: place) { list in
                all = camera.begin(with: try await screens.value)
                shown = place == nil ? all : try await Self.pictures(of: list, from: all, by: camera, asking: listing)
            }
            var look = ScreenLook(pictures: shown, screens: all.map(\.screen), list: found, takenAt: takenAt)
            look.isBlind = shown.isEmpty
            visitor.look = look.withoutPictures
            return DoorReport(parts: Self.parts(of: look))
        } catch { return DoorReport(error.localizedDescription, hasFailed: true) }
    }

    /// After steps, the screen that they were on says what came of them. But if the person has something else in front, that is no business of a program's: it
    /// gets the window of its steps alone, and what was taken of the screens is thrown away.
    private static func pictures(
        of list: ElementList, from all: [HandsPicture], by camera: TaskCamera, asking listing: any ElementListing
    ) async throws -> [HandsPicture] {
        let middle = list.app?.frame.map { CGPoint(x: $0.midX, y: $0.midY) }
        let there = middle.map { middle in all.filter { $0.screen.frame.contains(middle) } } ?? []
        // They may have come back to something else while the pictures were taken.
        let then = list.app?.sight ?? .inFront, sight = then == .inFront ? await listing.sight() : then
        switch sight {
        case .inFront: return there.isEmpty ? all : there
        case .behind, .elsewhere:
            guard let screen = there.first?.screen.number, let window = list.app?.windowNumber, await listing.canBeSeen() else { return [] }
            return try await camera.pictures(of: screen, only: window)
        case .hidden, .closed: return []
        }
    }

    private static func parts(of look: ScreenLook) -> [DoorPart] {
        let pictures = look.pictures.flatMap { picture -> [DoorPart] in
            [.text("\(picture.label), \(picture.screen.pixelWidth) x \(picture.screen.pixelHeight) pixels:"), .jpeg(picture.jpeg)]
        }
        let unknown = look.isBlind ? "Nothing is known about that window by now." : "Nothing is known about the window in front. Go by the picture."
        return pictures + [look.whereabouts, look.controls ?? unknown].compactMap { $0 }.map(DoorPart.text)
    }

    // MARK: - Steps

    func carryOut(_ lines: [String], for visitor: DoorVisitor) -> Result<DoorTask, DoorReport> {
        guard let state else { return .failure(DoorReport("Wisp is being closed.", hasFailed: true)) }
        if let refusal = refusal(for: visitor) { return .failure(refusal) }
        guard lines.count <= HandsLimits.standard.stepsPerTurn else { return .failure(DoorWords.tooMany(HandsLimits.standard.stepsPerTurn)) }
        let steps: [HandStep]
        do { steps = try HandLine.steps(in: lines) } catch {
            return .failure(DoorWords.unreadable((error as? HandLine.Unreadable)?.number ?? 1, in: lines))
        }
        guard visitor.look != nil || !steps.contains(where: \.command.isAboutALook) else { return .failure(DoorWords.lookFirst) }

        let task = DoorTask(nil, for: visitor, after: state.notice)
        begin(task, for: visitor) {
            state.cancel()
            state.phase = .thinking
            state.run { [weak self] in try await self?.work(on: steps, task, for: visitor) }
        }
        return .success(task)
    }

    private func work(on steps: [HandStep], _ task: DoorTask, for visitor: DoorVisitor) async throws {
        guard let state else { return }
        // Whatever happens, the numbers and pixels are not right any more afterwards.
        let seen = visitor.look
        visitor.look = nil
        let inFront = await state.hands.plainTools.listing.inFront()
        try Task.checkCancellation()
        if let refusal = sight.refusal(for: inFront) ?? sight.refusal(for: seen?.list.app) {
            finish(task, refusal)
            return state.door.stops { state.cancel() }
        }
        state.speaker.paper.show(task: SlipText.steps(steps, in: (seen?.list.app ?? inFront)?.name, for: visitor.sender.name))
        let end = try await hands.run(steps, seen: seen, noting: visitor.log)
        // Whatever the person has begun since then is not for this one to end.
        try Task.checkCancellation()
        state.drawings.isStoppedByEscape = if case .success(.stopped(.escape)) = end.outcome { true } else { false }
        state.isActing = false
        if case let .success(.stopped(reason)) = end.outcome {
            let notice = hands.notice(for: reason, of: visitor.log)
            finish(task, DoorWords.steps(end, of: steps.count))
            state.endAfterStop()
            return state.notice = notice
        }
        task.place = end.place
        let look = task.isAwaited ? await newLook(for: visitor, in: end.place).parts : nil
        try Task.checkCancellation()
        finish(task, DoorWords.steps(end, of: steps.count), look: look)
        state.phase = .idle
        state.leaveThePoint()
    }
}

/// Carries out steps that somebody at the door has written.
@MainActor
final class DoorHands {
    struct End {
        let outcome: Result<HandsOutcome, HandsFailure>
        /// How many were done.
        let count: Int
        /// The app and window that the last one has led to.
        let place: WispHandsCore.FrontApp?
    }

    private weak var door: Door?
    private lazy var steps = door?.state.map { [weak door] state in
        OwnSteps(tools: state.hands.plainTools.noting { [weak door] in
            door?.guest?.log.note($0)
            door?.state?.taskSlip.note($0)
        }, stage: DoorStage(state, door), isTask: true)
    }

    /// Nil until there were any.
    private var begun: OwnSteps?

    init(_ door: Door) { self.door = door }

    /// Returns once steps that were stopped have given back what they had borrowed.
    func isOver() async { await begun?.isOver() }

    func run(_ steps: [HandStep], seen: ScreenLook?, noting log: TaskLog) async throws -> End {
        guard let state = door?.state, let own = self.steps else { throw CancellationError() }
        begun = own
        log.begin()
        var count = 0, place = seen?.list.app
        do {
            let outcome = try await own.run(
                on: seen?.screens ?? [], seen: seen, asksBeforeRisky: state.asksBeforeRisky, after: { await state.hands.isOver() },
                onStep: { (count, place) = (count + 1, $0) }
            ) { _ in steps }
            switch outcome {
            case let .stopped(reason): log.end(.stopped(reason))
            case let .gaveUp(limit): log.end(.gaveUp(limit))
            case .answered, .done: log.end(.finished)
            }
            return End(outcome: .success(outcome), count: count, place: place)
        } catch let failure as HandsFailure {
            log.failed(failure)
            log.end(.gaveUp(.failures))
            return End(outcome: .failure(failure), count: count, place: place)
        }
    }

    /// What the person sees when it was stopped.
    func notice(for reason: StopReason, of log: TaskLog) -> String {
        switch reason {
        case .declined: "Okay, I left it and stopped there."
        case .unanswered: log.words(forNoAnswerTo: log.lastQuestion)
        case .escape, .app: log.wordsForStop
        }
    }
}

/// What `OwnSteps` asks of the app for them. The companion flies ahead, because the person did not say what will be clicked.
@MainActor
private final class DoorStage: HandsStage {
    private weak var state: AppState?
    private weak var door: Door?

    init(_ state: AppState, _ door: Door?) { (self.state, self.door) = (state, door) }

    /// Unlike for Claude's steps, nothing watches the screens, so macOS shows no sign.
    func willAct() async {
        guard let state else { return }
        state.isActing = true
        state.showHowToStop()
        state.trail.fade()
        state.onAct?()
    }

    func approach(_ aim: Aim, for command: HandCommand) async { await state?.approach(aim, for: command) }

    func lends(_ isLending: Bool, for aim: Aim) async { await state?.lends(isLending, for: aim) }
    func waits(for wait: HandsWait?) { state?.waits(for: wait) }
    func wentBack(_ app: Int32) { state?.wentBack(app) }
    func hasReplacedClipboard() { state?.hasReplacedClipboard() }

    func confirm(_ question: RiskQuestion) async -> Bool { await confirm(question) {} }

    func confirm(_ question: RiskQuestion, show: @escaping @MainActor () async -> Void) async -> Bool {
        guard let state, let door, let log = door.guest?.log else { return false }
        let question = door.signed(question)
        state.cues.play(.ask)
        log.asked(question)
        Announcer.announce(question.text)
        let isYes = await door.asking { await state.confirmRisk(question, show) }
        log.answered(question, isYes: isYes)
        return isYes
    }

    func hear(_ text: String) {}
    func replyEnded() {}
}
