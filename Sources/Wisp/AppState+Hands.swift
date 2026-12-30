import CoreGraphics
import WispCore
import WispHandsCore

/// What the hands ask of the app while an answer talks, draws and acts. `HandsLink` calls all of this.
extension AppState {
    /// Said for an answer that only did something.
    static let wordsForSteps = "Done."
    /// Its marks would lie on something else, and a sentence with nothing to see is only half an answer.
    static let noteForBehind = "Nothing can be marked now, because they have something else in front. What they want to know goes on a board."

    /// A check of a proof, LaTeX and hints are answers to look at. Nothing is clicked or typed for them, whatever Claude writes.
    /// - Parameters:
    ///   - check: What `proofs` says about the question, or nil when it asks for no check. "Continue" and "fix it for me" after one can mean
    ///     something else on the screen, which only Claude can tell, so there steps count. The note says that a proof only gets words.
    ///   - latex: What it wants as LaTeX, if anything.
    func mayAct(on question: String, check: String?, latex: LaTeXWish?) -> Bool {
        (check == nil || ProofWords.mayMeanSomethingElse(question)) && latex == nil && TutorWords.wish(in: question) == nil
    }

    // MARK: - Claude

    func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error> {
        try Task.checkCancellation()  // a newer answer may be on its way
        guard let answering else { throw CancellationError() }
        let isFirst = turn.number == 1
        try await waitWhilePaused()
        if !isFirst {
            if !turn.isSecondTry { hands.log.looksAgain() }  // nothing was done yet
            lookAgain(at: turn.look, isNew: !turn.hasSameLook)
        }
        let question = screenQuestion(for: turn, answering)
        record.asked(question)
        question.meter.whenAskedAgain { [weak self] in Task { @MainActor in self?.longWait.goesOn(with: .askingAgain) } }
        if turn.isSecondTry { longWait.goesOn(with: .askingAgain) } else if turn.hasOnlyRead { longWait.goesOn(with: .readingPage) }
        let reply = try await arrivingReply(to: question, early: isFirst ? answering.early : nil)
        reply.question = question
        try await waitWhilePaused()  // or this would count for what is said meanwhile
        try Task.checkCancellation()  // or for the newer one
        if isFirst { mark(.asked) }
        drawings.handover.replyBegan(isFirst: isFirst)
        guide.replyBegins()
        return AsyncThrowingStream(unfolding: { [weak self] in try await self?.nextPiece(of: reply) })
    }

    /// The whole request for one turn. An early question is made here as well, so that the two can be compared.
    func screenQuestion(for turn: HandsTurn, _ answering: Answering) -> ScreenQuestion {
        let isFirst = turn.number == 1, isBehind = !isFirst && (turn.look.list.app?.sight ?? .inFront) != .inFront
        let message = withMemory(HandsPrompt.message(for: turn), for: turn)
        return ScreenQuestion(
            prompt: isBehind && drawings.answer.isDrawing && door.guest == nil ? message + "\n\n" + Self.noteForBehind : message,
            images: turn.look.pictures.map(ScreenImage.init) + (isFirst || turn.hasSameLook ? answering.closeUps : []) + turn.said.flatMap(\.pictures).map(ScreenImage.init),
            history: conversation.exchanges + turn.earlier.map { Exchange(user: $0.message, assistant: $0.reply) },
            model: answering.model, isFollowUp: !isFirst, system: answering.system
        )
    }

    /// What is marked and pointed at from here on is measured in the new pictures. If Claude has only read a page, there are none, and
    /// everything stays where it is.
    private func lookAgain(at look: ScreenLook, isNew: Bool) {
        if !speaker.isSpeaking, phase != .thinking { phase = .thinking }  // or More would close once again
        guard isNew else { return }
        // The person has something else in front, and a mark would sit on that.
        guard (look.list.app?.sight ?? .inFront) == .inFront else { return drawings.screenChanges(.none, isCovered: true) }
        let screens = hands.screens(of: look)
        drawings.lookAnew(at: screens, isSamePage: hands.isOnSamePage)
        aimDrawings(at: screens)
    }

    /// The part of the next piece that is for now, steps included. What is held back never gets as far as the hands: it goes to the
    /// tutor, who reads on, and with that the reply is over.
    private func nextPiece(of reply: ArrivingReply) async throws -> String? {
        guard !reply.isOver else { return nil }
        do {
            let piece = try await reply.next()
            try await waitWhilePaused()
            // A cancelled stream ends quietly, and a newer answer may be on its way.
            try Task.checkCancellation()
            guard let piece else {
                reply.isOver = true
                return lastForNow(of: reply)
            }
            if reply.isNew { firstPiece(of: reply) }
            let words = forNow(piece)
            guard tutor.isHolding else { return words }
            reply.isOver = true
            answering?.isHoldingBack = true
            drawings.handover.holdsBack()
            return words + lastForNow(of: reply)
        } catch {
            if !(error is CancellationError) { try await waitWhilePaused() }  // nobody wants to hear of it in the middle of a sentence
            let failure = (connector.failure(from: error) as? ClaudeError)?.alike
            if failure != .refused, !(error is CancellationError), try await asksAnew(reply) { return try await nextPiece(of: reply) }
            if failure == .overloaded, try await standsIn(for: reply) { return try await nextPiece(of: reply) }
            switch failure {
            case .cutOff: throw ReplyCutOff()
            case .emptyReply where isActing: return nil  // the steps are done, and Claude has nothing to add
            default: throw error
            }
        }
    }

    private func asksAnew(_ reply: ArrivingReply) async throws -> Bool {
        if reply.isNew { longWait.goesOn(with: .askingAgain) }
        return try await reply.beginsAnew()
    }

    /// The one place where lines are taken out of a reply before anything of it is drawn, spoken or carried out.
    private func forNow(_ piece: String) -> String { tutor.words(in: guide.words(in: piece)) }
    private func lastForNow(of reply: ArrivingReply) -> String { tutor.words(in: guide.lastWords()) + restForNow(readingOn: reply.pieces) }

    private func firstPiece(of reply: ArrivingReply) {
        reply.isNew = false
        longWait.goesOn(with: nil)
        if door.guest == nil { recalled?.last = nil }
        mark(.firstText)
        speaker.answerBegins()
        typed.answered()
    }

    // MARK: - Words and drawings

    /// Draws each draw line and speaks each sentence as soon as it is complete.
    func play(_ text: String) {
        take(drawings.words(in: text))
        drawings.wordsCame()
    }

    /// - Parameter words: What is left to say once the draw lines are out.
    func take(_ words: String) {
        guard let reply = draft else { return }
        let (next, sentences) = reply.appending(words)
        draft = next
        if drawings.hasDrawn || drawings.hasPointed { trail.fade() }
        sentences.forEach(say)
    }

    func replyEnded() {
        take(drawings.endReply())
        guard let reply = draft else { return }
        let (next, sentences) = reply.ending()
        draft = next
        sentences.forEach(say)
        answering = answering?.ending(reply.text)
        guide.heardAll(reply.text)
    }

    // MARK: - Acting

    /// The first step is about to be done. From here on Escape belongs to the app in front and to whoever wants Wisp to stop.
    func willAct() async {
        // Something is done beside this answer, or they are talking. If that ends the answer, it is cancelled.
        do { try await waitWhileTheyTalk() } catch { return }
        guard !Task.isCancelled else { return }
        (isActing, whereItIs, drawings.isStoppedByEscape) = (true, nil, false)
        showHowToStop()
        drawings.handover.willAct()
        guide.willAct()
        drawings.arrive()
        trail.fade()
        onAct?()
        hands.expectPicture(watching: { [weak self] in self?.watchesTasks ?? false })
    }

    /// While a step may use the real mouse and keyboard, whatever of Wisp's could take a click lets it through. At all other times the boards, the
    /// panel and the shelf can be used as ever.
    func lends(_ isLending: Bool, for aim: Aim) async {
        guard drawings.isLending != isLending else { return }
        let places = [aim.point, aim.end].compactMap { $0.map { QuartzSpace.flipped($0, mainHeight: TaskCamera.mainHeight) } }
        let isCovered = isLending && drawings.covers(places)
        (drawings.workSlips.aims, drawings.isLending) = (isLending ? places : [], isLending)
        guard isCovered else { return }
        // Being cancelled is no error here: the loop notices it by itself.
        do { try await Task.sleep(for: Self.lettingThrough) } catch { return }
    }

    /// Until macOS knows that a window lets clicks through.
    private static let lettingThrough: Duration = .milliseconds(20)

    /// Shown beside the companion, and not said: they are busy.
    func waits(for wait: HandsWait?) {
        taskSlip.waits(wait != nil)
        if door.waits(for: wait) { return }
        let words: String? = switch wait {
        case .window: "Go on. I wait until you pause."
        case .hands: "I need your mouse and keyboard for a second."
        case nil: nil
        }
        guard isActing || wait == nil, words != nil || isWaitNoticeShown else { return }
        if words != nil, let newsStays, .now < newsStays { return }  // this comes several times a second
        isWaitNoticeShown = words != nil
        guard notice != words else { return }
        notice = words
        if wait == .hands, let words { sayIfHidden(words) }  // the mouse is about to move, and nobody would know why
    }

    /// They hear that it is open, and would see nothing of it.
    func isOutOfSight(_ app: String, _ sight: Sight) { if isActing { whereItIs = sight.words(for: app) } }

    /// What was copied for somebody at the door is no part of their answer, and the person has lost it all the same.
    func hasReplacedClipboard() {
        if door.guest != nil { return tellThePerson(Self.wordsForClipboard) }
        if isActing { whereItIs = [whereItIs, Self.wordsForClipboard].compactMap { $0 }.joined(separator: " ") }
    }
    static let wordsForClipboard = "What you had copied is gone from the clipboard."

    /// It may be a call, so they are told at once.
    func wentBack(_ app: Int32) { tellThePerson(Sight.behind.words(for: FrontApp.name(of: app) ?? "Another app")) }

    /// Once ever, at the first task that can be seen: nobody can know it, and the panel is closed then.
    func showHowToStop() {
        guard !isHidden, !defaults.bool(forKey: Self.stopHintKey) else { return }
        defaults.set(true, forKey: Self.stopHintKey)
        notice = "Press Esc twice to stop me."
    }

    static let stopHintKey = "hasShownHowToStop"

    /// Whatever has ended a task, the screens are not watched for a moment longer. If nobody said how it ended, it was stopped.
    func actingChanged() {
        (drawings.isActing, isWaitNoticeShown) = (isActing, false)
        guard !isActing else {
            taskSlip.begins()
            return worksOn()
        }
        drawings.isLending = false
        hands.log.end(.stopped(.app))
        taskSlip.ends(hands.log.trace)
        hands.stopWatching()
    }

    /// Flies the companion to the place of a step. Only a step that is asked about waits for it, because then they have to see what it is about: in a form with 15
    /// fields waiting took more than two seconds. While the person has something else in front, it stays with them.
    func approach(_ aim: Aim, for command: HandCommand) async {
        guard isActing else { return }  // it was stopped a moment ago
        taskSlip.approaches(command, aim)
        let isInFront = isInFront(command, aim.context)
        let target = aim.point.map { QuartzSpace.flipped($0, mainHeight: TaskCamera.mainHeight) }
        if command.changesScreen, !aim.isAskedAbout { screenChanges(with: command, at: target, aim.context) }
        guard let target, let overlay, isInFront, !drawings.isPenBusy else { return }
        drawings.answer.isPointing = false  // it leaves whatever it stands beside
        let flight = overlay.fly(to: target, label: aim.label, within: HandsTiming.flight / .seconds(1))
        guard flight > 0 else { return }
        speaker.paper.flies(for: flight)
        guard aim.isAskedAbout else { return }
        // Being cancelled is no error here: the loop notices it by itself.
        try? await Task.sleep(for: .seconds(flight))
    }

    private func isInFront(_ command: HandCommand, _ context: ActionContext) -> Bool { (context.app?.sight ?? .inFront) == .inFront && !hands.opensBehind(command) }

    /// What is marked goes with what it is about: with all of the page, or only where a button is pressed or a text goes in.
    func screenChanges(with command: HandCommand, at target: CGPoint?, _ context: ActionContext) {
        let window = context.app?.windowNumber, isInFront = isInFront(command, context)
        if isInFront, let window, command.staysOnPage(in: context) {
            let touched = target.map { hands.control(at: $0) ?? CGRect(origin: $0, size: .zero) } ?? .null
            if drawings.touches(touched, in: UInt32(window)) { return }
        }
        drawings.screenChanges(command.changedWindow(numbered: window), isCovered: !isInFront)
    }

    /// What is being said goes on to its end. Whoever only listens hears that Wisp waits for them.
    /// - Parameter show: Brings the window that it is about to the front.
    func confirm(_ question: RiskQuestion, show: @escaping @MainActor () async -> Void = {}) async -> Bool {
        let question = door.signed(question)
        drawings.lookAway()
        cues.play(.ask)
        hands.log.asked(question)
        Announcer.announce(question.text)
        taskSlip.waits(true)
        let isYes = await door.asking { await confirmRisk(question, show) }
        taskSlip.waits(false)
        hands.log.answered(question, isYes: isYes)
        return isYes
    }

    // MARK: - The end

    /// What Wisp says when an answer did not end by itself, or when something was handed over and nothing came of it.
    func lastWords(for end: HandsOutcome) -> String? {
        if let words = door.lastWords(for: end) { return words }
        return switch end {
        case .answered, .done: drawings.handover.ending(after: draft?.interrupted?.assistant ?? "")
        // There may have been more to do, and none of that was done either.
        case .stopped(.declined): "Okay, I left it and stopped there."
        case .stopped(.unanswered): hands.log.words(forNoAnswerTo: hands.log.lastQuestion)
        case .stopped: nil
        case let .gaveUp(limit): hands.log.words(forGivingUp: limit)
        }
    }

    /// Notes what broke off as well. Without the permission nothing was begun, although Claude may have said "sure".
    func noting(_ work: () async throws -> HandsOutcome) async throws -> HandsOutcome {
        do { return try await work() } catch {
            if !Task.isCancelled { hands.log.end(error is AccessError ? .nothingDone : .broke) }
            throw error
        }
    }

    /// Notes how the task ended, for the next question. Call it before anything else is done about it.
    /// - Parameter words: What Wisp says about it by itself.
    func noteEnd(_ end: HandsOutcome, saying words: String?) {
        record.ended(end)
        taskSlip.comes(to: end)
        drawings.isStoppedByEscape = end == .stopped(.escape)
        if drawings.isStoppedByEscape { taskEnd = .escape }
        switch end {
        case .answered, .done: hands.log.end(words == nil ? .finished : .nothingDone)
        case let .stopped(reason): hands.log.end(.stopped(reason))
        case let .gaveUp(limit): hands.log.end(.gaveUp(limit))
        }
    }

    /// The person stopped it. Wisp falls silent, and only shows that it did.
    func stoppedByThem() {
        let log = hands.log
        endAfterStop()
        showStop(of: log)
    }

    /// Whoever has begun to talk by now, as after Esc Esc, is heard all the same.
    func endAfterStop() {
        guard isHeld else { return cancel() }
        stopReply(keepsMarks: true)
        phase = .listening
    }
}

extension Sight {
    /// Where something is that was opened for the person and is not in front of them.
    /// - Parameter isForGuest: A program takes "your" for itself.
    func words(for name: String, isForGuest: Bool = false) -> String {
        let name = name.isEmpty ? "It" : name
        return switch self {
        case .inFront, .behind: "\(name) is behind \(isForGuest ? "the person's" : "your") window."
        case .elsewhere: "\(name) is on another desktop."
        case .hidden, .closed: "\(name) is hidden."
        }
    }
}

private extension HandCommand {
    /// Whether marks may sit on the wrong thing once it is done.
    var changesScreen: Bool {
        switch self {
        case .wait, .done: false
        case .click, .type, .key, .open, .scroll, .drag, .menu, .focus: true
        }
    }

    /// Whether the page is the same afterwards. A link, a tab, a row, a menu or a key can lead anywhere, and so can Return in a field and what a search finds.
    /// What sends, pays or deletes something leaves another page as well: in a chat all of it moves up.
    func staysOnPage(in context: ActionContext) -> Bool {
        guard RiskJudge.risk(of: HandStep(self), in: context, typed: "") == nil else { return false }
        return switch (self, context.kind) {
        case (.click(_, .right), _), (_, nil): false
        case let (.click, kind?): [.button, .checkbox, .switch, .radio, .slider, .stepper, .field, .area].contains(kind)
        case let (.type(text, _), kind?): kind == .area || kind == .field && !text.contains(where: \.isNewline)
        default: false
        }
    }

    /// The window that it changes something in. The task may work in one behind the person's own.
    func changedWindow(numbered window: Int?) -> Drawings.ChangedWindow {
        switch self {
        case .open, .focus, .wait, .done: .none
        case .click, .type, .key, .scroll, .drag, .menu: window.map { .numbered(UInt32($0)) } ?? .front
        }
    }
}
