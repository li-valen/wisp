import WispCore

/// Tutor mode: one nudge first, and the rest of the help when it is asked for.
extension AppState {
    /// These call the mode what the switch in the panel is called.
    private enum Reply {
        static let on = "\(Switch.hintsFirst.title) is on."
        static let off = "\(Switch.hintsFirst.title) is off."
        static let onlySolution = "Only the solution is left. Say show me when you want it."
    }

    /// Between two lines of a drawing, about as long as Claude takes to write one.
    private static let inkPause: Duration = .milliseconds(160)

    var isTutoring: Bool { Switch.hintsFirst.isOn(in: defaults) }

    /// Hints are for problems to solve. Whoever wants a proof checked, the LaTeX of a formula or something done gets just that, also with
    /// the mode on.
    /// - Parameter check: What `proofs` says about the question, or nil when it asks for no check.
    func wantsHints(for question: String, check: String?, marked: Traced = .nothing) -> Bool {
        isTutoring && door.guest == nil && check == nil && guideNote(for: question) == nil && LaTeXNote.text(for: question) == nil && !isHandover(question, marked: marked, check: check)
    }

    /// Tells more of the last answer, or switches the mode. Returns nil for a question to Claude.
    func tutorAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let wish = TutorWords.wish(in: sentence.text) else { return nil }
        // Beside a task only the switch. More help is something to say, and that is Claude's or takes the voice.
        if isBesideTask { guard case .mode = wish else { return nil } }
        let goesOn = TutorWords.goesOn(sentence.text)
        // Something that was circled on a screen is not the last hint. Claude sees it, and is told how much was heard.
        let isForLadder = !sentence.isAboutScreen && tutor.answers(goesOn: goesOn) && (goesOn || !drawings.hasLostBoard)
        switch wish {
        case .next, .rest:
            guard isForLadder else { return nil }
            tellMore(all: wish == .rest, as: sentence.text)
            return .done
        case .answers:
            let news = isTutoring ? Reply.off : nil
            defaults.set(false, forKey: Switch.hintsFirst.rawValue)
            if isForLadder {
                tellMore(all: true, as: sentence.text, after: news)
                return .done
            }
            // The answers are Claude's to give. That the mode is off is said while Claude thinks, which is no answer yet.
            guard let news else { return nil }
            speaker.expectAnswer(to: sentence.text)
            speaker.enqueue(news)
            notice = news
            return nil
        case let .mode(isOn):
            defaults.set(isOn, forKey: Switch.hintsFirst.rawValue)
            return .says(isOn ? Reply.on : Reply.off)
        }
    }

    /// The buttons in the panel. They always mean the ladder that is there.
    func pressedForMore(all: Bool) {
        guard ownTutor.takesPress() else { return }
        tellMore(all: all, as: all ? "Show me" : "Another hint")
        record.begin(isSpoken: false)
    }

    // MARK: - Holding back

    /// The end of what is for now, once all of that is here. What is held back goes on arriving.
    func restForNow(readingOn pieces: AsyncThrowingStream<String, Error>) -> String {
        tutor.finish(readingOn: pieces) { [weak self] in self?.heldBackFailed($0) }
    }

    /// What was held back did not arrive whole. The ladder then ends with the last whole rung, and Claude is asked again when the
    /// person wants more. An answer that was refused must not be sent again with the next question.
    private func heldBackFailed(_ error: Error) {
        guard (connector.failure(from: error) as? ClaudeError)?.alike == .refused else { return }
        // Somebody else may be answered by now, and nothing was held back for them.
        ownConversation = ownConversation.withdrawing(ownTutor.question)
        diary.withdraw(ownTutor.question)
        ownTutor.withdraw()
    }

    // MARK: - Telling what was held back

    /// Tells the next rung, or all of them, the way an answer from Claude is told. Rungs that still arrive are waited for, and
    /// what never came is asked for. Whoever only wants a hint does not get the solution, which cannot be unheard.
    private func tellMore(all: Bool, as wish: String, after opening: String? = nil) {
        cancel()
        phase = tutor.offer.left > 0 || opening != nil ? .speaking : .thinking
        run { [self] in
            // The answer so far tells the language better than "another hint" does.
            speaker.expectAnswer(to: lastReply.isEmpty ? wish : lastReply)
            if let opening {
                speaker.captions.inBubble = opening  // the rest may be drawn at once, and no caption stands beside that
                note(opening)
            }
            drawings.resume(isDrawing: isDrawing)
            var told: [String] = []
            while all || (told.isEmpty && !drawings.hasDrawn), let rung = try await nextRung(all: all) { told = try await tell(rung, after: told) }
            _ = drawings.finish()
            if told.isEmpty, drawings.hasDrawn { told = hear([Drawings.wordsForSilence], after: told) }
            if !all, told.isEmpty, tutor.offer.isOnlySolution { return try await tell(Reply.onlySolution, answering: wish) }
            let isMissing = told.isEmpty || (all && tutor.ladder != nil)
            if isMissing { return try await askForMore(wish) }
            try await endTelling()
        }
    }

    private func nextRung(all: Bool) async throws -> String? {
        if !all, try await tutor.isAtSolution() { return nil }
        return try await tutor.next()
    }

    /// Draws and speaks one rung. The first sentence comes at once, and after that the lines of a drawing come one by one.
    /// Returns all the sentences that were told until now.
    private func tell(_ rung: String, after earlier: [String]) async throws -> [String] {
        var (told, chunker) = (earlier, SpeechChunker())
        while let line = tutor.untold.first {
            try await waitWhilePaused()
            if isDrawing, !told.isEmpty, line.hasPrefix("@") { try await pause(for: Self.inkPause) }
            tutor.toldLine()
            let (next, sentences) = chunker.appending(drawings.words(in: line + "\n"))
            chunker = next
            told = hear(sentences, after: told)
            drawings.wordsCame()
        }
        return hear(chunker.finish(), after: told)
    }

    /// Speaks the sentences, and remembers them with the answer that they belong to.
    private func hear(_ sentences: [String], after earlier: [String]) -> [String] {
        guard !sentences.isEmpty else { return earlier }
        sentences.forEach(say)
        let told = earlier + sentences
        conversation = conversation.continuing(tutor.question, with: sentences.joined(separator: " "))
        diary.goOn(tutor.question, with: sentences.joined(separator: " "))
        lastReply = told.joined(separator: " ")
        return told
    }

    /// The answer was cut off before this part, or there was nothing in it. A failure waits until the voice is done.
    private func askForMore(_ wish: String) async throws {
        if !speaker.isSpeaking { phase = .thinking }
        do {
            try await respond(to: wish, on: try await captureScreens(), isForMore: true)
        } catch {
            try await waitForSpeechToEnd()
            throw error
        }
    }

    private func endTelling() async throws {
        try await waitForSpeechToEnd()
        try await tellTheRest()
        phase = .idle
        drawings.voiceEnded()
    }
}
