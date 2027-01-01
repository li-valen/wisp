import Foundation
import WispCore
import WispHandsCore

/// What is said while Wisp works. A task goes on unless they mean to stop it: with "stop", Esc twice or the button. What is for Claude goes into the task, see
/// AppState+Meanwhile.swift. A tap of the keys, words that nobody understood and whatever can be done without Claude leave it as it is, with its memory, its slip and
/// what it waits for. While they talk its hands rest.
extension AppState {
    static let wordsForYes = "That takes a click on Go ahead."
    static let wordsForNothingUnderstood = "I didn't catch that."
    static let wordsForNothingToUndo = "I can't undo that one."

    /// What is left to do of a sentence. Throws when it could not be done.
    typealias Beside = @MainActor () async throws -> InstantHands.News?

    /// Whether a task waits until it is known what they say.
    var hasTaskWaiting: Bool { paused != nil && isActing }

    /// Holding the keys, and until what was said is done.
    func talkChanged() { hands.isResting = press.map { $0.way != .handsFree } ?? false || paused != nil || mayStillGoOn }

    /// Returns once they do not talk any more, and whatever they have said is done. If it was for this answer to end, that is cancelled.
    func waitWhileTheyTalk() async throws {
        while isHeld || paused != nil { try await pause(for: Self.poll) }
    }

    // MARK: - The words

    /// The hold that ends now. The timer that has a task wait can be a moment later than the keys.
    func pressAtRelease() -> Press? {
        if let press, isActing, paused == nil, press.startedAt.duration(to: .now) >= Timing.shortestQuestion { takeOver() }
        return press
    }

    /// Nil if the recognizer has failed in the middle of a task, which goes on.
    func transcript(askedIn app: pid_t?) async throws -> String? {
        do {
            let transcript = try await dictation.finish { [instant] in instant.isComplete($0, askedIn: app) }
            try Task.checkCancellation()
            return transcript
        } catch {
            guard hasTaskWaiting, !Task.isCancelled else { throw error }
            leaveTaskAlone(saying: Self.wordsForNothingUnderstood)
            return nil
        }
    }

    /// "Stop" ends it as soon as the recognizer has stayed with the word for a moment, and not once the keys are up: "stock" begins with it as well. Whatever
    /// they say after that is heard all the same.
    /// - Parameter isSettled: The recognizer itself says that nothing came after it, so most of the wait is over.
    func heardInTask(_ soFar: String, isSettled: Bool = false) {
        stopping?.cancel()
        guard let press, instant.command(in: soFar)?.wish == .stop, isSettled || !dictation.tellsSettled, dictation.certainty ?? 1 >= SpokenProof.certain else { return }
        let isLong = drawings.motion.mayFreeze || drawings.isFilming
        let rest = isSettled ? (isLong ? Self.longWordRest - Self.settledRest : .zero) : isLong ? Self.longWordRest : Self.wordRest
        stopping = Task {
            do { try await pause(for: rest) } catch { return }  // there are more words, or other ones
            guard isActing, self.press?.startedAt == press.startedAt else { return }
            self.press?.hasStoppedTask = true
            taskEnd = .words
            if paused == nil { stopReply(keepsMarks: true) } else { dropPaused() }
            phase = .listening  // also in the first moment, when nothing has waited yet
            connector.warm(model: model, system: system)
        }
    }

    /// The long one is for "stop the animation" and "stop the video".
    private static let wordRest: Duration = .milliseconds(200), longWordRest: Duration = .milliseconds(500)
    /// How long words have stayed the same at least once they are said to have settled: see `LiveText`.
    private static let settledRest: Duration = .milliseconds(350)

    /// Nil for "stop", and for what only Claude can do.
    func besideTask(_ sentence: Sentence) -> Beside? {
        let command = instant.command(in: sentence.text, isSpoken: sentence.isSpoken, askedIn: sentence.askedIn?.app)
        guard command?.wish != .stop else { return nil }
        // "That's all" is about whoever listens then, and not about the task.
        if isHandsFree, HandsFreeWords.endsIt(sentence.text) {
            endHandsFree()
            return { nil }
        }
        if command == nil, InstantWords.leavesTaskAlone(sentence.text) {
            let words = hands.log.openQuestion == nil ? nil : Self.wordsForYes
            return { words.map { .shows($0) } }
        }
        if isLater(sentence) {
            copyWhenDone = Sentence(text: sentence.text)
            return { .shows(Self.wordsForLater) }
        }
        if let own = ownAnswerBeside(sentence) { return { if case let .says(words) = own { .shows(words) } else { nil } } }
        if isAboutDeedBeside(sentence) { return { .shows(Self.wordsForNothingToUndo) } }
        return command.flatMap { isAboutSomethingElse($0.wish, sentence) ? nil : beside($0, sentence) }
    }

    /// "Undo that", after something small that no key takes back, such as the volume. It was done beside the task, because a new question forgets what was done
    /// before it, and is no reason to end that.
    private func isAboutDeedBeside(_ sentence: Sentence) -> Bool {
        ownDeed == .elsewhere && !sentence.isAboutScreen && sentence.board == nil && InstantWords.undoesThat(sentence.text)
    }

    /// A short command that is about the app in front. It is done with other hands than those of the task, see `Hands.besideTools`.
    private func beside(_ command: InstantHands.Command, _ sentence: Sentence) -> Beside? {
        switch command.wish {
        case .click where sentence.pointer == nil: return { .shows(Self.wordsWithoutPointer) }
        case let .open(wish) where wish.isBoard:
            openBoard(called: wish.name)
            return { nil }
        case .answer(.copy): return answer(.copy, saidIn: sentence).map { own in { if case let .says(words) = own { .shows(words) } else { nil } } }
        case let .answer(use): return putting(use, for: sentence)
        case .scroll, .key, .browserKey, .click, .again, .stop, .open, .type, .volume, .shot:
            instant.remember(command)
            return { [self] in try await carryOut(command, for: sentence) { [self] in if !command.wish.isAboutSound { pageMoves() } } }
        }
    }

    // MARK: - Doing it

    /// - Returns: Whether the task goes on.
    func doBesideTask(_ sentence: Sentence) async throws -> Bool {
        guard let work = besideTask(sentence) else { return false }
        try await finish(work)
        return true
    }

    /// Something was typed, or a button was clicked. Nobody has held the keys, so nothing waits yet.
    func doBesideTask(typed work: () -> Beside?) -> Bool {
        guard isActing, canPause, !isHeld, let work = work() else { return false }
        pauseAnswer()
        typed.answered()
        run { [self] in try await finish(work) }
        return true
    }

    private func finish(_ work: Beside) async throws {
        headStart.stopAnswer()
        let news: InstantHands.News?
        do { news = try await work() } catch {
            try Task.checkCancellation()
            news = .shows(error.localizedDescription)
        }
        try Task.checkCancellation()  // the next command may be here, and then the task waits for that one
        leaveTaskAlone(saying: news?.words)
    }

    /// It goes on where it was. What there is to tell is only shown: they are busy, and so is Wisp.
    func leaveTaskAlone(saying words: String?) {
        goOn()
        trail.fade()
        if let words { tellBeside(words) }
    }

    /// If the task waits for them, it says that again and again. This stands there for as long as it takes to read all the same.
    func tellBeside(_ words: String) {
        newsStays = .now + .seconds(CompanionNote(words: words).readingTime)
        isWaitNoticeShown = false
        showNews(words)
    }
}
