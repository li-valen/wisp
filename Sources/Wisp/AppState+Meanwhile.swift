import os
import WispCore
import WispHandsCore
import WispVisuals

/// "No, the other one", "also add Sam", "what does kernel mean?": words for Claude in the middle of a task. The task goes on with them. Claude gets them with a
/// new look at once, and decides whether they change something, come afterwards or only want an answer.
extension AppState {
    /// - Parameters:
    ///   - marked: What was circled while they said it.
    ///   - look: What was on the screens then.
    /// - Returns: False if it is a question of its own. Then the task ends, unless it has just ended by itself.
    func tellTask(_ sentence: Sentence, marked: Traced = .nothing, seen look: Task<EarlyWork.Look, Error>? = nil) async throws -> Bool {
        guard isForTask(sentence) else { return false }
        let words = await theirWords(sentence, marked: marked, seen: look)
        try Task.checkCancellation()  // they may have pressed the keys once more
        let canWait = taskSlip.isPlaying && !TaskTalk.isAboutProgram(sentence.text)
        guard isActing, hands.hear(words, canWait: canWait) else { return false }
        headStart.stopAnswer()
        if canWait { notesWords(sentence.text) } else { dropsReply(for: sentence.text) }
        if paused != nil || !canWait {
            goOn()
            phase = .thinking
        }
        trail.fade()
        guard sentence.isSpoken, !Secrets.isOne(sentence.text) else { return true }  // others may see the screen
        speaker.paper.show(heard: sentence.text)
        return true
    }

    /// The same for a typed one. Nobody has held the keys, so nothing waits yet.
    func tellsTask(typed sentence: Sentence) -> Bool {
        guard canPause, !isHeld, isForTask(sentence) else { return false }
        pauseAnswer()
        typed.answered()
        run { [self] in
            guard try await !tellTask(sentence) else { return }
            dropPaused()
            ask(sentence.text)
        }
        return true
    }

    /// Proofs, LaTeX and hints have pictures and rules of their own, and nothing is clicked for them. So they are no part of a task.
    private func isForTask(_ sentence: Sentence) -> Bool {
        guard isActing, door.guest == nil, !sentence.text.isEmpty, !stopsWork(sentence) else { return false }
        return mayAct(on: sentence.text, check: proofs.following(sentence.text).map { _ in "" }, latex: LaTeXWords.wish(in: sentence.text))
    }

    /// "Stop", "pause", "stop writing", and also "stop, and say which one it is". Whoever says the word wants an end first of all.
    func stopsWork(_ sentence: Sentence) -> Bool {
        let command = instant.command(in: sentence.text, isSpoken: sentence.isSpoken, askedIn: sentence.askedIn?.app)
        // "I got it from here", while Wisp does a step of a guide for them, is about both.
        if guide.isOn, GuideWords.wish(in: sentence.text) == .stop { return true }
        return command?.wish == .stop || MotionRequest(sentence.text) == .stop || InstantWords.beginsWithStop(sentence.text)
    }

    // MARK: - What goes along

    private func theirWords(_ sentence: Sentence, marked: Traced, seen look: Task<EarlyWork.Look, Error>?) async -> TheirWords {
        let mayPoint = CoveredScreen.isMeant(in: sentence.text, language: headStart.settings.language)
        let boards = marked.boards + [sentence.board].compactMap { $0 }.filter { board in mayPoint && !marked.boards.contains { $0.id == board.id } }
        // Claude sees the window that it works in and nothing else as long as something else is in front.
        let isAboutScreen = !marked.places.isEmpty || mayPoint && hands.isBehind && boards.isEmpty
        let screens = isAboutScreen ? await screens(seen: look) : []
        let notes = boards.map { TraceNote.meaning($0.board) } + [marked.note(on: screens)].compactMap { $0 }
        return TheirWords(sentence.text, note: notes.isEmpty ? nil : notes.joined(separator: "\n\n"), pictures: Self.theirScreen(of: screens, marked))
    }

    /// None if there is no picture. The words count without one as well, and the task has its own way to say that it sees nothing.
    private func screens(seen look: Task<EarlyWork.Look, Error>?) async -> [CapturedScreen] {
        do { return if let look { try await look.valueForCaller.screens } else { try await captureScreens() } } catch {
            Self.meanwhileLog.error("No picture of what they mean: \(String(describing: type(of: error)))")
            return []
        }
    }
    private static let meanwhileLog = Logger(subsystem: "com.valen.wisp", category: "task")

    /// The one where they have circled something, or else the one with the pointer. All of them would only take longer.
    private static func theirScreen(of screens: [CapturedScreen], _ marked: Traced) -> [HandsPicture] {
        let circled = marked.places.last?.area
        let meant = screens.firstIndex { screen in circled.map { screen.displayFrame.intersects($0) } ?? screen.hasCursor } ?? screens.indices.first
        return meant.map { [TaskCamera.pictures(of: screens)[$0].labelled("Screen \($0 + 1) as they saw it when they said that")] } ?? []
    }

    // MARK: - The reply before

    /// The program that plays now goes on, and Claude hears of it when that is over.
    private func notesWords(_ words: String) {
        hands.log.heard(words)
        diary.goesOn(with: words)
        typed.answered()
    }

    /// Nothing more of it is said, drawn or done. What they have heard of it stays in the talk.
    private func dropsReply(for words: String) {
        speaker.stop()
        speaker.expectAnswer(to: words)
        drawings.dropsReply()
        if let (next, heard) = draft?.turning(to: words) { (draft, answering) = (next, answering?.ending(heard)) }
        hands.log.heard(words)
        diary.goesOn(with: words)
        ownDeed = nil
        typed.answered()
    }
}

private extension HandsPicture {
    func labelled(_ label: String) -> HandsPicture { HandsPicture(jpeg: jpeg, label: label, screen: screen) }
}
