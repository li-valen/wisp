import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// What the keys and buttons of the shelf do. The window is made but never shown.
@MainActor
final class ShelfModelTests: ShelfTestCase {
    /// Seven boards on three days: four, one and two.
    private func model(search: String = "") async throws -> (AppState, ShelfModel) {
        let app = try await app()
        let noon = Calendar.current.startOfDay(for: .now).addingTimeInterval(12 * 3600)
        let days: [(Int, String)] = [
            (0, ShelfFixture.flow), (0, ShelfFixture.math), (0, ShelfFixture.chart), (0, ShelfFixture.diagram), (1, ShelfFixture.tree),
            (40, ShelfFixture.math), (40, ShelfFixture.flow),
        ]
        for (index, day) in days.enumerated() {
            let date = noon.addingTimeInterval(-86_400 * Double(day.0) - 600 * Double(index))
            app.shelf.restore(ShelfFixture.entry(day.1).dated(date))
        }
        return (app, ShelfModel(state: app, search: search))
    }

    private func place(_ model: ShelfModel) -> Int? { model.shelf.entries.firstIndex { $0.id == model.selected } }

    private func press(_ model: ShelfModel, _ keys: ShelfModel.Key...) { keys.forEach { XCTAssertTrue(model.handle($0), "\($0)") } }

    func testSheetsStandInRowsByDay() async throws {
        let (app, model) = try await model()
        XCTAssertEqual(model.days.map { $0.rows.map(\.count) }, [[3, 1], [1], [2]])
        XCTAssertEqual(model.days.prefix(2).map(\.title), ["Today", "Yesterday"])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let entry = ShelfEntry(title: "x", kind: "flow", date: Date(timeIntervalSince1970: 1_798_000_000), lines: ["@board flow \"x\""])
        let titles = [30.0, 400].map { ShelfModel.days(of: [entry], now: entry.date.addingTimeInterval(86_400 * $0), calendar: calendar)[0].title }
        XCTAssertEqual(titles, ["Wednesday, December 23, 2026", "Wednesday, December 23, 2026"])
        XCTAssertEqual(ShelfModel.days(of: [entry], now: entry.date.addingTimeInterval(86_400 * 3), calendar: calendar)[0].title, "Wednesday, December 23")
        await app.shutdown()
    }

    func testTheArrowKeysWalkOverTheSheets() async throws {
        let (app, model) = try await model()
        press(model, .down)
        XCTAssertEqual(place(model), 0)
        press(model, .right, .right)
        XCTAssertEqual(place(model), 2)
        press(model, .down)
        XCTAssertEqual(place(model), 3, "The row below is shorter")
        press(model, .down, .down, .right, .right)
        XCTAssertEqual(place(model), 6, "The last one stays")
        press(model, .left, .left, .up, .up)
        XCTAssertEqual(place(model), 0)
        press(model, .up)
        XCTAssertNil(model.selected, "Back in the search field")
        await app.shutdown()
    }

    func testTheSearchKeepsItsOwnArrowsAndReturnOpensTheFirstFind() async throws {
        let (app, model) = try await model(search: "kernel")
        var closed = 0
        model.onClose = { closed += 1 }
        XCTAssertEqual(model.days.flatMap(\.rows).flatMap { $0 }.map(\.kind), ["math", "diagram", "math"])
        XCTAssertFalse(model.handle(.left))
        XCTAssertFalse(model.handle(.right))
        press(model, .down, .right)
        XCTAssertNotNil(model.selected)
        model.search = "kernel k"
        XCTAssertNil(model.selected)
        press(model, .open)
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Rank and nullity"])
        XCTAssertEqual(closed, 1)
        await app.shutdown()
    }

    func testReturnWithNothingChosenOpensNothingAndEscapeCloses() async throws {
        let (app, model) = try await model()
        var closed = 0
        model.onClose = { closed += 1 }
        press(model, .open)
        XCTAssertEqual(app.drawings.boards, [])
        press(model, .down)
        model.isConfirming = true
        press(model, .open)
        XCTAssertEqual(app.drawings.boards, [], "Return is no answer to the question")
        press(model, .close)
        XCTAssertFalse(model.isConfirming)
        XCTAssertEqual(closed, 0, "First the question, then the window")
        press(model, .close)
        XCTAssertEqual(closed, 1)
        await app.shutdown()
    }

    func testADeletedSheetCanBePutBackAndAllCanGo() async throws {
        let (app, model) = try await model()
        let entry = app.shelf.entries[1]
        model.delete(entry)
        XCTAssertEqual(app.shelf.entries.count, 6)
        XCTAssertEqual(model.deleted, "Deleted “\(entry.title)”.")
        model.undo()
        XCTAssertEqual(app.shelf.entries[1], entry)
        XCTAssertNil(model.deleted)
        await app.shelf.settle()
        XCTAssertEqual(try files().count, 7)
        model.deleteAll()
        XCTAssertEqual(model.days, [])
        await app.shelf.settle()
        XCTAssertEqual(try files(), [])
        await app.shutdown()
    }

    /// One that was deleted by mistake is often only noticed after the next one, or once the shelf was closed.
    func testEveryDeletedSheetCanBePutBackUntilTheNextQuestion() async throws {
        let (app, model) = try await model()
        let all = app.shelf.entries
        let (mistake, meant) = (all[1], all[4])
        model.delete(mistake)
        model.delete(meant)
        XCTAssertEqual(model.deleted, "Deleted “\(meant.title)” and 1 more.")
        let later = ShelfModel(state: app)
        later.undo()
        XCTAssertEqual(later.deleted, "Deleted “\(mistake.title)”.")
        later.undo()
        XCTAssertEqual(app.shelf.entries, all)
        later.undo()
        XCTAssertEqual(app.shelf.entries, all, "There is no more to put back")
        await app.shelf.settle()
        XCTAssertEqual(try files().count, all.count)

        model.delete(mistake)
        app.ask("Show my boards")
        XCTAssertEqual(app.shelf.deletedBoards, [mistake], "That is no question")
        try await ask(app, "Who won?", answer: "They did.")
        XCTAssertEqual(app.shelf.deletedBoards, [], "Gone from memory, too")
        model.delete(meant)
        app.clearHistory()
        XCTAssertEqual(app.shelf.deletedBoards, [])
        await app.shutdown()
    }

    // MARK: Pictures

    func testPicturesOutliveTheWindowAndOnlyAFewAreDrawnAtOnce() async throws {
        let (app, model) = try await model()
        let first = await model.pictures.picture(of: app.shelf.entries[0])
        XCTAssertNotNil(first)
        let again = ShelfModel(state: app, pictures: model.pictures)
        XCTAssertIdentical(again.pictures.known(app.shelf.entries[0]), first, "Opening the shelf again draws nothing twice")
        let entries = app.shelf.entries
        let drawn = await withTaskGroup(of: Bool.self) { group in
            for entry in entries { group.addTask { await model.pictures.picture(of: entry) != nil } }
            return await group.reduce(into: 0) { $0 += $1 ? 1 : 0 }
        }
        XCTAssertEqual(drawn, entries.count, "Everyone gets a turn")
        let cancelled = Task { await ShelfPictures(room: model.pictures.room).picture(of: entries[0]) }
        cancelled.cancel()
        let none = await cancelled.value
        XCTAssertNil(none, "Nobody looks at it any more")
        await app.shutdown()
    }

    func testASheetThatIsNotOpenIsSavedLikeAnOpenOne() async throws {
        let (app, model) = try await model()
        let entry = app.shelf.entries[1]
        let problem = await model.export(entry, .png)
        XCTAssertNil(problem)
        model.open(entry)
        let second = await app.drawings.export(entry.id, .png)
        XCTAssertNil(second)
        let saved = try FileManager.default.contentsOfDirectory(at: picturesFolder, includingPropertiesForKeys: nil)
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(try Data(contentsOf: saved[0]), try Data(contentsOf: saved[1]))
        app.boardFolder = URL(filePath: "/dev/null/pictures")
        let failure = await model.export(entry, .png)
        XCTAssertTrue(failure?.hasPrefix("The folder cannot be used.") ?? false, failure ?? "no reason")
        await app.shutdown()
    }

    func testTheQuestionBeforeDeletingFitsWhatThereIs() {
        let questions = [
            (1, 0, "Delete this board? It cannot be brought back."), (2, 0, "Delete both boards? They cannot be brought back."),
            (12, 0, "Delete all 12 boards? They cannot be brought back."), (0, 1, "Delete the file that could not be read? It cannot be brought back."),
            (0, 2, "Delete the 2 files that could not be read? They cannot be brought back."),
            (1, 1, "Delete this board and the file that could not be read? They cannot be brought back."),
            (12, 2, "Delete all 12 boards and the 2 files that could not be read? They cannot be brought back."),
        ]
        for (boards, unreadable, text) in questions { XCTAssertEqual(ShelfClearing(boards: boards, unreadable: unreadable).question, text) }
        let offers = [(1, 0), (0, 1), (0, 2), (1, 1), (3, 0)].map { ShelfClearing(boards: $0.0, unreadable: $0.1).offer }
        XCTAssertEqual(offers, ["Delete the board", "Delete the file", "Delete the files", "Delete all boards", "Delete all boards"])
    }

    // MARK: The window

    private func key(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        ))
    }

    func testTheWindowHandsItsKeysToTheSheets() async throws {
        let (app, model) = try await model()
        var closed = 0
        model.onClose = { closed += 1 }
        let panel = ShelfPanel(model)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel), "The app in front stays in front")
        panel.startSearching()
        XCTAssertNotNil(panel.firstResponder as? NSTextView, "Typing goes to the search at once")
        panel.sendEvent(try key(125, "\u{F701}", [.function, .numericPad]))
        panel.sendEvent(try key(124, "\u{F703}", [.function, .numericPad]))
        XCTAssertEqual(place(model), 1)
        panel.sendEvent(try key(53, "\u{1B}"))
        XCTAssertEqual(closed, 1)
        panel.sendEvent(try key(36, "\r"))
        XCTAssertEqual(app.drawings.boards.count, 1)
        XCTAssertEqual(closed, 2)
        panel.close()
        await app.shutdown()
    }

    func testAFileThatCannotBeDrawnSaysSo() async throws {
        let (app, model) = try await model()
        let odd = ShelfEntry(title: "Odd", kind: "flow", date: .now, lines: ["@board flow \"Odd\"", "nothing"])
        app.shelf.restore(odd)
        model.open(odd)
        XCTAssertEqual(model.problem, "“Odd” could not be drawn.")
        XCTAssertEqual(app.drawings.boards, [])
        let picture = await model.pictures.picture(of: odd)
        XCTAssertNil(picture)
        await app.shutdown()
    }
}
