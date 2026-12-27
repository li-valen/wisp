import WispCore

/// Tutor mode: one nudge first, and the rest of the help when it is asked for.
extension AppState {
    private enum Reply {
        static let on = "Tutor mode is on. Hints first."
        static let off = "Tutor mode is off."
        static let cutOff = "I was cut off there. Ask me again for the rest."
    }

    /// Between two lines of a drawing, about as long as Claude takes to write one.
    private static let inkPause: Duration = .milliseconds(160)

    var isTutoring: Bool { Switch.hintsFirst.isOn(in: defaults) }

    /// Whether Wisp answers this sentence by itself. An early request to Claude must not be sent for one of those.
    func isForTutor(_ sentence: String) -> Bool {
        switch TutorWords.wish(in: sentence) {
        case .mode: true
        case .next, .rest: tutor.rungsLeft > 0
        case nil: false
        }
    }

    /// Answers a sentence without a request, if it is one of the few that Wisp understands by itself. Returns false for a
    /// question to Claude.
    func tutorTakes(_ sentence: String) -> Bool {
        guard let wish = TutorWords.wish(in: sentence) else { return false }
        if case let .mode(isOn) = wish {
            defaults.set(isOn, forKey: Switch.hintsFirst.rawValue)
            cancel()
            tell([], as: sentence, ending: isOn ? Reply.on : Reply.off)
            return true
        }
        tutor.cut()  // a typed wish can come while the answer still arrives, and ends it like a spoken one
        guard tutor.rungsLeft > 0 else { return false }
        let isCutOff = tutor.ladder?.isCut == true
        cancel()
        tell(tutor.take(all: wish == .rest), as: sentence, ending: wish == .rest && isCutOff ? Reply.cutOff : nil)
        return true
    }

    /// Tells what was held back, the way an answer from Claude is told, and says `ending` after it.
    private func tell(_ rungs: [String], as question: String, ending: String?) {
        phase = .speaking
        run { [self] in
            // The answer so far tells the language better than "another hint" does.
            speaker.expectAnswer(to: rungs.isEmpty || lastReply.isEmpty ? question : lastReply)
            if !rungs.isEmpty { remember(Exchange(user: question, assistant: try await draw(rungs, as: question))) }
            draft = nil
            if let ending { say(ending) }
            try await waitForSpeechToEnd()
            phase = .idle
            drawings.voiceEnded()
        }
    }

    /// Draws and speaks the rungs. The first sentence comes at once, and after that the lines of a drawing come one by one.
    /// Returns the words.
    private func draw(_ rungs: [String], as question: String) async throws -> String {
        drawings.resume(isDrawing: isDrawing)
        var reply = ReplyDraft(question: question)
        for line in rungs.flatMap({ $0.split(separator: "\n") }) {
            if line.hasPrefix("@"), reply.interrupted != nil { try await pause(for: Self.inkPause) }
            let (next, sentences) = reply.appending(drawings.words(in: String(line) + "\n"))
            (reply, draft) = (next, next)
            sentences.forEach(say)
        }
        let (whole, sentences) = reply.appending(drawings.finish())
        (sentences + whole.finish()).forEach(say)
        let words = AnswerSplitter.joined(PointTagParser.parse(whole.text).spoken)
        if words.isEmpty { say(Drawings.wordsForSilence) }
        return words.isEmpty ? Drawings.wordsForSilence : words
    }
}
