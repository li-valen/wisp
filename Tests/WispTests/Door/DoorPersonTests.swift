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
}
