import CoreGraphics
import WispCanvas
import WispCore
import WispHandsCore
import WispVisuals

/// A whole sentence, spoken or typed, that nobody has answered yet.
struct Sentence {
    let text: String
    /// The board that was circled last, or else the one that the pointer was on when the keys were let go or Return was pressed.
    var board: OpenBoard?
    /// What was circled on that board. Empty for all of it.
    var parts: [BoardPart] = []
    /// Something on a screen was circled, so "this" is not a board, whatever the pointer is on.
    var isAboutScreen = false
    /// The board was circled. Otherwise the pointer only happens to be on it.
    var isBoardCircled = false
    /// The place on a screen that was circled last, in AppKit global coordinates.
    var circled: CGRect?
    /// Where the pointer was when the keys were let go. Nil when it was typed.
    var pointer: CGPoint?
    /// It has ended what Wisp was doing, or holding the keys has stopped what it was saying or writing.
    var hasStoppedTask = false, hasStoppedAnswer = false
    /// Or a short command that was not done yet. Nothing else says that one was going on.
    var hasStoppedCommand = false
    /// What that one was opening, which goes on starting.
    var stillOpening: String?
    /// It was said and not typed. Then a full stop at its end comes from the recognizer.
    var isSpoken = false
    /// When the keys were let go, or Return was pressed. What the person does after that is something else.
    var askedAt = ContinuousClock.now
    /// What was in front then. They may be somewhere else by the time that it is carried out, and it was not meant for that.
    var askedIn: FrontPlace?
}

/// What Wisp makes of a sentence by itself, without Claude.
enum OwnAnswer: Equatable {
    /// All of it has happened, and `phase` is as it should be: call `cancel()` first, or start work of your own.
    case done
    /// This is left to say.
    case says(String)
}

/// A feature that answers sentences of its own.
struct KnownSentences {
    /// Takes a sentence and does what it asks for, or returns nil and does nothing.
    let answer: (Sentence) -> OwnAnswer?
    /// Whether it would take what was said so far, or could with more words. Must do nothing, and yes when in doubt: such a sentence
    /// never goes to Claude early.
    let mayTake: (String) -> Bool
    /// Whether it does something in the app in front. Everything else is no concern of that one, and "undo that" must not end up there.
    var isInFront = false
}

/// What happens to every question before Claude gets it, spoken or typed. New features go into the two lists here.
extension AppState {
    /// The features that know sentences of their own, in this order. The first one that takes a sentence has it, and Claude never
    /// hears of it. Each takes whole sentences only and leaves everything else alone, at once and without waiting for anything:
    /// this runs between the last word and the question. Whatever was going on before has been stopped by then.
    private var knownSentences: [KnownSentences] {
        [
            // "Show my boards", "bring back the rank nullity board".
            KnownSentences(answer: shelfAnswer) { [shelf] in ShelfPhrase.mayBecome($0, in: shelf.entries) },
            // "Close the board".
            KnownSentences(answer: closeAnswer) { [drawings] in !drawings.boards.isEmpty && CloseWords.mayBecomeWish($0) },
            // "Copy that as LaTeX".
            KnownSentences(answer: latexAnswer) { [self] in mayCopyLaTeX && LaTeXWords.mayBecomeWish($0) },
            // "Copy that board", "copy the reply". LaTeX comes first, because it has more words.
            KnownSentences(answer: boardCopyAnswer) { [self] in mayCopyBoard && CopyWords.mayBecomeWish($0) },
            // "Next", "one step back", while a guide goes on. Hints and a guide are never there together, but "I'm stuck" is known to both.
            KnownSentences(answer: guideAnswer) { [guide] in guide.mayMean($0) },
            // "Another hint", "show me", "hints first".
            KnownSentences(answer: tutorAnswer, mayTake: TutorWords.mayBecomeWish),
            // "Stop listening", "that's all", while Wisp listens by itself. A guide and hints come first, because "never mind" is about them.
            KnownSentences(answer: handsFreeAnswer) { [self] in isHandsFree && HandsFreeWords.mayEndIt($0) },
            // "Write your answers", "talk to me again".
            KnownSentences(answer: voiceAnswer, mayTake: VoiceWords.mayBecomeWish),
            // "Speak slower", "say that again".
            KnownSentences(answer: { [self] in paceAnswer(to: $0, isVague: false) }, mayTake: PaceWords.mayBecomeWish),
            // "Captions off", "turn on the captions".
            KnownSentences(answer: captionsAnswer, mayTake: CaptionWords.mayBecomeWish),
            // "Remember that I use Arc", "forget that", "what do you know about me".
            KnownSentences(answer: memoryAnswer, mayTake: RememberWords.mayBecomeWish),
            // "Keep that there", "clear that", while something is marked.
            KnownSentences(answer: marksAnswer) { [drawings] in drawings.mayMeanMarks($0) },
            // "Play it again", while a board that moves was the last thing that Wisp showed.
            KnownSentences(answer: replayAnswer) { [drawings] in drawings.hasMotion && PlayAgain.mayBeAsked(in: $0) },
            // "Animate it", "pause", "slower", "save the video".
            KnownSentences(answer: motionAnswer) { [drawings] in (drawings.hasMotion || drawings.isFilming) && MotionRequest.mayBecome($0) },
            // "Slower" and "slow down", when nothing has moved.
            KnownSentences(answer: { [self] in paceAnswer(to: $0, isVague: true) }, mayTake: PaceWords.mayBecomeWish),
            // "Hide yourself", "come back".
            KnownSentences(answer: presenceAnswer) { [self] in PresenceWords.mayBecomeWish($0, isHidden: isHidden) },
            // "Undo that", after an answer has changed a board. The short commands know these words, too.
            KnownSentences(answer: undoAnswer) { _ in false },
            // "Scroll down", "next tab", "open Notes", "type hello", "volume 40", "again", "stop". Last, so that "again" can belong to a plane, and because
            // `mayAnswerWithoutHands` leaves out the last one.
            KnownSentences(answer: instantAnswer, mayTake: instant.mayTake, isInFront: true),
        ]
    }

    /// Nil for a question to Claude. Every feature is asked once at most, because taking a sentence already does something.
    func ownAnswer(to sentence: Sentence) -> OwnAnswer? {
        if door.guest != nil { return answerForGuest(to: sentence) }
        defer { drawings.wordsAreKnown() }
        stopNews = sentence.hasStoppedTask ? (stoppedLog ?? hands.log).wordsForStop : sentence.stillOpening.map { "\($0) is still starting." }
        for feature in knownSentences {
            guard let own = feature.answer(sentence) else { continue }
            if !feature.isInFront { ownDeed = .elsewhere }
            if let stopNews {
                if own == .done { showNews(nil) }
                sayIfHidden(stopNews)  // here and nowhere else, because it is shown again with everything that comes after it
            }
            return own
        }
        (stopNews, endedTask) = (nil, sentence.hasStoppedTask ? ((stoppedLog ?? hands.log).wordsForEnd, false) : nil)
        return nil
    }

    /// Claude hears of it in a note, and they would never know: the task was somewhere behind their window. Nobody has to wait for it, and it is not said.
    func showWhatEnded() {
        guard let words = endedTask?.words, endedTask?.isShown == false else { return }
        (notice, endedTask) = (words, (words, true))
    }

    /// It would hang over the board or the mark that the answer is about.
    func endedTaskMakesWay() {
        guard let endedTask, endedTask.isShown else { return }
        if notice == endedTask.words { notice = nil }
        self.endedTask = nil
    }

    /// The same beside a task, which goes on: none of these needs its hands, its voice or Claude. Whatever they stop first, that is not stopped, see `cancel()`.
    func ownAnswerBeside(_ sentence: Sentence) -> OwnAnswer? {
        isBesideTask = true
        defer {
            isBesideTask = false
            drawings.hasErasedOne = false  // the other marks go with the next question
        }
        for feature in knownSentences.dropLast() {
            guard let own = feature.answer(sentence) else { continue }
            ownDeed = .elsewhere
            return own
        }
        return nil
    }

    /// Whoever comes in through the door can have the shelf and the short commands. They change no switch, no hint, no mark and no fact of the person's, and
    /// their words are not about what the person was shown.
    private func answerForGuest(to sentence: Sentence) -> OwnAnswer? {
        stopNews = nil
        return shelfAnswer(to: sentence) ?? instantAnswer(to: sentence)
    }

    /// Whether Wisp would answer this by itself, or may still do so when more words come. Only asks, so it can be called for every word.
    func mayAnswerItself(_ soFar: String) -> Bool { knownSentences.contains { $0.mayTake(soFar) } }

    /// The same without the last feature, which opens apps.
    func mayAnswerWithoutHands(_ soFar: String) -> Bool { knownSentences.dropLast().contains { $0.mayTake(soFar) } }

    /// What Claude gets: the notes that go in front of the question, in this order, and then the question. What shows Claude something
    /// comes first, and what says how to answer comes last, right before the words that it is about.
    /// - Parameters:
    ///   - check: What `proofs` has to say about it, see `ProofDesk.prepare`.
    ///   - page: The web page that it is about, see `pageNote`.
    func prompt(
        for question: String, board: String?, marked: Traced = .nothing, check: String? = nil, page: String? = nil, on screens: [CapturedScreen] = []
    ) -> String {
        let latex = LaTeXNote.text(for: question, isMarked: !marked.items.isEmpty), isHinting = wantsHints(for: question, check: check, marked: marked)
        let guide = check == nil && latex == nil && marked.boards.isEmpty ? guideNote(for: question) : nil
        let notes = [
            board, marked.reading,  // the boards it is about, as draw lines
            marked.note(on: screens),  // what was circled, on them and on the screens
            marksNote(for: question, check: check, on: screens),  // what Wisp marked last for them, and what is kept
            page,  // the whole web page, if it is about that
            readyNote(for: question, marked: marked, check: check),  // the page that Wisp opens for it by itself
            hands.log.note,  // what became of the last task, if it did not end by itself
            memoryNote(for: question, on: screens),  // what they asked to be remembered for the app in front
            guide,  // how to guide them, or where the guide is
            tutor.note(isOn: isHinting, for: question),  // how much was heard of the last answer
            check,  // the selected text of a proof, and how to check it
            latex,
            isDrawing && check == nil && !isHinting && LaTeXWords.wish(in: question) == nil ? ManyThings.note(for: question) : nil,  // one after the other, and many on a board
            isDrawing ? StagePrompt.hint(for: question) : nil,  // how groups and space are drawn, for a question about them
            door.note,  // whether another program asks and reads the answer, or what was done for one since the last question
            isHandover(question, marked: marked, check: check) ? drawings.handover.note(for: question) : nil,  // what "it" is in "do it for me"
            check == nil && guide == nil && door.guest == nil ? hands.log.ways.note(for: question) : nil,  // how something like it was done before
            check == nil && guide == nil && marked.items.isEmpty && connection.kind != .other ? HasteNote.text(for: question, model: model) : nil,  // begin at once, if it needs no thought
        ]
        return (notes.compactMap { $0 } + [question]).joined(separator: "\n\n")
    }

    /// Says something that Wisp knows by itself. It does not become a part of the conversation.
    func tell(_ words: String, answering question: String) async throws {
        drawings.lookAway()
        typed.answered()
        speaker.expectAnswer(to: question)
        note(words)
        try await waitForSpeechToEnd()
        phase = .idle
    }

    /// Says something that does not come from Claude, and shows it, too: with the sound off, nobody would know what came of a copy.
    func note(_ words: String) {
        let all = news(with: words)
        if stopNews != nil { speaker.captions.inBubble = all }  // or the same words would stand there twice
        say(words)
        if door.guest == nil { notice = all }
    }

    /// Only shows it, beside the companion and in the panel. While that is hidden, it is said. A guest gets it back as the answer.
    func showNews(_ words: String?) {
        if let words, door.hears(words) { return }
        notice = news(with: words)
        if let words { sayIfHidden(words) }
    }

    /// Something about their own windows, boards or clipboard. That is theirs to know also while somebody at the door is served, and no answer for that one.
    func tellThePerson(_ words: String) {
        if door.guest == nil { return showNews(words) }
        notice = words
        door.current?.noticeBefore = words
        guard isHidden else { return }
        drawings.hears(aside: words)
        speaker.enqueue(words)
    }

    /// Whoever only wanted to scroll has to hear that a task of Claude Code's is over, which every word of theirs ends. So that stands in front.
    private func news(with words: String?) -> String? {
        let all = [stopNews, words].compactMap { $0 }
        return all.isEmpty ? nil : all.joined(separator: " ")
    }
}
