import Foundation
import WispCore
import WispHandsCore

/// An answer from Claude, from the question that goes out to the last word.
extension AppState {
    func captureScreens(found displays: Task<[Shot], Error>? = nil) async throws -> [CapturedScreen] {
        let app = memory.appInFront()  // now, like the pictures
        do {
            let screens = try await camera.capture(found: displays, isPointing: !drawings.isPointerOnPanel).inFront(app)
            mark(.pictures)
            hands.pictured(screens)
            permissions.pictureAttempted(isAllowed: true)
            return screens
        } catch ScreenCaptureError.permissionNeeded {
            permissions.pictureAttempted(isAllowed: false)
            throw ScreenCaptureError.permissionNeeded
        }
    }

    /// - Parameters:
    ///   - pointedAt: The open board that the pointer was on.
    ///   - isForMore: It asks for more of the last answer, which is something to say and never something to do.
    ///   - covered: What was on the screen before an app came forward for this question.
    ///   - early: What Claude has written already, if it was asked before the keys went up.
    ///   - page: The page that was in front with the pictures.
    func respond(
        to question: String, on screens: [CapturedScreen], marked: Traced = .nothing, pointingAt pointedAt: OpenBoard? = nil,
        isForMore: Bool = false, covered: CoveredScreen? = nil, early: EarlyReply? = nil, page: PageAhead? = nil
    ) async throws {
        showWhatEnded()
        waitBegins(for: question, marked: marked)
        await connector.knowsConnection()  // the pictures and what is remembered depend on it
        try Task.checkCancellation()
        // From here on only these screens count: one of them is sharper when a proof is checked, and marks are measured in its pixels.
        let (check, screens) = try await proofs.prepare(
            question, on: screens, via: connection.kind, model: model, isDrawing: isDrawing,
            isAboutBoard: isAboutBoard(question, marked: marked, pointingAt: pointedAt)
        )
        let pageNote = try await pageNote(for: question, in: page, covered: covered, marked: marked, pointingAt: pointedAt, check: check)
        if check != nil { longWait.goesOn(with: .lookingCloser) } else if pageNote == nil, marked.closeUps.isEmpty { longWait.goesOn(with: nil) }
        speaker.expectAnswer(to: question)
        aimDrawings(at: screens)
        let isHinting = wantsHints(for: question, check: check, marked: marked), latex = LaTeXWords.wish(in: question)
        let board = drawings.begin(
            question: question, on: screens, isDrawing: isDrawing, circled: marked.boards.map(\.id), marksStay: check != nil,
            isGrowing: isHinting, isReading: latex.map { !$0.mayBeNew } ?? false
        )
        tutor.begin(isOn: isHinting, for: question)
        if door.guest == nil { isAsked(by: question) }
        hasMovedPage = false
        let extras = marked.closeUps + pictures(of: covered, for: question)
        (draft, answering) = (ReplyDraft(question: question), Answering(closeUps: extras, model: model, system: systemForWhoeverAsks, early: early))
        let mayAct = !isForMore && mayAct(on: question, check: check, latex: latex)
        let recalled = board == nil ? recalledNote(for: question) : nil
        let request = prompt(for: question, board: board ?? recalled, marked: marked, check: check, page: pageNote?.text, on: screens)
        expectChange(isTold: recalled != nil)
        // Only now, because this uses up what was shown and done before.
        drawings.handover.begin(
            question, isHandover: isHandover(question, marked: marked, check: check),
            counts: mayAct && check == nil && marked.boards.isEmpty
        )
        hands.answerBegins()
        hands.log.asks(for: question)
        // Talks, draws and acts while the answer arrives, see AppState+Hands.swift.
        let end = try await noting {
            try await tellingFirst {
                try await hands.run(
                    request, on: screens, asksBeforeRisky: asksBeforeRisky, canAct: mayAct, looksAhead: isHeadStartOn,
                    remembersTurns: connection.kind == .plan, isTeaching: isHinting, page: PageStart(question, given: pageNote, behind: covered?.page, inFront: page)
                )
            }
        }
        try Task.checkCancellation()
        let words = lastWords(for: end)
        noteEnd(end, saying: words)
        if case .stopped = end, words == nil { return stoppedByThem() }
        if let words { play(words + "\n") }
        try await complete(question, on: screens, showing: words ?? end.result)
    }

    /// Without the permission no step can be done, and that ends the answer. But talking and pointing need none, so what Claude had said by then is heard and
    /// seen to its end before anybody reads what is missing.
    private func tellingFirst(_ work: () async throws -> HandsOutcome) async throws -> HandsOutcome {
        do { return try await work() } catch AccessError.notAllowed where !isActing && door.guest == nil && speaker.isSpeaking {
            replyEnded()
            take(drawings.finish())
            try await waitForSpeechToEnd()
            throw AccessError.notAllowed
        }
    }

    /// What a question of the person's puts an end to, and where it is noted. One of a guest leaves all of that as it is.
    private func isAsked(by question: String) {
        hasMemory = true
        memory.movedOn()
        shelf.endUndoDeleting()
        diary.begin(question)
        (ownDeed, copyWhenDone) = (nil, nil)
    }

    /// Where the answer points and marks from now on.
    func aimDrawings(at screens: [CapturedScreen]) {
        let places = screens.map(\.withoutPicture)  // this stays until the next question, and the pictures must not
        drawings.onPoint = { [weak self] in self?.point(at: $0, on: places) }
        drawings.onMark = { [weak self] in self?.onPoint?($0) }
        drawings.onDraw = { [weak self] in self?.draw($0) ?? 0 }
        drawings.onSetOut = { [weak self] in self?.setOut(on: $0, among: places) }
    }

    /// All of the answer is here, and every step is done. Remembers it and waits until the voice is done, too.
    /// - Parameter result: What Wisp or Claude said at the end of a task. It is shown as well: the panel had to go, and the sound may be off.
    private func complete(_ question: String, on screens: [CapturedScreen], showing result: String?) async throws {
        let hasActed = isActing
        isActing = false
        take(drawings.finish())
        if door.guest == nil, drawings.hasDrawnLast, ownDeed == .inFront { ownDeed = nil }  // a key that was pressed meanwhile is not what came last
        replyEnded()  // "done" and what Wisp says itself come after the last reply
        connector.answerEnded()
        let reply = answering
        let (words, target) = (reply?.words ?? "", reply?.target)
        let hasDrawn = drawings.hasDrawn || drawings.hasPointed
        let silent = hasActed ? Self.wordsForSteps : hasDrawn ? Drawings.wordsForSilence : target?.label ?? ""
        let answer = words.isEmpty ? silent : hasDrawn || hasActed ? AnswerSplitter.joined(words) : words
        guard !answer.isEmpty else { throw ClaudeError.emptyReply }
        if words.isEmpty { say(answer) }
        if door.guest == nil {
            // Not remembered, or Claude would learn to say it. What Wisp did in another app is no copy of its own.
            if !hasActed, let words = copyAnswer(to: question) { note(words) }
            copyAsPromised(answer)
            if hasActed || result != nil { showEnd(result, after: Self.lastSentence(of: answer), at: hasActed ? whereItIs : nil) }
            if hasActed, let whereItIs { sayIfHidden(whereItIs) }
        }

        warmNextHeadStart()
        let question = draft?.question ?? question  // with what they have said meanwhile
        (draft, answering) = (nil, nil)
        remember(Exchange(user: question, assistant: answer))
        door.answered(answer)
        if let target, !drawings.hasPointed, !hasActed, !hasMovedPage {
            drawings.lookAway()  // every other place did that when its line came, and a board may have come since
            point(at: target, on: screens)
        }
        try await waitForSpeechToEnd()
        try await tellTheRest()
        hands.answerWasHeard()
        phase = .idle
        endWasHeard()
        drawings.voiceEnded()
        guard target != nil || drawings.hasPointed || drawings.hasMarked || hasActed else { return }
        try await pause(for: Timing.pointLinger)
        leaveThePoint()
    }

    /// How it went, or what Claude asks back.
    private static func lastSentence(of answer: String) -> String {
        var last: String?
        answer.enumerateSubstrings(in: answer.startIndex..., options: .bySentences) { sentence, _, _, _ in last = sentence ?? last }
        return (last ?? answer).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether a question about a proof is about one that Wisp drew. No picture shows that one, and Claude gets its lines anyway.
    func isAboutBoard(_ question: String, marked: Traced, pointingAt pointedAt: OpenBoard?) -> Bool {
        guard marked.boards.isEmpty else { return true }
        guard !marked.isOnScreen, !drawings.boards.isEmpty else { return false }
        return ProofWords.meansBoard(question, isPointingAtOne: pointedAt != nil)
    }

    /// Speaks this after everything that waits already.
    func say(_ sentence: String) {
        if door.hears(sentence) { return }
        longWait.ends()
        let isFirst = phase != .speaking
        if isFirst, paused == nil { phase = .speaking }
        speaker.enqueue(sentence)
        if isFirst { mark(.firstSpeech) }
    }

    func mark(_ milestone: Milestone) {
        milestone.signpost()
        // Only the person lets go of the keys, also a moment before whatever a guest had asked for is stopped by that.
        (milestone == .released ? ownRecord : record).mark(milestone)
        onMilestone?(milestone)
    }

    private func remember(_ exchange: Exchange) {
        // What is held back of it may have been refused just now, and then none of it is sent again.
        if !tutor.isTakenBack { conversation = conversation.adding(exchange) }
        proofs.answered(exchange.assistant)
        drawings.handover.answered(exchange.assistant)
        guard door.guest == nil else { return }
        (lastQuestion, lastReply) = (Secrets.isOne(exchange.user) ? "" : exchange.user, exchange.assistant)  // it stands in the panel
        record.settle()
        writeDown(tutor.isTakenBack ? nil : exchange.assistant)
        shelf.answerEnded()
        instant.noteAnswer()
        door.newsWasTold()
    }

    /// Keeps the part of a cut-off answer that was spoken, so that "what do you mean by that?" still makes sense. A hint that was being
    /// told gets the rest of its lines on the board at once, so that there is no hole in it.
    func keepInterruptedReply() {
        if let heard = draft?.interrupted { remember(heard) }
        writeDown(nil)
        (draft, answering) = (nil, nil)
        _ = drawings.words(in: tutor.stopped())
    }

    private func point(at target: PointTarget, on screens: [CapturedScreen]) {
        guard let destination = screens.place(of: target, on: camera.displayFrames()) else { return }
        onPoint?(destination)
        if isHidden { return drawings.markPlace(target.label, at: destination) }
        drawings.showsPlace()
        let flight = overlay?.fly(to: destination, label: target.label, tint: drawings.tint(at: destination), within: Drawings.pointTime) ?? 0
        drawings.answer.arrival = drawings.now().addingTimeInterval(flight)
        inkComes(in: flight)
        speaker.paper.flies(for: flight)
    }
}

private extension HandsOutcome {
    /// The sentence that Claude ended a task with, if it did.
    var result: String? { if case let .done(sentence) = self, !sentence.isEmpty { sentence } else { nil } }
}
