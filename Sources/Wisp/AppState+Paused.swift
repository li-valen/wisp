import WispCore
import WispHandsCore

/// An answer that waits while something is said in the middle of it.
struct PausedAnswer {
    let work: Task<Void, Never>
    let phase: AppState.Phase
}

/// "Scroll down" in the middle of an answer is no new question: it is done, and the answer goes on. So holding the keys only pauses the answer, both
/// its voice and what still arrives. "Speak slower" is one as well. As soon as the words cannot become such a command any more, the answer is over.
extension AppState {
    static let wordsForLater = "I'll copy it when it is all there."
    static let poll: Duration = .milliseconds(30)

    /// Whether Wisp is saying or writing something, or about to.
    var isAnswering: Bool { phase == .thinking || phase == .speaking }
    /// Whether that could go on after a pause. What is for a guest does not: the person comes first. And before a question is on its way there is nothing to
    /// wait for.
    var canPause: Bool { door.guest == nil && replyTask != nil && (draft != nil || phase == .speaking) }

    // MARK: - Waiting

    /// The keys have been down for long enough.
    func takeOver() {
        if paused != nil {
            replyTask?.cancel()  // the command before this one
            replyTask = nil
        } else if canPause {
            pauseAnswer()
            overlay?.returnHome()
            drawings.answer.isPointing = false  // and it does not fly back if this was no question
        } else {
            if isActing { press?.hasStoppedTask = true }
            stopReply(keepsMarks: true)
        }
        trail.fade()
        phase = .listening
    }

    /// If one waits already, what was done beside it last is over.
    func pauseAnswer() {
        guard let work = replyTask else { return }
        guard paused == nil else { return work.cancel() }
        (paused, replyTask) = (PausedAnswer(work: work, phase: phase), nil)
        inkTask?.cancel()  // what it was flying to comes once more
        speaker.pause()
        drawings.pause()
    }

    // MARK: - No question after all

    func finishTap(_ tap: Press) {
        abandonListening(isTap: true)
        handsFree.tapBegan = tap.startedAt
        noteTap(from: wentDown(tap), to: .now)
        handsFree.tapBegan = nil
        if !isHandsFree { dictation.letsGo() }
    }

    /// A single modifier is only reported once it has been down for a moment.
    private func wentDown(_ tap: Press) -> ContinuousClock.Instant { tap.startedAt - (shortcuts.shortcut.isLone ? ChordState.loneWait : .zero) }

    /// Whether what was held a bit longer than a tap is one all the same: it comes right behind others, and nothing was understood.
    func isSlowTap(_ press: Press) -> Bool {
        guard press.way == .keys, press.startedAt.duration(to: .now) < TapsInARow.longestTap, dictation.isWordless else { return false }
        return handsFree.isThirdAwaited || shortcuts.isBehindATap(wentDown(press))
    }

    /// The first of several may be just as slow. Nobody knows that yet, so it is a question as well, which the next tap ends.
    func countsAsFirstTap(_ press: Press) {
        handsFree.isThirdAwaited = false
        guard press.way == .keys, press.startedAt.duration(to: .now) < TapsInARow.longestTap else { return }
        _ = shortcuts.tapsInARow(from: wentDown(press), to: .now, isAwaited: false)
    }

    /// The keys were not held for a question after all. What was heard is thrown away, a paused answer goes on, and a message is there again.
    /// - Parameter isTap: It may be the third one, and then the microphone stays on.
    func abandonListening(isTap: Bool = false) {
        guard let press else { return }
        endPress()
        dropHeadStart()
        dictation.cancel()
        if !isHandsFree, !isTap { dictation.letsGo() }
        if paused == nil {
            speaker.resume()
            if phase == .listening { phase = press.before }
        } else if replyTask == nil {
            goOn()
        }
        if press.hasStoppedTask { showStop() }
    }

    // MARK: - Going on

    /// An answer comes by here before it does anything that can be seen or heard.
    func waitWhilePaused() async throws {
        while paused != nil { try await pause(for: Self.poll) }
    }

    func goOn() {
        guard let waiting = paused else {
            // The answer is over, and what was done beside it was the last that went on.
            if isAnswering { phase = .idle }
            return
        }
        record.goesOn()
        phase = speaker.isSpeaking ? .speaking : waiting.phase  // before `paused`, or More would close
        (paused, replyTask) = (nil, waiting.work)
        speaker.resume()
        drawings.goesOn()
    }

    /// It is over after all. Whatever has stopped it goes on.
    func dropPaused() {
        guard let waiting = paused else { return }
        logTaskEnd()
        if isActing { stoppedLog = hands.log }
        waiting.work.cancel()
        paused = nil
        // The words may still be about the marks, and `ownAnswer` takes them away once it knows.
        windDown(keepsMarks: true)
        if phase == .thinking, isShowingMore { isShowingMore = false }  // nobody knew until now
    }

    /// Call it with every word that is heard, before anything else is made of them: a question that goes out early has to know what was
    /// answered until then.
    func heardWhilePaused(_ soFar: String) {
        if isActing { return heardInTask(soFar) }
        guard paused != nil, !instant.mayTake(soFar), !mayChangePace(soFar), !(isWritingText && CopyWords.mayBecomeWish(soFar)) else { return }
        dropPaused()
    }

    // MARK: - What can be done meanwhile

    /// Does it beside the answer, which then goes on. False for every other sentence.
    func doBesideAnswer(_ sentence: Sentence) async throws -> Bool {
        if isActing { return try await doBesideTask(sentence) }
        if copiesLater(sentence) || changesPaceOfAnswer(sentence) { return true }
        guard let command = commandBeside(sentence) else { return false }
        headStart.stopAnswer()
        instant.remember(command)
        let news = try await carryOut(command, for: sentence) { [self] in pageMoves() }
        try Task.checkCancellation()  // the next command may be here, and then the answer waits for that one
        guard news != .shows(Self.wordsForStopped) else {  // with Escape, and whoever wants quiet wants it from all of it
            cancel()
            showNews(Self.wordsForStopped)
            return true
        }
        goOn()
        guard let news else { return true }
        // How loud it is they hear, because Wisp talks on.
        if command.wish.isAboutSound, case .shows = news { notice = news.words } else { showNews(news.words) }
        return true
    }

    /// What the answer has marked moves away under the marks, and what it would mark from here on has moved already.
    func pageMoves() {
        drawings.screenChanges(.none)
        overlay?.returnHome()
        hasMovedPage = true
    }

    /// The same for a typed one. Nobody has held the keys, so nothing waits yet.
    func doBesideAnswer(typed sentence: Sentence) -> Bool {
        if isActing { return doBesideTask { besideTask(sentence) } }
        guard canPause, !isHeld, isLater(sentence) || isAboutPace(sentence) || commandBeside(sentence) != nil else { return false }
        pauseAnswer()
        typed.answered()
        run { [self] in _ = try await doBesideAnswer(sentence) }
        return true
    }

    private func commandBeside(_ sentence: Sentence) -> InstantHands.Command? {
        guard !sentence.isAboutScreen, let command = instant.command(in: sentence.text, askedIn: sentence.askedIn?.app) else { return nil }
        switch command.wish {
        case .scroll: return command
        // "A bit louder" is mostly said while Wisp talks. "Make it softer" can be about what it writes.
        case .key, .volume, .shot: return isAboutSomethingElse(command.wish, sentence) ? nil : command
        case .browserKey, .click, .again, .stop, .open, .type, .answer: return nil
        }
    }

    // MARK: - Copying what is still being written

    private var isWritingText: Bool { draft != nil && drawings.isWritingText }

    /// "Copy that" while Wisp writes it, and "copy your answer" as long as that still arrives. In the middle of a task that is the one before.
    func isLater(_ sentence: Sentence) -> Bool {
        guard draft != nil, !sentence.isAboutScreen, sentence.parts.isEmpty, sentence.board.map(drawings.wasJustWritten) ?? true else { return false }
        return isWritingText && CopyWords.wish(in: sentence.text) != nil || !isActing && AnswerWords.use(in: sentence.text) == .copy
    }

    private func copiesLater(_ sentence: Sentence) -> Bool {
        guard isLater(sentence) else { return false }
        headStart.stopAnswer()
        copyWhenDone = Sentence(text: sentence.text)  // without the board as it is now, which is not all of it
        goOn()
        showNews(Self.wordsForLater)
        return true
    }

    /// All of the answer is here. A text on a board is what they want of it, and without one its words.
    func copyAsPromised(_ answer: String) {
        guard let sentence = copyWhenDone else { return }
        copyWhenDone = nil
        if case let .says(words)? = boardCopyAnswer(to: sentence) { note(words) } else if AnswerWords.use(in: sentence.text) == .copy {
            note(clipboard.write(answer) ? "Copied." : LaTeXCopy.notWritten.words)
        } else { return }
        ownDeed = .elsewhere
    }
}

extension InstantHands.News {
    /// An answer is being spoken, so these are only shown.
    var words: String { switch self { case let .says(words), let .shows(words): words } }
}
