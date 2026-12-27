import WispCore
import XCTest
@testable import Wisp

/// What the window with the questions does, without a window.
@MainActor
final class DiaryModelTests: DiaryTestCase {
    private func model(_ entries: [DiaryEntry]) async throws -> (DiaryModel, AppState) {
        try write(entries.sorted { $0.date < $1.date })
        let app = try await app(keeps: true)
        return (DiaryModel(state: app), app)
    }

    private let some = [
        DiaryTestCase.entry("Where is Save?", "In the File menu.", hoursAgo: 0),
        DiaryTestCase.entry("What is a kernel?", "What T sends to zero.", hoursAgo: 0.01),
        DiaryTestCase.entry("Open Notes", "Sure.", hoursAgo: 72, steps: [.init(words: "open \"Notes\"", state: .done)]),
    ]

    private func questions(_ model: DiaryModel) -> [[String]] { model.days.map { $0.entries.map(\.question) } }

    func testTheNewestQuestionStandsFirst() async throws {
        let (model, app) = try await model(some)
        XCTAssertEqual(questions(model).flatMap { $0 }, ["Where is Save?", "What is a kernel?", "Open Notes"])
        XCTAssertEqual(model.days.first?.title, "Today")
        XCTAssertEqual(questions(model).last, ["Open Notes"])
        model.search = "zero kernel"
        XCTAssertEqual(questions(model), [["What is a kernel?"]])
        model.search = "notes"
        XCTAssertEqual(questions(model), [["Open Notes"]])
        model.search = "weather"
        XCTAssertEqual(model.days, [])
        await app.shutdown()
    }

    func testAClickPutsAQuestionBackIntoTheField() async throws {
        let (model, app) = try await model(some)
        var asked: [String] = []
        model.onAsk = { asked += [$0] }
        model.ask(some[1])
        XCTAssertEqual(asked, ["What is a kernel?"])
        await app.shutdown()
    }

    func testTheKeysWalkThroughTheList() async throws {
        let (model, app) = try await model(some)
        var (asked, isClosed) = ([String](), false)
        (model.onAsk, model.onClose) = ({ asked += [$0] }, { isClosed = true })
        XCTAssertTrue(model.handle(.open))
        XCTAssertEqual(asked, [], "nothing is chosen yet")
        for (key, question) in [(ShelfModel.Key.up, nil), (.down, "Where is Save?"), (.down, "What is a kernel?"), (.down, "Open Notes"), (.down, "Open Notes")] {
            XCTAssertTrue(model.handle(key))
            XCTAssertEqual(model.selection?.question, question)
        }
        XCTAssertTrue(model.handle(.right))
        XCTAssertTrue(model.isOpen(some[2]))
        XCTAssertTrue(model.handle(.left))
        XCTAssertFalse(model.isOpen(some[2]))
        XCTAssertTrue(model.handle(.open))
        XCTAssertEqual(asked, ["Open Notes"])
        for _ in 0 ..< 3 { XCTAssertTrue(model.handle(.up)) }
        XCTAssertNil(model.selection)
        XCTAssertFalse(model.handle(.left), "it moves through the words of the search")
        model.search = "kernel"
        XCTAssertTrue(model.handle(.open))
        XCTAssertEqual(asked.last, "What is a kernel?", "the first one that the search found")
        model.isConfirming = true
        XCTAssertTrue(model.handle(.close))
        XCTAssertFalse(model.isConfirming || isClosed)
        XCTAssertTrue(model.handle(.close))
        XCTAssertTrue(isClosed)
        await app.shutdown()
    }

    func testAQuestionCanBeCopiedWithItsSteps() async throws {
        let (model, app) = try await model(some)
        XCTAssertTrue(model.copy(some[2]))
        XCTAssertEqual(copied, [some[2].log()])
        XCTAssertTrue(copied[0].contains("1. Open “Notes”"), copied[0])
        await app.shutdown()
    }

    func testDeletingAndItsWords() async throws {
        let (model, app) = try await model(some)
        XCTAssertNil(model.deleted)
        model.delete(some[1])
        XCTAssertEqual(model.deleted, "1 deleted.")
        model.delete(some[2])
        XCTAssertEqual(model.deleted, "2 deleted.")
        XCTAssertEqual(questions(model), [["Where is Save?"]])
        model.undo()
        model.undo()
        XCTAssertNil(model.deleted)
        XCTAssertEqual(questions(model).flatMap { $0 }.count, 3)
        (model.search, model.isConfirming) = ("kernel", true)
        model.deleteAll()
        XCTAssertEqual(model.days, [])
        XCTAssertEqual(model.search, "")
        XCTAssertFalse(model.isConfirming)
        await app.shutdown()
    }

    func testTheCountIsInWords() async throws {
        XCTAssertEqual([0, 1, 12].map(DiaryWording.count), ["No questions", "1 question", "12 questions"])
        XCTAssertEqual([0, 1, 12].map(DiaryWording.warning), ["Delete what is there?", "Delete 1 question?", "Delete 12 questions?"])
        let clearings = [(1, 0), (12, 0), (0, 1), (3, 2)].map { DiaryWording.clearing($0.0, unreadable: $0.1) }
        XCTAssertEqual(clearings, [
            "Delete this question? It cannot be brought back.", "Delete all 12 questions? They cannot be brought back.",
            "Delete the file that could not be read? It cannot be brought back.",
            "Delete all 3 questions and the 2 files that could not be read? They cannot be brought back.",
        ])
    }

    func testTheRowInThePanelTellsTheTruth() async throws {
        let app = try await app()
        XCTAssertEqual(DiaryWording.note(for: app.diary), "Wisp forgets them when it quits.")
        app.diary.turnOn()
        try await eventually("it was read") { app.diary.isLoaded }
        XCTAssertEqual(DiaryWording.note(for: app.diary), "None kept yet.")
        app.diary.begin("Where?")
        app.diary.end(answer: "Here.", steps: [], ending: .answered, note: nil)
        XCTAssertEqual(DiaryWording.note(for: app.diary), "1 kept on this Mac.")
        await app.shutdown()
    }
}
