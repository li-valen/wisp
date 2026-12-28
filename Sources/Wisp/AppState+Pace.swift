import WispCore

/// How fast Wisp speaks, and its last answer once more. Claude knows nothing of its voice and could only claim to change it.
extension AppState {
    private enum Pace {
        /// One step of the slider can hardly be heard.
        static let step = VoiceStyle.speedStep * 2
        static let slower = "Okay, a bit slower.", slowest = "This is as slow as I can speak."
        static let faster = "Okay, a bit faster.", fastest = "This is as fast as I can speak."
    }

    /// "Speak slower", "say that again". Nil for a question to Claude.
    /// - Parameter isVague: "Slower" alone, which is asked only after everything that can move.
    func paceAnswer(to sentence: Sentence, isVague: Bool) -> OwnAnswer? {
        guard let wish = PaceWords.wish(in: sentence.text), PaceWords.isVague(sentence.text) == isVague, !sentence.isAboutScreen else { return nil }
        switch wish {
        case .slower: return changesPace(by: -Pace.step)
        case .faster: return changesPace(by: Pace.step)
        case .again: return saysAgain()
        }
    }

    /// The line about it is said in the new pace already, and the slider under More has moved.
    private func changesPace(by step: Double) -> OwnAnswer? {
        guard let voice = speaker.natural else { return nil }
        let next = VoiceStyle(name: voice.style.name, speed: voice.style.speed + step), isSlower = step < 0
        guard abs(next.speed - voice.style.speed) > VoiceStyle.speedStep / 2 else { return .says(isSlower ? Pace.slowest : Pace.fastest) }
        voice.use(next)
        return .says(isSlower ? Pace.slower : Pace.faster)
    }

    /// The same words once more, and what they are about stays on the screen. Beside a task it is what was said of that. Nil if nothing was said.
    private func saysAgain() -> OwnAnswer? {
        let words = isBesideTask ? draft?.interrupted?.assistant ?? lastReply : lastReply
        guard !words.isEmpty else { return nil }
        guard !isBesideTask else { return .says(words) }
        drawings.hasErasedOne = true  // so the marks stay
        phase = .thinking
        runCommand { [self] in
            typed.answered()
            speaker.expectAnswer(to: lastQuestion)
            let (rest, sentences) = SpeechChunker().appending(words)
            (sentences + rest.finish()).forEach(say)
            try await waitForSpeechToEnd()
            phase = .idle
        }
        return .done
    }
}
