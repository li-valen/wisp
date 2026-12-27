import WispCore

/// Tutor mode: one nudge first, and the rest of the help when it is asked for.
extension AppState {
    private enum Reply {
        static let on = "Tutor mode is on. Hints first."
        static let off = "Tutor mode is off."
    }

    /// Between two lines of a drawing, about as long as Claude takes to write one.
    private static let inkPause: Duration = .milliseconds(160)

    var isTutoring: Bool { Switch.hintsFirst.isOn(in: defaults) }

    /// Answers a sentence without a request, if it is one of the few that Wisp understands by itself. Returns false for a
    /// question to Claude.
    func tutorTakes(_ sentence: String) -> Bool {
        guard let wish = TutorWords.wish(in: sentence) else { return false }
        let goesOn = TutorWords.goesOn(sentence)
        let isForLadder = tutor.answers(goesOn: goesOn) && (goesOn || !drawings.hasLostBoard)
        switch wish {
        case .next, .rest:
            guard isForLadder else { return false }
            tellMore(all: wish == .rest, as: sentence)
        case .answers:
            defaults.set(false, forKey: Switch.hintsFirst.rawValue)
            if isForLadder { tellMore(all: true, as: sentence, after: Reply.off) } else { tellMode(as: sentence) }
        case let .mode(isOn):
            defaults.set(isOn, forKey: Switch.hintsFirst.rawValue)
            tellMode(as: sentence)
        }
        return true
    }

    /// The buttons in the panel. They always mean the ladder that is there.
    func pressedForMore(all: Bool) {
        guard tutor.takesPress() else { return }
        tellMore(all: all, as: all ? "Show me" : "Another hint")
    }

    private func tellMode(as sentence: String) {
        cancel()
        phase = .speaking
        run { [self] in
            speaker.expectAnswer(to: sentence)
            say(isTutoring ? Reply.on : Reply.off)
            try await endTelling()
        }
    }

    // MARK: - Holding back

    /// The last words that are for now, once all that is for now is here. What is held back goes on arriving.
    func lastWords(readingOn pieces: AsyncThrowingStream<String, Error>) -> String {
        drawings.words(in: tutor.finish(readingOn: pieces) { [weak self] in self?.heldBackFailed($0) }) + drawings.finish()
    }

    /// What was held back did not arrive whole. The ladder then ends with the last whole rung, and Claude is asked again when the
    /// person wants more. An answer that was refused must not be sent again with the next question.
    private func heldBackFailed(_ error: Error) {
        guard connector.failure(from: error) as? ClaudeError == .refused else { return }
        conversation = conversation.withdrawing(tutor.question)
        tutor.withdraw()
    }

    // MARK: - Telling what was held back

    /// Tells the next rung, or all of them, the way an answer from Claude is told. Rungs that still arrive are waited for, and
    /// what never came is asked for.
    private func tellMore(all: Bool, as wish: String, after opening: String? = nil) {
        cancel()
        phase = tutor.offer.left > 0 || opening != nil ? .speaking : .thinking
        run { [self] in
            // The answer so far tells the language better than "another hint" does.
            speaker.expectAnswer(to: lastReply.isEmpty ? wish : lastReply)
            if let opening { say(opening) }
            drawings.resume(isDrawing: isDrawing)
            var told: [String] = []
            while all || (told.isEmpty && !drawings.hasDrawn), let rung = try await tutor.next() { told = try await tell(rung, after: told) }
            _ = drawings.finish()
            if told.isEmpty, drawings.hasDrawn { told = hear([Drawings.wordsForSilence], after: told) }
            let isMissing = told.isEmpty || (all && tutor.ladder != nil)
            if isMissing { return try await askForMore(wish) }
            try await endTelling()
        }
    }

    /// Draws and speaks one rung. The first sentence comes at once, and after that the lines of a drawing come one by one.
    /// Returns all the sentences that were told until now.
    private func tell(_ rung: String, after earlier: [String]) async throws -> [String] {
        var (told, chunker) = (earlier, SpeechChunker())
        while let line = tutor.untold.first {
            if isDrawing, !told.isEmpty, line.hasPrefix("@") { try await pause(for: Self.inkPause) }
            tutor.toldLine()
            let (next, sentences) = chunker.appending(drawings.words(in: line + "\n"))
            chunker = next
            told = hear(sentences, after: told)
        }
        return hear(chunker.finish(), after: told)
    }

    /// Speaks the sentences, and remembers them with the answer that they belong to.
    private func hear(_ sentences: [String], after earlier: [String]) -> [String] {
        guard !sentences.isEmpty else { return earlier }
        sentences.forEach(say)
        let told = earlier + sentences
        conversation = conversation.continuing(tutor.question, with: sentences.joined(separator: " "))
        lastReply = told.joined(separator: " ")
        return told
    }

    /// The answer was cut off before this part, or there was nothing in it. A failure waits until the voice is done.
    private func askForMore(_ wish: String) async throws {
        if !speaker.isSpeaking { phase = .thinking }
        do {
            try await respond(to: wish, on: try await captureScreens())
        } catch {
            try await waitForSpeechToEnd()
            throw error
        }
    }

    private func endTelling() async throws {
        try await waitForSpeechToEnd()
        phase = .idle
        drawings.voiceEnded()
    }
}
