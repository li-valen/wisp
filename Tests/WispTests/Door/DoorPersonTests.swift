import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// What Wisp shows the person and keeps for them is still there after somebody at the door was answered.
@MainActor
final class DoorPersonTests: DoorAppCase {
    private static let howTo = "@circle 400 300 80 40 \"Export\"\nClick it, and pick PDF."
    private let clock = ManualClock()

    private func opened(_ hands: NotedHands = NotedHands()) throws -> AppState {
        let app = try openApp(hands, cues: NotedCues())
        app.drawings.clock = clock
        return app
    }

    private func marks(_ app: AppState) -> [Int] { app.drawings.screens.map(\.marks.count) }

    /// The clock only counts once the marks sleep on it.
    private func pass(_ time: Duration) async throws {
        try await eventually("the marks wait") { clock.sleeping > 0 }
        clock.advance(by: time)
    }

    // MARK: - Marks and "Do it for me"

    func testWhatTheyAreLookingAtIsLeftAloneForAWhile() async throws {
        answer(Self.howTo, "Owls.")
        let hands = NotedHands()
        let app = try opened(hands)
        try await ask(app, "How do I export this page?")
        XCTAssertEqual(marks(app), [1, 0])
        XCTAssertNotNil(app.drawings.handover.slip)
        for wish in [DoorWish.ask("What is on the screen?"), .ask("scroll down"), .steps(["key cmd+n"])] {
            let no = await call(wish)
            XCTAssertTrue(no.hasFailed, "\(wish)")
            XCTAssertEqual(no.text, "The person is looking at what Wisp has just shown them. That lasts 20 seconds at most, so try again then.")
        }
        let look = await call(.look)
        XCTAssertFalse(look.hasFailed, "It takes nothing away")
        XCTAssertEqual(marks(app), [1, 0])
        XCTAssertNotNil(app.drawings.handover.slip)
        XCTAssertEqual(hands.performed, [])

        try await pass(.seconds(20))
        try await eventually("the marks have gone") { marks(app) == [0, 0] }
        let end = await call(.ask("What is on the screen?"))
        XCTAssertEqual(end.text, "Owls.")
        try await over(app)
        XCTAssertNotNil(app.drawings.handover.takes("Do it for me"), "They can still hand it over")
        await app.shutdown()
    }

    func testDoItForMeIsAboutWhatThePersonWasShown() async throws {
        answer(Self.howTo, "@circle 10 10 40 40 \"Close\"\nThere.", "Sure.\n@do key cmd+e\n@do done \"Exported.\"")
        let app = try opened()
        try await ask(app, "How do I export this page?")
        try await pass(.seconds(20))
        try await eventually("the marks have gone") { marks(app) == [0, 0] }
        _ = await call(.ask("Do it for me"))
        XCTAssertFalse(try sent(1).prompt.contains("Click it, and pick PDF."), "That was not for them")
        try await over(app)
        XCTAssertEqual(marks(app), [1, 0], "What they wanted to have shown stands there as ever")
        XCTAssertNil(app.drawings.handover.slip)
        try await ask(app, "Do it for me")
        XCTAssertTrue(try sent(2).prompt.contains("Click it, and pick PDF."))
        XCTAssertFalse(try sent(2).prompt.contains("Close"))
        await app.shutdown()
    }

    /// Those stay for minutes, so nobody has to wait for them. They go once a step changes the screen under them.
    func testTheMarksOfACheckedProofStayUntilTheScreenChanges() async throws {
        answer("You show it.\n@underline 100 100 200 \"gap\"\nZero is left out.", "Owls.", "Sure.\n@do key cmd+n\n@do done \"There.\"")
        let app = try opened()
        try await ask(app, "Check my proof")
        let early = await call(.ask("What is on the screen?"))
        XCTAssertTrue(early.hasFailed)
        try await pass(.seconds(20))
        try await eventually("Escape is free again") { !app.drawings.marksTakeEscape }
        let owls = await call(.ask("What is on the screen?"))
        XCTAssertEqual(owls.text, "Owls.")
        try await over(app)
        XCTAssertEqual(marks(app), [1, 0])
        XCTAssertTrue(app.drawings.hasLastingMarks)
        XCTAssertNotNil(app.proofs.following("next gap"), "The check goes on")
        let there = await call(.ask("Make a new message"))
        XCTAssertFalse(there.hasFailed, there.text)
        XCTAssertEqual(marks(app).reduce(0, +), 0, "They would be over something else")
        try await over(app)
        await app.shutdown()
    }

    func testNewMarksTakeThePlaceOfThoseThatStay() async throws {
        answer("You show it.\n@underline 100 100 200 \"gap\"\nZero is left out.", "@circle 400 300 80 40 \"Export\"\nThere.")
        let app = try opened()
        try await ask(app, "Check my proof")
        try await pass(.seconds(20))
        try await eventually("Escape is free again") { !app.drawings.marksTakeEscape }
        _ = await call(.ask("Show them the export button"))
        try await over(app)
        XCTAssertEqual(marks(app), [1, 0])
        XCTAssertFalse(app.drawings.hasLastingMarks)
        await app.shutdown()
    }

    /// Minutes are for somebody who thinks about them, and nobody here has asked.
    func testMarksForSomebodyElseGoAfterTheUsualTime() async throws {
        answer("You show it.\n@underline 100 100 200 \"gap\"\nZero is left out.")
        let app = try opened()
        _ = await call(.ask("Check the proof on the screen"))
        try await over(app)
        XCTAssertEqual(marks(app), [1, 0])
        XCTAssertFalse(app.drawings.isLookedAt, "The person has not asked for them")
        try await pass(.seconds(20))
        try await eventually("they have gone") { marks(app) == [0, 0] }
        await app.shutdown()
    }

    // MARK: - Hints

    func testHintsThatWaitAreStillThere() async throws {
        answer("What does T do to a sum?\n@hold\nLinearity splits the sum.\n@hold\nEach half lands on zero.\n", "Owls.", "Sure.\n@do key cmd+n\n@do done \"There.\"")
        let app = try opened()
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        try await ask(app, "How do I do exercise 7?")
        try await eventually("the rest is here") { app.tutor.offer.left == 2 }
        var offers: [Int] = []
        let watching = app.tutor.$offer.sink { offers += [$0.left] }
        for words in ["What is on the screen?", "Make a new message"] {
            let end = await call(.ask(words))
            XCTAssertFalse(end.hasFailed, end.text)
            try await over(app)
        }
        _ = await call(.steps(["key cmd+n"]))
        XCTAssertEqual(offers, [2], "Nothing flickers in the panel either")
        let asked = StubAPI.questions.count
        try await ask(app, "Another hint")
        XCTAssertEqual(StubAPI.questions.count, asked, "It was there already")
        XCTAssertEqual(heard.all.last, "Linearity splits the sum.")
        watching.cancel()
        await app.shutdown()
    }

    /// The rest of the person's hints still arrives, and is refused in the middle of somebody else's task.
    func testARefusalOfTheRestIsAboutThePersonsAnswer() async throws {
        let hands = NotedHands()
        hands.slows = { _ in .seconds(2) }
        let app = try opened(hands)
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        (StubAPI.answer, StubAPI.pace, StubAPI.stop) = (["What does T do?\n@hold\n"] + Array(repeating: "half ", count: 20), 0.1, "refusal")
        try await ask(app, "How do I do exercise 7?")
        XCTAssertEqual(app.conversation.exchanges.count, 1)
        (StubAPI.pace, StubAPI.stop) = (0, "end_turn")
        answer("On it.\n@do key cmd+n\n@do done \"There.\"")
        let running = begin(.ask("Make a message"))
        try await eventually("it acts") { !hands.performed.isEmpty }
        XCTAssertTrue(app.ownTutor.ladder?.isArriving ?? false, "It goes on arriving")
        try await eventually("it was refused") { app.ownTutor.ladder == nil }
        XCTAssertNotNil(app.door.guest)
        let end = await running.value
        XCTAssertFalse(end.hasFailed, end.text)
        try await over(app)
        XCTAssertEqual(app.conversation, Conversation(), "It must not be sent again")
        await app.shutdown()
    }

    /// The button in the panel means the person's own hints, also in the middle of somebody else's task.
    func testTheButtonForAnotherHintWorksWhileSomebodyElseIsAnswered() async throws {
        answer("What does T do to a sum?\n@hold\nLinearity splits the sum.\n", "On it.\n@do key cmd+n\n@do done \"There.\"")
        let hands = NotedHands()
        hands.slows = { _ in .seconds(20) }
        let app = try opened(hands)
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        try await ask(app, "How do I do exercise 7?")
        try await eventually("the rest is here") { app.tutor.offer.left == 1 }
        let running = begin(.ask("Make a message"))
        try await eventually("it acts") { !hands.performed.isEmpty }
        app.pressedForMore(all: true)
        let end = await running.value
        XCTAssertTrue(end.text.hasPrefix("The person stopped it."), end.text)
        try await finish(app)
        XCTAssertEqual(heard.all.last, "Linearity splits the sum.")
        await app.shutdown()
    }

    // MARK: - Boards

    func testTheirBoardsStayAsTheyAre() async throws {
        answer(
            "@board flow \"Login\"\n@node a \"You sign in\" start\nThat is the way.",
            "@clear\n@board flow \"Login\"\n@node z \"Something else\" start\nHere.", "@clear\nGone.", "Sure."
        )
        let app = try opened()
        try await ask(app, "Draw how the login works")
        let theirs = app.drawings.boards
        XCTAssertEqual(theirs.count, 1)
        _ = await call(.ask("Draw the login of the other app"))
        try await over(app)
        XCTAssertEqual(app.drawings.boards.count, 2, "Beside it, although it has the same name")
        XCTAssertEqual(app.drawings.boards.first?.board, theirs[0].board)
        XCTAssertFalse(try sent(1).prompt.contains("You sign in"), "What is on it is not for them")
        _ = await call(.ask("What is on the screen?"))
        try await over(app)
        XCTAssertEqual(app.drawings.boards.map(\.id), theirs.map(\.id), "They can only clear what was drawn for them")
        try await ask(app, "Make it red")
        XCTAssertTrue(try sent(3).prompt.contains("You sign in"), "The person goes on with their own")
        await app.shutdown()
    }

    /// With many boards, the oldest one makes room for a new one.
    func testNoBoardOfTheirsMakesRoomForOneOfSomebodyElse() async throws {
        func board(_ name: String) -> String { "@board flow \"\(name)\"\n@node a \"\(name)\" start\n@node b \"More\"\n@node c \"End\" end\n" }
        answer((1...5).map { board("Mine \($0)") }.joined() + "There.", (1...4).map { board("Yours \($0)") }.joined() + "There.")
        let app = try opened()
        try await ask(app, "Draw them all")
        let theirs = app.drawings.boards.map(\.id)
        _ = await call(.ask("Draw yours"))
        try await over(app)
        XCTAssertTrue(Set(theirs).isSubset(of: app.drawings.boards.map(\.id)))
        await app.shutdown()
    }

    // MARK: - What Wisp does by itself

    func testNobodyElseWritesOnTheirClipboard() async throws {
        answer("@board text \"To Anna\"\n@text \"Friday works.\"\nIt says yes to Friday.", "I can't copy for you.")
        let copied = Heard()
        door = Door(at: address)
        let app = try app(NotedHands(), clipboard: Clipboard { _ in copied.add("copied"); return true })
        app.door.turn(on: true)
        try await ask(app, "Write a reply to Anna")
        let end = await call(.ask("copy the reply"))
        XCTAssertEqual(end.text, "I can't copy for you.")
        XCTAssertEqual(copied.all, [])
        try await over(app)
        try await ask(app, "copy the reply")
        XCTAssertEqual(copied.all, ["copied"], "Theirs, and by themselves")
        await app.shutdown()
    }

    /// "Again" is about what the person has done last.
    func testAgainIsStillAboutTheirOwnCommand() async throws {
        answer("Owls.")
        let hands = NotedHands()
        let app = try opened(hands)
        try await ask(app, "press command T")
        try await eventually("it was pressed") { hands.performed.count == 1 }
        _ = await call(.ask("What is on the screen?"))
        _ = await call(.ask("press command W"))
        try await over(app)
        try await ask(app, "again")
        try await eventually("once more") { hands.performed.count == 3 }
        XCTAssertEqual(hands.performed[2], hands.performed[0])
        await app.shutdown()
    }

    // MARK: - What stands in the panel

    func testADeletedBoardAndAMessageAreStillThere() async throws {
        answer("@board flow \"Login\"\n@node a \"You sign in\" start\nThat is the way.", "Owls.", "Sure.\n@do key cmd+n\n@do done \"There.\"")
        let app = try opened()
        try await ask(app, "Draw how the login works")
        app.deleteBoard(try XCTUnwrap(app.shelf.entries.first?.id))
        app.notice = "I didn't send it, because you didn't answer."
        app.defaults.set(true, forKey: AppState.stopHintKey)  // which is told once ever
        for words in ["What is on the screen?", "Make a new message"] {
            _ = await call(.ask(words))
            try await over(app)
            XCTAssertEqual(app.shelf.deletedBoards.count, 1, "Undo works until their next question")
            XCTAssertEqual(app.notice, "I didn't send it, because you didn't answer.")
        }
        await app.shutdown()
    }

    /// Nothing is said, so Escape is for the app in front.
    func testEscapeStaysWithTheAppInFrontWhileSomebodyElseIsAnswered() async throws {
        answer("It is a page about owls. There are two of them. Both sleep.")
        let app = try opened()
        var talked = false
        let watching = app.$phase.sink { if $0 == .speaking { talked = true } }
        _ = await call(.ask("What is on the screen?"))
        try await over(app)
        XCTAssertFalse(talked)
        watching.cancel()
        await app.shutdown()
    }
}
