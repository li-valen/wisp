import WispCore
import XCTest
@testable import Wisp

/// When the list opens and goes, and what a click in it does to the question field. With the real app, and without a window.
@MainActor
final class DiaryDoorTests: DiaryTestCase {
    private var opened = 0, closed = 0, asked = 0, escapes = 0

    private func door(_ app: AppState) -> DiaryDoor {
        app.drawings.closesShelf = { [weak self] in
            self?.escapes += 1
            return true
        }
        return DiaryDoor(state: app, onOpen: { [weak self] _ in self?.opened += 1 }, onClose: { [weak self] in self?.closed += 1 }, onAsk: { [weak self] in self?.asked += 1 })
    }

    private func appWithQuestions(_ hands: NotedHands = NotedHands()) async throws -> AppState {
        try write([Self.entry("What is a kernel?", hoursAgo: 0.01), Self.entry("Where is Save?")])
        return try await app(hands, keeps: true)
    }

    func testAClickPutsTheQuestionIntoTheFieldAndClosesTheList() async throws {
        let app = try await appWithQuestions()
        let door = door(app)
        XCTAssertNil(door.model)
        app.diary.onShow?()
        let model = try XCTUnwrap(door.model)
        model.ask(app.diary.book.entries[0])
        XCTAssertEqual(app.typed.text, "What is a kernel?")
        XCTAssertNil(door.model)
        XCTAssertEqual([opened, closed, asked], [1, 1, 1])
        XCTAssertEqual(StubAPI.questions.count, 0, "it can be changed before it goes out")
        await app.shutdown()
    }

    func testReturnAsksTheOneThatTheSearchFound() async throws {
        let app = try await appWithQuestions()
        let door = door(app)
        door.open()
        door.model?.search = "kernel"
        XCTAssertEqual(door.model?.handle(.open), true)
        XCTAssertEqual(app.typed.text, "What is a kernel?")
        await app.shutdown()
    }

    /// It has the keyboard, so it goes before the keys are held for a question, before a task types, and when nothing is kept any more.
    func testItMakesWay() async throws {
        let app = try await appWithQuestions()
        let door = door(app)
        for (what, change) in [
            ("the keys are held", { $0.phase = .listening }), ("a task begins", { $0.isActing = true }), ("the switch goes off", { $0.diary.turnOff() }),
        ] as [(String, (AppState) -> Void)] {
            door.open()
            XCTAssertNotNil(door.model, what)
            change(app)
            XCTAssertNil(door.model, what)
            (app.phase, app.isActing) = (.idle, false)
        }
        XCTAssertEqual([opened, closed], [3, 3])
        app.phase = .thinking
        door.open()
        app.phase = .speaking
        XCTAssertNotNil(door.model, "somebody may read while Wisp talks")
        await app.shutdown()
    }

    /// It has the keyboard, so a short command would type into its search field. Two taps of the keys open the panel while Wisp talks, and leave it open.
    func testItIsGoneBeforeAShortCommandPressesKeys() async throws {
        let hands = NotedHands()
        let app = try await appWithQuestions(hands)
        let door = door(app)
        answerSlowly()
        app.ask("How does it work?")
        try await eventually("it talks") { self.heard.all.contains("First this.") }
        door.open()
        for _ in 0 ..< 2 {
            app.beginListening()
            try await Task.sleep(for: .milliseconds(60))
            app.finishListening()
            try await Task.sleep(for: .milliseconds(60))
        }
        XCTAssertNotNil(door.model)
        var isOpen: [Bool] = []
        let watch = app.drawings.$isActing.sink { _ in DispatchQueue.main.async { MainActor.assumeIsolated { isOpen += [door.model != nil] } } }
        app.ask("press command A")
        try await eventually("it was pressed") { hands.performed.count == 1 }
        XCTAssertNil(door.model)
        XCTAssertEqual(isOpen.last, false)
        watch.cancel()
        app.cancel()
        await app.shutdown()
    }

    /// The first step may need the keyboard. After that Wisp works in a window of its own, and they can read here meanwhile.
    func testItCanBeOpenedAgainDuringATask() async throws {
        let app = try await appWithQuestions()
        let door = door(app)
        door.open()
        app.isActing = true
        XCTAssertNil(door.model)
        app.diary.onShow?()
        XCTAssertNotNil(door.model)
        app.isActing = false
        XCTAssertNotNil(door.model)
        XCTAssertEqual([opened, closed], [2, 1])
        await app.shutdown()
    }

    /// While a board is open, Escape comes from there. It is for the list first, then for the shelf, and only then for the board.
    func testEscapeClosesTheListBeforeTheShelf() async throws {
        let app = try await appWithQuestions()
        let door = door(app)
        door.open()
        door.model?.isConfirming = true
        XCTAssertTrue(app.drawings.closesShelf())
        XCTAssertNotNil(door.model, "it only took back Delete all")
        XCTAssertTrue(app.drawings.closesShelf())
        XCTAssertNil(door.model)
        XCTAssertEqual(escapes, 0)
        XCTAssertTrue(app.drawings.closesShelf())
        XCTAssertEqual(escapes, 1, "the shelf is next")
        await app.shutdown()
    }

    func testWhatWasDeletedCanComeBackUntilItCloses() async throws {
        let app = try await appWithQuestions()
        let door = door(app)
        door.open()
        door.model?.delete(app.diary.book.entries[0])
        XCTAssertEqual(app.diary.deleted.count, 1)
        door.close()
        XCTAssertEqual(app.diary.deleted, [])
        door.close()
        XCTAssertEqual(closed, 1)
        await app.shutdown()
    }

    /// The window only does what the door says. It is made here and never shown.
    func testTheWindowListensToTheDoor() async throws {
        let app = try await appWithQuestions()
        XCTAssertNil(app.diary.onShow)
        let window = DiaryWindow(state: app, willShow: { XCTFail("Nobody has asked for it") }, onAsk: {})
        XCTAssertNotNil(app.diary.onShow)
        window.hide()
        await app.shutdown()
    }
}
