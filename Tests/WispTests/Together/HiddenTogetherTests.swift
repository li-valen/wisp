import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Go away" and what came later: boards of text, answers that are written, marks that are kept, a question before a risky step and short commands.
@MainActor
final class HiddenTogetherTests: TogetherTestCase {
    private func away(_ hands: NotedHands = NotedHands(), hearing words: String? = nil) async throws -> AppState {
        let app = try await wisp(hands, hearing: words)
        app.isHidden = true
        return app
    }

    // MARK: - Go away

    /// The board is what has to go, and Claude can clear it. Only its name says that Wisp itself is meant.
    func testGoAwayWithATextOpenIsAboutTheText() async throws {
        let app = try await wisp()
        answer(Self.text, "@clear\nGone.")
        try await ask(app, "Write to Anna")
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Go away", pointer: pointer)))
        try await ask(app, "Go away")
        XCTAssertFalse(app.isHidden)
        XCTAssertEqual(app.drawings.boards.count, 0)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Go away, Wisp", pointer: pointer)), .says("Okay. Say “come back” when you want me."))
        await app.shutdown()
    }

    func testGoAwayWithAKeptMarkIsAboutTheMark() async throws {
        let app = try await wisp()
        answer(Self.ring)
        try await ask(app, "Where is Share?")
        try await ask(app, "Keep that there")
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Go away", pointer: pointer)))
        XCTAssertEqual(marks(app), ["Share"])
        XCTAssertNotNil(app.ownAnswer(to: Sentence(text: "Clear that", pointer: pointer)))
        XCTAssertNotNil(app.ownAnswer(to: Sentence(text: "Go away", pointer: pointer)))
        XCTAssertTrue(app.isHidden)
        await app.shutdown()
    }

    /// The slip goes with the ember, and what Wisp says to that is on the last slip, because nobody could hear it.
    func testGoAwayWhileAnAnswerIsWrittenTakesBoth() async throws {
        isMuted.withLock { $0 = true }
        let app = try await wisp()
        (StubAPI.answer, StubAPI.pace) = (["First this. "] + Array(repeating: "Then that comes, too. ", count: 100), 0.05)
        app.ask("How does it work?")
        try await eventually("it writes") { self.written.contains("First this.") }
        try await ask(app, "Go away")
        XCTAssertTrue(app.isHidden)
        XCTAssertEqual(written.last, "Okay. Say “come back” when you want me.")
        XCTAssertEqual(heard.all, [])
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    // MARK: - What nobody could hear

    func testWhileItIsHiddenAnAnswerIsStillWritten() async throws {
        isMuted.withLock { $0 = true }
        let app = try await away()
        answer("It's in the File menu.")
        try await ask(app, "Where is Save?")
        XCTAssertEqual(written, ["It's in the File menu."])
        app.fail("The connection was lost.")
        try await eventually("that is written, too") { self.written.last == "The connection was lost." }
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    // MARK: - Marks

    /// What the companion would have flown to is a mark like any other, so it can be kept, and Claude knows of it.
    func testAPlaceThatIsMarkedInsteadCanBeKeptAndCleared() async throws {
        let app = try await away()
        answer("@point 1312 64 \"Share\"\nIt's up here.\n", "It opens a menu.")
        try await ask(app, "Where is Share?")
        XCTAssertEqual(marks(app), ["Share"])
        let mark = try XCTUnwrap(app.drawings.screens.first?.marks)
        try await ask(app, "Keep that there")
        XCTAssertEqual(app.drawings.keeper.kept.map(\.screen.marks), [mark], "It does not become another one")
        try await ask(app, "What does it do?")
        let prompt = try sent(1).prompt
        XCTAssertTrue(prompt.contains("The person keeps these marks of yours"), prompt)
        XCTAssertEqual(marks(app), ["Share"])
        app.isHidden = false
        XCTAssertEqual(marks(app), ["Share"], "It stays when the companion is back")
        app.ask("Clear that")
        XCTAssertEqual(marks(app), [])
        await app.shutdown()
    }

    /// Newly marked places keep off those that are kept, also without the companion.
    func testAMarkForAPlaceKeepsClearOfKeptOnes() async throws {
        let app = try await away()
        answer("@point 1312 64 \"Share\"\nHere.\n", "@point 1300 90 \"Export\"\nAnd here.\n")
        try await ask(app, "Where is Share?")
        try await ask(app, "Keep that there")
        try await ask(app, "And Export?")
        XCTAssertEqual(Set(marks(app)), ["Share", "Export"])
        XCTAssertFalse(try XCTUnwrap(app.drawings.screens.first).taken.isEmpty)
        await app.shutdown()
    }

    /// The frame around a board that is open already is no mark: nobody keeps it, clears it or hears of it.
    func testTheFrameAroundABoardIsNotKept() async throws {
        let app = try await away()
        answer(Self.text, "Yes.")
        try await ask(app, "Write to Anna")
        app.ask("Bring back the to Anna board")
        XCTAssertNotNil(app.drawings.outline)
        XCTAssertFalse(app.drawings.hasAnyMarks)
        for words in ["Keep that there", "Clear that"] { XCTAssertNil(app.ownAnswer(to: Sentence(text: words, pointer: pointer)), words) }
        try await ask(app, "Is it good?")
        XCTAssertFalse(try sent(1).prompt.contains("Here it is"))
        XCTAssertEqual(app.drawings.boards.count, 1)
        await app.shutdown()
    }

    // MARK: - Tasks and commands

    /// The question has a window of its own. How it went is said, because the answer that ends there is spoken anyway.
    func testARiskyStepIsAskedAboutAllTheSame() async throws {
        let hands = NotedHands()
        let app = try await away(hands)
        answer(Self.answerToSend)
        try await ask(app, "Send it")
        XCTAssertEqual(questions.count, 1)
        XCTAssertEqual(hands.performed, [])
        XCTAssertEqual(heard.all.last, "Okay, I left it and stopped there.")
        saysYes = true
        answer(Self.answerToSend, Self.answerToSend)
        try await ask(app, "Send it now")
        XCTAssertEqual(questions.count, 2)
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertTrue(app.isHidden)
        await app.shutdown()
    }

    /// "Stop" while a task runs: why it stopped stood beside the companion only.
    func testWhatACommandShowsIsSaidAloudWhileItIsHidden() async throws {
        let hands = NotedHands(commandTime: .milliseconds(400))
        let app = try await away(hands)
        answer("@do key a\n@do key b\n@do done \"Typed.\"")
        app.ask("Type a and b")
        try await eventually("it acts") { app.isActing }
        app.cancel()  // as holding the keys does
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Stop", pointer: pointer, hasStoppedTask: true)), .done)
        XCTAssertTrue(heard.all.last?.hasPrefix("Stopped.") ?? false, "\(heard.all)")
        await app.shutdown()
    }

    func testAShortCommandWorksWhileItIsHidden() async throws {
        let hands = NotedHands()
        let app = try await away(hands)
        app.ask("next tab")
        try await eventually("it was done") { hands.performed.count == 1 && app.phase == .idle }
        XCTAssertEqual(companion.calls, ["hide"], "It is told nothing more")
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    // MARK: - The microphone

    /// Which one listens has nothing to do with the companion, and what goes wrong with it is said.
    func testTheMicrophoneThatWasChosenStays() async throws {
        let app = try await wisp(hearing: "Hide yourself")
        app.ears.listen(for: "de-DE")
        let choice = app.ears.choice
        XCTAssertEqual(choice.language, "de-DE")
        try await talk(app)
        XCTAssertTrue(app.isHidden)
        XCTAssertEqual(app.ears.choice, choice)
        app.fail(Problem("The microphone gives no sound."))
        XCTAssertEqual(heard.all.last, "The microphone gives no sound.")
        app.isHidden = false
        XCTAssertEqual(app.ears.choice, choice)
        await app.shutdown()
    }
}
