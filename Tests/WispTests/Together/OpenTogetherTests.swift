import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Opening, typing, the volume and the last answer, with the memory, kept marks, "undo that", a restart and boards that were brought back.
@MainActor
final class OpenTogetherTests: TogetherTestCase {
    private let hands = NotedHands()
    private let knob = SoundKnob(level: { SoundLevel(volume: 0.5, isMuted: false) }, turn: { _ in true })

    private func typed(_ text: String) -> String { "\(HandCommand.type(text: text, into: nil))" }
    private var undo: String { "\(HandCommand.key(KeyChord(parsing: "cmd+z")!))" }

    private func app(hearing words: String? = nil) async throws -> AppState {
        let app = try await wisp(hands, hearing: words)
        app.instant.knob = knob
        return app
    }

    /// Whatever is typed or opened, once it is done.
    private func say(_ words: String, _ app: AppState) async throws {
        let before = hands.performed.count
        app.ask(words)
        try await eventually("\(words) was done") { self.hands.performed.count == before + 1 && app.phase == .idle && !app.drawings.isActing }
    }

    // MARK: - Said over the panel

    /// No pointer is on anything then, and it was said all the same: the full stop is the recognizer's.
    func testAFullStopThatNobodyHasSaidIsNotTyped() async throws {
        let app = try await app(hearing: "Type see you at five.")
        app.drawings.panelFrame = { [pointer] in CGRect(x: pointer.x - 10, y: pointer.y - 10, width: 20, height: 20) }
        try await talk(app)
        try await eventually("it was typed") { !self.hands.performed.isEmpty }
        XCTAssertEqual(hands.performed, [typed("see you at five")])
        app.ask("type See you at five.")
        try await eventually("it was typed as it is") { self.hands.performed.count == 2 }
        XCTAssertEqual(hands.performed.last, typed("See you at five."))
        await app.shutdown()
    }

    // MARK: - Undo that

    /// In the app that has come up, Command and Z would take back their own last words there.
    func testUndoThatAfterOpeningTheSoundOrACopyIsForClaude() async throws {
        let app = try await app()
        answer("Here.")
        try await ask(app, "Where is Save?")
        try await say("press command B", app)
        try await say("open github.com", app)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Undo that", pointer: pointer)))
        try await say("press command B", app)
        app.ask("volume 40")
        try await eventually("it was turned") { app.notice == "Volume 40%" }
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Undo that", pointer: pointer)))
        try await say("press command B", app)
        try await ask(app, "Copy your answer")
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Undo that", pointer: pointer)))
        XCTAssertFalse(hands.performed.contains(undo))
        await app.shutdown()
    }

    func testUndoThatAfterATextAtTheCursorIsTheKey() async throws {
        let app = try await app()
        answer(Self.text)
        try await ask(app, "Write to Anna")
        for words in ["type hello there", "type it here"] {
            try await say(words, app)
            try await say("undo that", app)
            XCTAssertEqual(hands.performed.last, undo, words)
        }
        await app.shutdown()
    }

    /// Nothing of it is there, so the key would take back what they have written themselves.
    func testUndoThatAfterATextThatWentNowhereIsForClaude() async throws {
        let app = try await app()
        answer(Self.text)
        try await ask(app, "Write to Anna")
        hands.fails = { if case .type = $0 { .noFocus } else { nil } }
        for words in ["type hello there", "type it here"] {
            app.ask(words)
            try await eventually("\(words) did not work") { app.notice == InstantHands.withoutCursor && app.phase == .idle }
            XCTAssertNil(app.ownAnswer(to: Sentence(text: "Undo that", pointer: pointer)), words)
        }
        XCTAssertFalse(hands.performed.contains(undo))
        await app.shutdown()
    }

    /// "Undo that" is about a fact for a while, but what was typed since is newer.
    func testWhatWasTypedIsNewerThanAFact() async throws {
        let app = try await app()
        try await ask(app, "Remember that I use Arc")
        try await say("type hello there", app)
        try await say("undo that", app)
        XCTAssertEqual(hands.performed.last, undo)
        XCTAssertEqual(app.memory.kept.places.count, 1)
        await app.shutdown()
    }

    // MARK: - What is kept

    /// Nobody else's business: it may be a name, an address or a code.
    func testWhatWasTypedIsInNoFileNoReportAndNoList() async throws {
        let app = try await app()
        answer("Sure.")
        try await ask(app, "Where is Save?")
        try await say("type tiger 42", app)
        hands.fails = { if case .type = $0 { .focusLeft } else { nil } }
        app.ask("type tiger 43")
        try await eventually("it did not work") { app.notice != nil && app.phase == .idle }
        let written = try await files(app)
        XCTAssertTrue(written.contains("Where is Save?"))
        XCTAssertFalse([written, app.report().text, app.notice ?? "", app.lastQuestion, app.hands.log.note ?? ""].contains { $0.contains("tiger") })
        XCTAssertEqual(app.diary.book.entries.count, 1)
        await app.shutdown()
    }

    // MARK: - Kept marks

    /// A text in the window in front moves what is under them, and neither the sound nor another app does.
    func testATextTakesTheMarksOfTheWindowInFrontAlong() async throws {
        let window = DeskWindow(number: 7, process: 100, frame: CGRect(x: 0, y: 0, width: 1512, height: 940), title: "Prices")
        desk.withLock { $0 = [window] }
        for words in ["type hello there", "type your answer here"] {
            let app = try await app()
            answer(Self.ring)
            try await ask(app, "Where is Share?")
            try await ask(app, "Keep that there")
            app.drawings.looked(at: [window])
            app.ask("volume 40")
            try await eventually("it was turned") { app.notice == "Volume 40%" }
            try await say("open github.com", app)
            XCTAssertEqual(marks(app), ["Share"], words)
            try await say(words, app)
            XCTAssertEqual(marks(app), [], words)
            await app.shutdown()
        }
    }

    // MARK: - Which text

    /// "It" is what was brought back last, as in "copy that". "Your answer" is what Wisp has said last.
    func testItIsTheTextThatWasBroughtBack() async throws {
        let app = try await app()
        answer(Self.text, "@board text \"To Ben\"\n@text \"Monday works.\"\nAnd one for Ben.\n")
        try await ask(app, "Write to Anna")
        app.drawings.close(app.drawings.boards[0].id)
        try await ask(app, "And to Ben")
        try await say("type it here", app)
        app.reopen(try XCTUnwrap(app.shelf.entries.first { $0.title == "To Anna" }))
        try await say("type it here", app)
        try await say("type your answer here", app)
        XCTAssertEqual(hands.performed, ["Monday works.", "Friday works.", "Monday works."].map(typed))
        await app.shutdown()
    }

    /// What was brought back is no text, so no older one is meant.
    func testADiagramThatWasBroughtBackCannotBeTyped() async throws {
        let app = try await app()
        answer("@board flow \"Steps\"\n@node a \"Open\"\nThere.", Self.text)
        try await ask(app, "Draw the steps")
        app.drawings.close(app.drawings.boards[0].id)
        try await ask(app, "Write to Anna")
        app.reopen(try XCTUnwrap(app.shelf.entries.first { $0.title == "Steps" }))
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Type it here", pointer: pointer)))
        await app.shutdown()
    }

    /// The panel shows the last question again, and the text of its answer is closed.
    func testAfterARestartTheLastAnswerIsStillTheText() async throws {
        let first = try await app()
        answer(Self.text)
        try await ask(first, "Write to Anna")
        await first.shutdown()
        for (index, use) in ["type it here", "type your answer here", "copy your answer", "copy the text"].enumerated() {
            let app = try await app()
            try await eventually("the last answer is there again") { !app.lastReply.isEmpty }
            XCTAssertTrue(app.hasWrittenAnswer)
            XCTAssertEqual(LastAnswerButtons.copyName(isOnBoard: app.hasWrittenAnswer), "Copy the text")
            if index < 2 { try await say(use, app) } else { try await ask(app, use) }
            XCTAssertEqual(app.drawings.boards.count, 1, "They see what they got")
            XCTAssertNil(app.copyFromPanel())
            XCTAssertEqual(copied.last, "Friday works.", use)
            await app.shutdown()
        }
        XCTAssertEqual(hands.performed, [typed("Friday works."), typed("Friday works.")])
    }

    /// The panel is empty then, and so is what could be handed over.
    func testNothingIsThereOnceTheConversationWasForgotten() async throws {
        let app = try await app()
        answer(Self.text)
        try await ask(app, "Write to Anna")
        app.clearHistory()
        XCTAssertEqual(app.copyFromPanel(), AppState.withoutAnswer)
        app.insertLastAnswer()
        XCTAssertEqual(app.notice, AppState.withoutAnswer)
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual([copied.count, hands.performed.count], [0, 0])
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Copy the answer", pointer: pointer)), "Wisp has given none any more, so it is one on the screen")
        await app.shutdown()
    }

    // MARK: - A task that is over

    /// Why it is over is said once, and not again with a button that is clicked later.
    func testWhatHasStoppedATaskIsNotShownAgainByAButton() async throws {
        let app = try await app()
        hands.slows = { if case .key = $0 { .seconds(30) } else { .zero } }
        answer("Sure.\n@do key cmd+n\n@do done \"It is in Notes.\"")
        app.ask("Make a note")
        try await eventually("it acts") { self.hands.performed.count == 1 }
        hands.slows = { _ in .zero }
        try await say("open github.com", app)
        XCTAssertEqual(app.notice, "Stopped.")
        app.isPanelOpen = true
        app.isPanelOpen = false
        XCTAssertNil(app.notice)
        app.insertLastAnswer()
        try await eventually("it was typed") { self.hands.performed.count == 3 && app.phase == .idle }
        XCTAssertNil(app.notice)
        await app.shutdown()
    }
}
