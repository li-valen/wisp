import WispCore

/// A whole sentence, spoken or typed, that nobody has answered yet.
struct Sentence {
    let text: String
    /// The board that was circled last, or else the one that the pointer was on when the keys were let go or Return was pressed.
    var board: OpenBoard?
    /// Something on a screen was circled, so "this" is not a board, whatever the pointer is on.
    var isAboutScreen = false
}

/// What Wisp makes of a sentence by itself, without Claude.
enum OwnAnswer: Equatable {
    /// All of it has happened, and `phase` is as it should be: call `cancel()` first, or start work of your own.
    case done
    /// This is left to say.
    case says(String)
}

/// What happens to every question before Claude gets it, spoken or typed. New features go into the two lists here.
extension AppState {
    /// The features that know sentences of their own, in this order. The first one that takes a sentence has it, and Claude never
    /// hears of it. Each takes whole sentences only and leaves everything else alone, at once and without waiting for anything:
    /// this runs between the last word and the question. Whatever was going on before has been stopped by then.
    private var knownSentences: [(Sentence) -> OwnAnswer?] {
        [
            shelfAnswer,  // "show my boards", "bring back the rank nullity board"
            latexAnswer,  // "copy that as LaTeX"
            tutorAnswer,  // "another hint", "show me", "hints first"
            replayAnswer,  // "play it again", while a plane was the last thing that Wisp showed
        ]
    }

    /// Nil for a question to Claude. Every feature is asked once at most, because taking a sentence already does something.
    func ownAnswer(to sentence: Sentence) -> OwnAnswer? {
        for answer in knownSentences {
            if let own = answer(sentence) { return own }
        }
        return nil
    }

    /// What Claude gets: the notes that go in front of the question, in this order, and then the question. What shows Claude something
    /// comes first, and what says how to answer comes last, right before the words that it is about.
    /// - Parameter check: What `proofs` has to say about it, see `ProofDesk.prepare`.
    func prompt(
        for question: String, board: String?, marked: Traced = .nothing, check: String? = nil, on screens: [CapturedScreen] = []
    ) -> String {
        let notes = [
            board, marked.reading,  // the boards it is about, as draw lines
            marked.note(on: screens),  // what was circled, on them and on the screens
            tutor.note(isOn: wantsHints(for: question, check: check), for: question),  // how much was heard of the last answer
            check,  // the selected text of a proof, and how to check it
            LaTeXNote.text(for: question, isMarked: !marked.items.isEmpty),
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
        say(words)
        notice = words
    }
}
