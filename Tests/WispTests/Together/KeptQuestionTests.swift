import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// The list of questions beside what came later: written answers, boards of text, short commands, web pages, and a task that makes way for the person.
@MainActor
final class KeptQuestionTests: DiaryTestCase {
    private static let trip = "@board text \"Trip\"\n" + (1 ... 60).map { "@text \"- Thing \($0)\"\n" }.joined() + "Sixty things."

    // MARK: - Written answers

    /// The panel shows the question above the last answer, so after a restart it needs both.
    func testAfterARestartTheQuestionStandsAboveItsAnswer() async throws {
        let first = try await app(keeps: true)
        answer("In the File menu.")
        try await ask(first, "Where is Save?")
        let app = try await restart(first)
        XCTAssertEqual([app.lastQuestion, app.lastReply], ["Where is Save?", "In the File menu."])
        app.clearHistory()
        XCTAssertEqual([app.lastQuestion, app.lastReply], ["", ""])
        await app.shutdown()
    }

    // MARK: - Working while the person does

    /// They kept using the window that Wisp works in. That is no failure of anything, and Claude must not think that all of it was done.
    func testATaskThatMadeWayForThePersonSaysSo() async throws {
        let hands = NotedHands()
        let first = try await app(hands, keeps: true)
        try await stop(first, hands, "Make a note", answering: "Sure.\n@do open \"Notes\"\n@do key cmd+n\n") { app in
            app.noteEnd(.gaveUp(.busy), saying: app.lastWords(for: .gaveUp(.busy)))
            app.cancel()
        }
        let entry = try XCTUnwrap(first.diary.book.entries.last)
        XCTAssertEqual(entry.ending, .inUse)
        XCTAssertEqual(entry.outcome, "You were using the window, 1 step done")
        XCTAssertEqual(first.hands.log.words(forGivingUp: .busy), "You were using the window I work in, so I stopped here. Part of it is done.")
        let app = try await restart(first)
        XCTAssertEqual(app.diary.book.entries.last?.ending, .inUse, "the file knows it, too")
        script("Which one?")
        try await ask(app, "Go on")
        try assertPrompt(has: "they were using that window themselves")
        await app.shutdown()
    }

    // MARK: - Short commands

    func testAShortCommandIsNoQuestion() async throws {
        let hands = NotedHands()
        let app = try await app(hands, keeps: true)
        app.ask("next tab")
        try await eventually("it was done") { hands.performed.count == 1 && app.phase == .idle }
        XCTAssertEqual(app.diary.book.entries, [])
        answerSlowly()
        app.ask("How does it work?")
        try await eventually("it talks") { heard.all.contains("First this.") }
        app.ask("stop")
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(app.diary.book.entries.map(\.question), ["How does it work?"])
        XCTAssertEqual(app.diary.book.entries.last?.ending, .interrupted)
        await app.shutdown()
    }

    /// Whatever Wisp types without Claude goes this way. It is no step of a task, and a later answer that repeats it is not kept with it.
    func testWhatACommandTypesIsKnownAgain() async throws {
        let app = try await app(keeps: true)
        let tools = app.hands.plainTools
        _ = try await tools.hands.perform(.type(text: "Dear Anna, I quit"), aim: Aim(), through: InputGate(poster: tools.poster))
        XCTAssertFalse(app.hands.log.trace.hasDone)
        script("It says: Dear Anna, I quit.")
        try await ask(app, "Read it back to me")
        XCTAssertEqual(app.diary.book.entries.last?.answer, "It says: [17 characters].")
        XCTAssertEqual(app.diary.book.entries.last?.steps, [])
        let text = try await file(app)
        XCTAssertFalse(text.contains("Dear Anna"), text)
        await app.shutdown()
    }

    // MARK: - Boards of text

    /// Both sheets belong to the question, also after a restart, and one Undo brings both back.
    func testForgettingTakesBothSheetsOfAText() async throws {
        let first = try await app(keeps: true)
        script(Self.trip)
        try await ask(first, "Write me a packing list")
        let entry = try XCTUnwrap(first.diary.book.entries.last)
        XCTAssertEqual(entry.answer, "Sixty things.")
        XCTAssertEqual(entry.boards.count, 2)
        XCTAssertEqual(Set(entry.boards), Set(first.drawings.boards.map(\.id)))
        let app = try await restart(first)
        XCTAssertEqual(app.shelf.entries.count, 2)
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries, [])
        XCTAssertEqual(app.diary.book.entries, [])
        await app.shutdown()
    }

    /// "Copy that" keeps a board from being forgotten, and it has to keep all of the text.
    func testATextThatWasCopiedStaysAsAWhole() async throws {
        let first = try await app(keeps: true)
        script(Self.trip)
        try await ask(first, "Write me a packing list")
        XCTAssertEqual(first.ownAnswer(to: Sentence(text: "Copy that")), .says("Copied."))
        XCTAssertEqual(copied.last?.components(separatedBy: "\n").count, 60)
        XCTAssertEqual(first.diary.book.entries.last?.boards, [])
        let app = try await restart(first)
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries.count, 2)
        await app.shutdown()
    }

    /// A text is one thing, whichever of its sheets was pinned. Both also stay open.
    func testAPinnedSheetKeepsAllOfItsText() async throws {
        let app = try await app(keeps: true)
        script(Self.trip)
        try await ask(app, "Write me a packing list")
        let sheets = app.drawings.boards.map(\.id)
        app.drawings.togglePin(sheets[0])
        app.clearHistory()
        XCTAssertEqual(Set(app.shelf.entries.map(\.id)), Set(sheets))
        XCTAssertEqual(app.drawings.boards.map(\.id), sheets)
        await app.shutdown()
    }

    func testASavedSheetKeepsAllOfItsText() async throws {
        let first = try await app(keeps: true)
        first.boardFolder = folder.appending(path: "pictures")
        script(Self.trip)
        try await ask(first, "Write me a packing list")
        let problem = await first.export(first.drawings.boards[1], .png)
        XCTAssertNil(problem)
        XCTAssertEqual(first.diary.book.entries.last?.boards, [], "neither belongs to the question any more")
        let app = try await restart(first)
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries.count, 2)
        await app.shutdown()
    }

    // MARK: - Web pages

    func testThePageItselfIsNotKept() async throws {
        let app = try await app(keeps: true, pages: NotedPages("Page: Shop\n\n# Refunds\nBring the blue slip."))
        script("You have 30 days.")
        try await ask(app, "Summarize this page")
        try assertPrompt(has: "blue slip")
        let text = try await file(app)
        XCTAssertTrue(text.contains("Summarize this page") && text.contains("You have 30 days."), text)
        XCTAssertFalse(text.contains("blue slip"), text)
        XCTAssertEqual(app.diary.book.entries.last?.steps, [])
        await app.shutdown()
    }

    // MARK: - Escape

    /// One press does one thing: the list goes, then the voice, and only then a board.
    func testEscapeClosesTheListThenSilencesThenClosesABoard() async throws {
        let app = try await app(keeps: true)
        let door = DiaryDoor(state: app, onOpen: { _ in }, onClose: {}, onAsk: {})
        answerSlowly()
        app.ask("How does it work?")
        try await eventually("it talks") { heard.all.contains("First this.") }
        door.open()
        XCTAssertTrue(app.drawings.closesShelf())
        XCTAssertNil(door.model)
        XCTAssertEqual(app.phase, .speaking, "it goes on talking")
        XCTAssertFalse(app.drawings.closesShelf())
        XCTAssertTrue(app.drawings.onSilence())
        XCTAssertEqual(app.phase, .idle)
        XCTAssertFalse(app.drawings.onSilence(), "so the next one is for a board")
        await app.shutdown()
    }
}
