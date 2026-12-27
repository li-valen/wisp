import WispCore

/// An answer from Claude, from the question that goes out to the last word.
extension AppState {
    /// - Parameter pointedAt: The open board that the pointer was on.
    func respond(
        to question: String, on screens: [CapturedScreen], marked: Traced = .nothing, pointingAt pointedAt: OpenBoard? = nil
    ) async throws {
        // From here on only these screens count: one of them is sharper when a proof is checked, and marks are measured in its pixels.
        let (check, screens) = try await proofs.prepare(
            question, on: screens, via: connection.kind, model: model, isDrawing: isDrawing,
            isAboutBoard: isAboutBoard(question, marked: marked, pointingAt: pointedAt)
        )
        hasMemory = true
        shelf.endUndoDeleting()
        speaker.expectAnswer(to: question)
        let places = screens.map(\.withoutPicture)  // this stays until the next question, and the pictures must not
        drawings.onPoint = { [weak self] in self?.point(at: $0, on: places) }
        drawings.onMark = { [weak self] in self?.onPoint?($0) }
        let isHinting = wantsHints(for: question, check: check)
        let board = drawings.begin(
            question: question, on: screens, isDrawing: isDrawing, circled: marked.boards.map(\.id), marksStay: check != nil,
            isGrowing: isHinting, isReading: LaTeXNote.text(for: question) != nil
        )
        tutor.begin(isOn: isHinting, for: question)
        let pieces = try await connector.ask(ScreenQuestion(
            prompt: prompt(for: question, board: board, marked: marked, check: check, on: screens),
            images: screens.map(\.image) + marked.closeUps, history: conversation.exchanges, model: model, system: system
        ))
        mark(.asked)
        let reply = PointTagParser.parse(try await speak(pieces, answering: question))
        let hasDrawn = drawings.hasDrawn || drawings.hasPointed
        let silent = hasDrawn ? Drawings.wordsForSilence : reply.target?.label ?? ""
        let answer = reply.spoken.isEmpty ? silent : hasDrawn ? AnswerSplitter.joined(reply.spoken) : reply.spoken
        guard !answer.isEmpty else { throw ClaudeError.emptyReply }
        if reply.spoken.isEmpty { say(answer) }
        if let words = copyAnswer(to: question) { note(words) }  // not remembered, or Claude would learn to say it

        draft = nil
        remember(Exchange(user: question, assistant: answer))
        if let target = reply.target, !drawings.hasPointed { point(at: target, on: screens) }
        try await waitForSpeechToEnd()
        phase = .idle
        drawings.voiceEnded()
        guard reply.target != nil || drawings.hasPointed else { return }
        try await pause(for: Timing.pointLinger)
        overlay?.returnHome()
    }

    /// Whether a question about a proof is about one that Wisp drew. No picture shows that one, and Claude gets its lines anyway.
    private func isAboutBoard(_ question: String, marked: Traced, pointingAt pointedAt: OpenBoard?) -> Bool {
        guard marked.boards.isEmpty else { return true }
        guard !marked.isOnScreen, !drawings.boards.isEmpty else { return false }
        return ProofWords.meansBoard(question, isPointingAtOne: pointedAt != nil)
    }

    /// Draws each draw line and speaks each sentence as soon as it is complete. Returns all the words, an old point tag included.
    private func speak(_ pieces: AsyncThrowingStream<String, Error>, answering question: String) async throws -> String {
        var reply = ReplyDraft(question: question)
        var isFirst = true
        for try await delta in pieces {
            try Task.checkCancellation()
            if isFirst { mark(.firstText) }
            isFirst = false
            typed.answered()
            let (next, sentences) = reply.appending(drawings.words(in: tutor.words(in: delta)))
            reply = next
            draft = next
            if drawings.hasDrawn || drawings.hasPointed { trail.fade() }
            sentences.forEach(say)
            if tutor.isHolding { break }  // the tutor reads on
        }
        // A cancelled AsyncThrowingStream ends quietly, so a cut-off reply would look complete without this check.
        try Task.checkCancellation()
        let (whole, sentences) = reply.appending(lastWords(readingOn: pieces))
        (sentences + whole.finish()).forEach(say)
        return whole.text
    }

    /// Speaks this after everything that waits already.
    func say(_ sentence: String) {
        let isFirst = phase != .speaking
        if isFirst { phase = .speaking }
        speaker.enqueue(sentence)
        if isFirst { mark(.firstSpeech) }
    }

    func mark(_ milestone: Milestone) {
        milestone.signpost()
        onMilestone?(milestone)
    }

    private func remember(_ exchange: Exchange) {
        lastReply = exchange.assistant
        conversation = conversation.adding(exchange)
        shelf.answerEnded()
        proofs.answered(exchange.assistant)
    }

    /// Keeps the part of a cut-off answer that was spoken, so that "what do you mean by that?" still makes sense. A hint that was being
    /// told gets the rest of its lines on the board at once, so that there is no hole in it.
    func keepInterruptedReply() {
        if let heard = draft?.interrupted { remember(heard) }
        draft = nil
        _ = drawings.words(in: tutor.stopped())
    }

    private func point(at target: PointTarget, on screens: [CapturedScreen]) {
        guard let destination = screens.place(of: target, on: camera.displayFrames()) else { return }
        drawings.lookAway()
        onPoint?(destination)
        overlay?.fly(to: destination, label: target.label)
    }
}
