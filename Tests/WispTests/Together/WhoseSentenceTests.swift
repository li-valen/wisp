import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Who gets "copy that", "again", "stop", "write" and "read back", now that several features know such words. `CONTRACT.md` says who comes first.
@MainActor
final class WhoseSentenceTests: InstantTestCase {
    private static let reply = "@board text \"To Anna\"\n@text \"Friday works.\"\nIt says yes to Friday."
    private static let plane = "@board plane \"Shear\"\n@matrix 1 1 0 1\nIt leans over."

    private var pasted: [String] = []

    private func app(after answers: String..., hearing words: String? = nil) async throws -> AppState {
        for answer in answers { self.answer(answer) }
        let app = try app(hearing: words, clipboard: Clipboard(write: { [weak self] item in
            self?.pasted += [item.string(forType: .string) ?? ""]
            return true
        }))
        app.drawings.handover.place = { WorkPlace(app: "Notes", process: 100, window: 7) }
        for number in answers.indices { try await ask(app, "Question \(number)") }
        return app
    }

    private func isSpeaking(_ app: AppState) -> Bool { Switch.speakAnswers.isOn(in: app.defaults) }

    /// A copy is no command that "again" could repeat, and it does not make it forget the last one either.
    func testCopyThatBelongsToTheTextAndAgainToTheScroll() async throws {
        let app = try await app(after: Self.reply)
        try await say("scroll down", to: app)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Copy that", pointer: pointer)), .says("Copied."))
        XCTAssertEqual(pasted, ["Friday works."])
        XCTAssertEqual(window.performed.count, 1)
        try await say("again", to: app)
        XCTAssertEqual(window.performed.map(\.withoutPlace), [.scroll(.down, steps: 5), .scroll(.down, steps: 5)])
        XCTAssertEqual(pasted.count, 1)
        await app.shutdown()
    }

    /// With both open, the plane was shown last, so "again" moves it, and "copy that" does not reach back to the reply.
    func testAPlaneAfterATextHasAgainAndNobodyHasCopyThat() async throws {
        let app = try await app(after: Self.reply, Self.plane)
        XCTAssertEqual(app.drawings.boards.count, 2)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "again", pointer: pointer)), .done)
        XCTAssertEqual(window.performed, [])
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Copy that", pointer: pointer)))
        XCTAssertEqual(pasted, [])
        await app.shutdown()
    }

    /// "Stop speaking" is for now, and "stop speaking your answers" for good.
    func testStopStopsAndOnlyTheWholeSentenceTurnsTheVoiceOff() async throws {
        let app = try await app()
        for sentence in ["Stop", "Stop speaking", "Stop reading", "Be quiet"] {
            XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence)), .done, sentence)
            XCTAssertTrue(isSpeaking(app), sentence)
        }
        XCTAssertNotEqual(app.ownAnswer(to: Sentence(text: "Stop speaking your answers")), .done)
        XCTAssertFalse(isSpeaking(app))
        XCTAssertNotNil(app.ownAnswer(to: Sentence(text: "Talk to me again")))
        XCTAssertTrue(isSpeaking(app), "and that is not the \u{201C}again\u{201D} of a scroll")
        await app.shutdown()
    }

    /// The recognizer may write "stop speaking" a moment before "your answers". What is complete is heard after 0.4 seconds, so this must not be.
    func testStopSpeakingWaitsForYourAnswers() async throws {
        let app = try await app()
        for sentence in ["stop", "scroll down", "be quiet", "that's enough", "stop talking"] { XCTAssertTrue(app.instant.isComplete(sentence), sentence) }
        for sentence in ["stop speaking", "stop reading", "Stop reading."] { XCTAssertFalse(app.instant.isComplete(sentence), sentence) }
        await app.shutdown()
    }

    /// Whoever says "mute" does not want to wait 0.8 seconds longer than for "scroll down". What often goes on still waits: "open Notes and ...".
    func testWhatNeedsNoMoreWordsIsHeardSooner() async throws {
        let app = try await app(after: Self.reply)
        for sentence in ["mute", "Mute.", "unmute", "louder", "a bit louder", "volume up", "volume 40", "turn it down a bit", "copy your answer", "type it here", "Put that in there.", "type your answer here please"] {
            XCTAssertTrue(app.instant.isComplete(sentence), sentence)
        }
        for sentence in ["type it", "insert that", "type your answer", "type hello", "open Notes", "open github.com", "volume", "turn it", "copy your", "make it softer"] { XCTAssertFalse(app.instant.isComplete(sentence), sentence) }
        StubAPI.script([["@board math \"The kernel\"\n@math \"T(0) = 0\"\nThere."]])
        try await ask(app, "Draw it")
        XCTAssertFalse(app.instant.isComplete("copy your answer"), "\u{201C}as LaTeX\u{201D} may still come")
        XCTAssertTrue(app.instant.isComplete("make it softer"), "The text is not the last answer any more")
        await app.shutdown()
    }

    /// docs/marks-and-boards.md tells people to say "make it shorter" to a text. "Softer" is no different, and a circle says what is meant.
    func testMakeItSofterIsAboutTheTextOrWhatIsCircled() async throws {
        let app = try await app(after: Self.reply)
        let aboutText = ["make it softer", "Make that softer", "make this a little softer", "make it louder", "make it a bit quieter"]
        for sentence in aboutText {
            XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), sentence)
            XCTAssertFalse(app.mayAnswerItself(sentence), "\(sentence): Claude can begin early")
        }
        for sentence in ["volume down", "make the sound softer", "turn it down", "a bit louder", "mute"] {
            XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), .done, "\(sentence), with a text open")
        }
        app.drawings.close(app.drawings.boards[0].id)
        for sentence in aboutText + ["turn it down", "louder"] {
            XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence, isAboutScreen: true, pointer: pointer)), "\(sentence), with a circle")
            XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), .done, sentence)
        }
        for sentence in ["turn the volume down", "mute", "make the sound louder"] {
            XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence, isAboutScreen: true, pointer: pointer)), .done, "\(sentence), with a circle")
        }
        await app.shutdown()
    }

    /// Writing and reading aloud are work for Claude, but for the one sentence about the voice.
    func testWriteAndReadBackAreForClaude() async throws {
        let app = try await app(after: Self.reply)
        try await say("scroll down", to: app)
        for sentence in [
            "Write", "Write it", "Write that down", "Write it again", "Write the answers", "Read it back", "Read that back to me", "Read back what you typed",
            "Read this page", "Copy that into Notes", "Undo what you wrote", "Type a reply",
        ] {
            XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), sentence)
        }
        XCTAssertEqual(window.performed.count, 1)
        XCTAssertEqual(pasted, [])
        XCTAssertNotNil(app.ownAnswer(to: Sentence(text: "Write your answers", pointer: pointer)))
        XCTAssertFalse(isSpeaking(app))
        await app.shutdown()
    }

    /// With a text open, "it" is that text, and without one something that only Claude can see.
    func testTypeItHereBelongsToTheText() async throws {
        let app = try await app(after: Self.reply)
        try await say("Type it here", to: app)
        XCTAssertEqual(window.performed, [.type(text: "Friday works.")])
        app.drawings.close(app.drawings.boards[0].id)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Type it here", pointer: pointer)))
        XCTAssertEqual(pasted, [])
        await app.shutdown()
    }

    /// What Wisp says by itself is written like an answer when nobody could hear it.
    func testWhatACommandHasToSayIsWritten() async throws {
        let app = try await app()
        app.defaults.set(false, forKey: Switch.speakAnswers.rawValue)
        var slips: [String] = []
        let watch = app.speaker.paper.$slip.sink { slip in slips += slip.map { [$0.text.lines.joined(separator: " ")] } ?? [] }
        try await ask(app, "click")
        XCTAssertEqual(slips, [AppState.wordsWithoutPointer])
        XCTAssertEqual(heard.all, [])
        watch.cancel()
        await app.shutdown()
    }

    /// Whole and spoken: the words of a command never stand on paper as a question does, and Claude is not asked.
    func testASpokenCommandIsNotShownAsAQuestion() async throws {
        let app = try await app(hearing: "scroll down")
        var slips = 0
        let watch = app.speaker.paper.$slip.sink { if $0 != nil { slips += 1 } }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
        try await eventually("it scrolled") { self.window.performed.count == 1 && app.phase == .idle }
        XCTAssertEqual(slips, 0)
        XCTAssertEqual(app.lastQuestion, "")
        XCTAssertEqual(StubAPI.questions.count, 0)
        watch.cancel()
        await app.shutdown()
    }
}
