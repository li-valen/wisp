import HeadStartCore
import WispCore
import WispHandsCore

/// Starting before the person has finished talking: the question goes out as soon as the words have rested, and its answer waits here,
/// unread, until the keys are up and it is certain that it is the answer to the question as it is then. The rules are in
/// HeadStartCore. Everything here can be left out, and Wisp works as before, a little slower.
extension AppState {
    // MARK: - While the keys are down

    /// The switch in the panel. Without something that watches the Mac nothing is done early either.
    var isHeadStartOn: Bool { early.mac != nil && Switch.headStart.isOn(in: defaults) }

    /// Call it when everything else about a new hold is on its way.
    func beginHeadStart(found displays: Task<[Shot], Error>?) {
        early.begin(found: displays, isByClick: isTalking)
        headStart.isOn = isHeadStartOn
        if !headStart.isOn { connector.endEarly() }
        followLanguage()
        // Without it nobody has to work out where the voice ends.
        followVoice()
        headStart.pressed()
    }

    /// The hold is long enough for a question. Before that, not even a process is started for it.
    func readyHeadStart() {
        if headStart.mayGuess { connector.warmEarly(model: model, system: system) }
    }

    /// Call it when an answer is over. An early question uses up the process that was standing by, and the next one shall not wait for a new one.
    func warmNextHeadStart() {
        if isHeadStartOn, headStart.record.mayGuessAtAll { connector.renewEarly(model: model, system: system) }
    }

    /// The rest of the held hints only goes on arriving for somebody who may ask for it, and until it is stopped for good, Claude Code takes no
    /// other question.
    func hear(_ soFar: String, isReleased: Bool) {
        if hearsHandsFree(soFar, isReleased: isReleased) { return }
        let soFar = press?.way == .handsFree && !isReleased ? handsFree.live.rest(of: soFar) : soFar  // what was done is no part of the question
        if soFar.isEmpty { return }
        if !isReleased, isTalking { notesWord() }
        heardWhilePaused(soFar)
        if isHeld, paused == nil, !isReleased, TutorWords.isSomethingElse(soFar) { ownTutor.cut() }
        headStart.heard(soFar, afterRelease: isReleased)
    }

    /// The words have stayed the same for a while, by a recognizer that says so.
    func settled(on words: String) {
        settlesHandsFree()
        guard isHeld else { return }
        if isActing { heardInTask(words, isSettled: true) }
        headStart.settled()
    }

    /// The hold was no question.
    func dropHeadStart() {
        headStart.drop()
        early.end()
    }

    /// What may be done for the words so far. A sentence that Wisp answers by itself never goes out early, and as long as this can still
    /// become one, it waits. Only for an answer that may act, an app is opened, or if that is all that was asked for.
    func earlyLeave(for soFar: String) -> EarlyLeave {
        // As long as a task goes on, only all of the words tell whether they end it, and Claude would have to know that.
        guard !isActing, !mayAnswerItself(soFar) else { return EarlyLeave(mayAsk: false, mayOpen: instant.opensRunningApp(soFar) && !mayAnswerWithoutHands(soFar)) }
        let isCheck = proofs.following(soFar) != nil
        return EarlyLeave(mayAsk: true, mayOpen: mayAct(on: soFar, check: isCheck ? "" : nil, latex: LaTeXWords.wish(in: soFar)))
    }

    // MARK: - The question without asking it

    /// Just what `respond` would ask Claude about these pictures now, to the last word. It has to change nothing at all: the person may
    /// not be finished, and then nothing of this was ever meant. Everything that a question is made of has a way to be looked up without
    /// using it, and `respond` uses the same.
    /// - Parameters:
    ///   - screens: The pictures, which can be older than the rest.
    ///   - page: The page that goes with the pictures.
    ///   - now: Everything else about the question as it is at this moment.
    func wouldAsk(_ question: String, on screens: [CapturedScreen], page: PageAhead?, asOf now: EarlyWork.Look) async throws -> ScreenQuestion {
        let marked = now.marked
        let (check, screens) = try await proofs.preview(
            question, on: screens, via: connection.kind, isDrawing: isDrawing,
            isAboutBoard: isAboutBoard(question, marked: marked, pointingAt: now.pointedAt)
        )
        let pageNote = try await pageNote(for: question, in: page, covered: now.covered, marked: marked, pointingAt: now.pointedAt, check: check)
        let subject = drawings.subject(of: question, isDrawing: isDrawing, circled: marked.boards.map(\.id))
        let mayAct = mayAct(on: question, check: check, latex: LaTeXWords.wish(in: question))
        let turn = Hands.firstTurn(
            prompt(
                for: question, board: subject.note ?? recalledNote(for: question), marked: marked, check: check, page: pageNote?.text, on: screens
            ), on: screens, list: mayAct ? now.list : nil, mayReflex: mayAct && ReflexWords.mayNeed(question),
            solving: mayAct ? solvers.help(for: question) : nil
        )
        let extras = marked.closeUps + pictures(of: now.covered, for: question)
        return screenQuestion(for: turn, Answering(closeUps: extras, model: model, system: system))
    }

    /// Only if the question can be about what was there.
    func pictures(of covered: CoveredScreen?, for question: String) -> [ScreenImage] {
        guard let covered, CoveredScreen.isMeant(in: question, language: headStart.settings.language) else { return [] }
        return [covered.picture]
    }

    // MARK: - After the release

    /// What an answer starts from: the question, the look that it is about, and the answer itself if Claude has begun it already.
    struct Opening {
        let question: String
        let look: EarlyWork.Look
        var early: EarlyReply?
    }

    /// The look that the question is about. It is taken now, not when the words are ready: by then the person may be somewhere else.
    /// - Parameter list: The controls of the front window at this moment.
    func lookAtRelease(
        with list: EarlyList, marked traced: Traced, pointingAt pointedAt: OpenBoard?, found displays: Task<[Shot], Error>?
    ) -> Task<EarlyWork.Look, Error> {
        let covered = early.covered, page = hands.pageAhead(seenIn: list)
        early.released()
        let look = Task {
            async let screens = captureScreens(found: displays)
            async let marked = lookCloser(at: traced, found: displays)
            list.screens = Hands.frames(of: try await screens)
            return EarlyWork.Look(screens: try await screens, list: list, marked: await marked, pointedAt: pointedAt, covered: covered, page: page)
        }
        // With a circle it is another question than any that went out early.
        if traced.items.isEmpty { headStart.released { try await look.valueForCaller } } else { headStart.drop() }
        return look
    }

    /// Everything else is over by now, and all of the words are known.
    func answer(_ sentence: Sentence, about look: Task<EarlyWork.Look, Error>) async throws {
        let own = ownAnswer(to: sentence)
        if own != nil { headStart.stopAnswer() }  // the live words may have sounded like a question
        switch own {
        case .done: return
        case let .says(words): try await tell(words, answering: sentence.text)
        case nil:
            tutor.cut()  // now, and not after the pictures: winding it down takes time
            if !Secrets.isOne(sentence.text) { speaker.paper.show(heard: sentence.text) }  // others may see the screen
            try await respond(to: try await opening(for: sentence.text, about: look))
        }
    }

    /// Finds out whether the question was asked early, now that all of it is known. If the words, the pictures or anything that goes with
    /// them is different by now, the early answer is gone, and nobody has seen any of it.
    func opening(for question: String, about look: Task<EarlyWork.Look, Error>) async throws -> Opening {
        defer { early.endReleased() }
        switch try await headStart.answer(to: question) {
        case let .early(answer)?:
            let now = try await look.valueForCaller
            // The pictures, the list and the page are those that Claude saw. The rest is the same by now.
            let (seen, rest) = (answer.look, now)
            let look = EarlyWork.Look(
                screens: seen.screens, list: seen.list, marked: rest.marked, pointedAt: rest.pointedAt, covered: rest.covered, page: seen.page
            )
            return Opening(question: answer.words, look: look, early: EarlyReply(answer, connector: connector))
        case let .fresh(look)?: return Opening(question: question, look: look)
        case nil: return Opening(question: question, look: try await look.valueForCaller)
        }
    }

    /// Answers a question that was spoken.
    func respond(to opening: Opening) async throws {
        defer { opening.early?.leave() }  // does nothing once it was read
        let look = opening.look
        openReady(for: opening.question, marked: look.marked)
        try await respond(
            to: opening.question, on: look.screens, marked: look.marked, pointingAt: look.pointedAt, covered: look.covered, early: opening.early,
            page: look.page
        )
    }

    /// What Claude has written already if this is just what it was asked, or else the question.
    func arrivingReply(to question: ScreenQuestion, early: EarlyReply?) async throws -> ArrivingReply {
        let ask = { [connector, guest = door.guest?.id] in try await connector.ask(question, for: guest) }
        // An early question is not tried again when the connection fails. If that happens before its first word, it is now.
        if let pieces = early?.take(for: question) { return ArrivingReply(pieces, askAgain: ask) }
        return ArrivingReply(try await ask())
    }
}

extension Task where Failure == Error {
    /// Waits for it, and cancels it together with whoever waits.
    var valueForCaller: Success {
        get async throws { try await withTaskCancellationHandler { try await value } onCancel: { cancel() } }
    }
}
