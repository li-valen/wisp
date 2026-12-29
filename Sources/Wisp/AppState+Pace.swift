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
        case .again: return saysAgain(isVague: isVague)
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

    // MARK: - In the middle of an answer

    /// Whether an answer waits for these words because they can still ask for another pace.
    func mayChangePace(_ soFar: String) -> Bool { speaker.natural != nil && PaceWords.mayChangePace(soFar) }

    /// "Speak slower" is mostly said in the middle of what is too fast. "Slower" alone is about what moves, if that was shown last.
    func isAboutPace(_ sentence: Sentence) -> Bool {
        guard speaker.natural != nil, !sentence.isAboutScreen, let wish = PaceWords.wish(in: sentence.text), wish != .again else { return false }
        return !PaceWords.isVague(sentence.text) || !isAboutMotion(sentence)
    }

    /// The answer goes on in the new pace. That can be heard, so nobody has to be told.
    func changesPaceOfAnswer(_ sentence: Sentence) -> Bool {
        let before = speaker.natural?.style
        guard isAboutPace(sentence), case let .says(words)? = paceAnswer(to: sentence, isVague: PaceWords.isVague(sentence.text)) else { return false }
        headStart.stopAnswer()
        let isAnother = speaker.natural?.style != before
        if isAnother { speaker.changesPace() }
        goOn()
        if isAnother { notice = words } else { showNews(words) }
        return true
    }

    // MARK: - Once more

    /// The same words once more, with everything that was shown with them. Beside a task it is only what was said of that. Nil if nothing was said, or for "show me again"
    /// if nothing was shown.
    private func saysAgain(isVague: Bool) -> OwnAnswer? {
        let words = isBesideTask ? draft?.interrupted?.assistant ?? lastReply : drawings.told.isStep ? drawings.told.words : lastReply
        guard !words.isEmpty else { return nil }
        guard !isBesideTask else { return isVague ? nil : .says(words) }
        let told = shownAgain(with: words)
        guard !isVague || told != nil else { return nil }
        drawings.hasErasedOne = told == nil  // nothing comes in their place, so the marks stay
        phase = .thinking
        runCommand { [self] in try await tellAgain(words, showing: told) }
        return .done
    }
}
