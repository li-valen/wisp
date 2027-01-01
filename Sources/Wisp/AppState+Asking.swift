import AppKit
import HeadStartCore
import WispCore
import WispHandsCore

/// From a question that is typed or spoken to the moment when Claude gets it.
extension AppState {
    /// Asks a typed question about what is on screen.
    func ask(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isShutDown else { return }
        notesLanguage(of: question)
        // A guest's words say nothing of what the person has just done with their hands.
        let askedAt = door.guest == nil ? ContinuousClock.now : .now - HandsTiming.rest
        let (askedIn, hadTask, hadAnswer, hadCommand, opening) = (frontPlace, isActing, isAnswering, instant.isAtWork, instant.opening)
        // The pointer is where the list was, and not on what lay under it. A guest has none.
        let pointedAt = typed.isFromList || door.guest != nil ? nil : drawings.boardAtPointer
        let beside = Sentence(text: question, board: hadTask ? pointedAt : nil, askedAt: askedAt, askedIn: askedIn)
        if doBesideAnswer(typed: beside) || tellsTask(typed: beside) { return }
        stopEverything(keepsMarks: true)
        record.begin(isSpoken: false)
        let sentence = Sentence(
            text: question, board: pointedAt, hasStoppedTask: hadTask, hasStoppedAnswer: hadAnswer, hasStoppedCommand: hadCommand,
            stillOpening: opening, askedAt: askedAt, askedIn: askedIn
        )
        switch ownAnswer(to: sentence) {
        case .done: return
        case let .says(words): return runCommand { [self] in try await tell(words, answering: question) }
        case nil: tutor.cut()
        }
        refreshSetup()
        beginsAnewWithAnother()
        if let problem = setupProblem(for: .typing) { return fail(problem) }
        phase = .thinking
        run { [self, page = hands.pageAhead(seenIn: hands.lookAhead())] in
            let screens = try await captureScreens()
            openReady(for: question)
            try await respond(to: question, on: screens, pointingAt: pointedAt, page: page)
        }
    }

    /// Stops listening, thinking, speaking and pointing. Whatever answers a sentence by itself calls it first. Beside a task it stops nothing.
    func cancel() {
        guard !isBesideTask else { return }
        stopEverything()
        typed.answered()
        phase = .idle
    }

    /// Opens the microphone at once, so that no word is lost. What Wisp says or shows only pauses or stays, because until the keys have
    /// been down for a moment this may be a shortcut for another app, or the first of two taps. That includes a question that was asked
    /// just now and is still being turned into text, and the reason why one failed. Marks stay until the words are known.
    /// After that the answer still waits for the first words, see AppState+Paused.swift, and a task for all of them, see AppState+BesideTask.swift. What Wisp
    /// does on the Mac rests at once, whatever the keys turn out to be for. A click is always meant, so then nothing waits for a longer hold.
    func beginListening(by way: Press.Way = .keys) {
        guard !isShutDown, !isTalking else { return }
        if press?.way == .handsFree { abandonListening() }  // they hold the keys in the middle of a sentence, and begin anew
        if way != .handsFree { (handsFree.isEarOpen, handsFree.breakIn) = (false, nil) }  // the microphone is for this now
        if way == .keys, handsFree.isThirdAwaited { keepsMicrophoneOpen() }
        // First, because opening the microphone takes a moment. Without the keys nothing goes on that could rest, and commands are done while they talk.
        if way != .handsFree { hands.isResting = true }
        let isAnswering = self.isAnswering
        if isAnswering || speaker.isSpeaking { speaker.pause() }  // a failure can be read out, too, see `sayIfHidden`
        refreshSetup()
        beginsAnewWithAnother()
        let problem = way == .handsFree ? nil : setupProblem(for: .speaking) ?? openMicrophone()  // that one is open
        let takeover = problem == nil ? Task {
            do { try await pause(for: Timing.shortestQuestion) } catch { return }  // let go, or interrupted
            if way == .keys {
                takeOver()
                onHold?()
            }
            readyHeadStart()
        } : nil
        let displays = problem == nil ? Task { try await camera.find() } : nil
        press = Press(
            way: way, startedAt: .now, problem: problem, takeover: takeover, displays: displays, before: isAnswering ? .idle : phase,
            hasStoppedAnswer: isAnswering && !isActing, hasStoppedCommand: instant.isAtWork, stillOpening: instant.opening
        )
        if problem != nil, way == .click { finishListening() }  // which says it
        guard problem == nil else { return }
        trail.begin()
        if !isActing { connector.warm(model: model, system: system) }  // a task keeps its process, which has its pictures
        hands.getReady()
        if way != .handsFree { cues.play(.listen) }
        if way == .click { takeOver() } else if !isAnswering { phase = .listening }
        beginHeadStart(found: displays)
    }

    /// The keys are down, so an answer that begins to use the Mac now is not wanted any more.
    var isHeld: Bool { press != nil }

    func finishListening() {
        guard let press = pressAtRelease() else { return }  // stopped while the keys were down
        mark(.released)
        let (isHold, isClick) = (press.startedAt.duration(to: .now) >= Timing.shortestQuestion, press.way != .keys)
        guard isClick || isHold && !isSlowTap(press) else { return finishTap(press) }
        countsAsFirstTap(press)
        if !isHandsFree { dictation.letsGo() }
        // The circle of the last question fades, and this one's stays until the answer begins.
        if !hasTaskWaiting, paused == nil || trail.isMarking { stopReply(keepsMarks: true) }
        typed.answered()
        let marks = trail.finish()
        endPress()
        record.begin(isSpoken: true, besideAnswer: paused != nil)
        if let problem = press.problem { return hasTaskWaiting ? leaveTaskAlone(saying: problem.message) : fail(problem) }
        if !isClick { onHold?() }  // the timer can be a moment later than the keys
        if press.way != .handsFree { cues.play(.heard) }
        phase = .thinking
        let live = handsFree.turn.text, traced = Traced(marks, on: drawings.boards)
        let pointedAt = traced.boards.last ?? drawings.boardAtPointer  // now, like the pictures
        // Looking ahead ends whatever still goes on, and an answer that waits may go on.
        let isWaiting = paused != nil, list = isWaiting ? hands.peek() : hands.lookAhead()
        let look = lookAtRelease(with: list, marked: traced, pointingAt: pointedAt, found: press.displays)
        run { [self, pointer = drawings.isPointerOnPanel ? nil : camera.pointer(), askedAt = ContinuousClock.now, askedIn = frontPlace] in
            defer { look.cancel() }  // the pictures are dropped if there turns out to be no question
            guard let transcript = try await transcript(askedIn: askedIn?.app) else { return }
            mark(.transcript)
            let heard = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let question = press.way == .handsFree ? wordsForHandsFree(heard, after: live) : heard else { return leavesTheRoomAlone(press) }
            if press.way == .handsFree { await handsFree.deeds?.value }  // what they have said before comes first
            // Also in a hold it can be a guess, if nobody has said anything.
            if press.way != .handsFree, dictation.certainty ?? 1 >= SpokenProof.certain { notesLanguage(of: question) }
            var sentence = Sentence(
                text: question, board: pointedAt, parts: traced.parts(on: pointedAt), isAboutScreen: traced.isOnScreen,
                isBoardCircled: !traced.boards.isEmpty, circled: traced.isOnScreen ? traced.places.last?.area : nil, pointer: pointer, hasStoppedTask: press.hasStoppedTask, hasStoppedAnswer: press.hasStoppedAnswer,
                hasStoppedCommand: press.hasStoppedCommand, stillOpening: press.stillOpening, isSpoken: true, askedAt: askedAt, askedIn: askedIn
            )
            // Only a noise, or nothing: then the task goes on as if nobody had held them.
            if hasTaskWaiting, question.isEmpty || dictation.certainty ?? 1 < SpokenProof.noise { return leaveTaskAlone(saying: nil) }
            if paused != nil, try await doBesideAnswer(sentence) { return }
            if hasTaskWaiting {
                if try await tellTask(sentence, marked: traced, seen: look) { return }
                sentence.hasStoppedTask = true
            }
            dropPaused()
            if isWaiting { hands.use(list) }
            guard !question.isEmpty else {
                return fail(Problem(press.nothingHeard(keys: shortcutName), cause: NothingHeard()))
            }
            try await answer(sentence, about: look)
        }
    }

    func endPress() {
        press?.takeover?.cancel()
        press = nil
        trail.drop()  // `finish()` came first if there is a question
    }
}
