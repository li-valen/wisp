import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// Whoever comes in has a conversation of their own.
@MainActor
final class DoorTalkTests: DoorAppCase {
    func testTenQuestionsFromTheDoorAndThePersonsOwnIsStillKnown() async throws {
        answer("The rank is 3.", "One.", "2.", "3.", "4.", "5.", "6.", "7.", "8.", "9.", "10.", "Because of the third row.")
        let app = try openApp(cues: NotedCues())
        try await ask(app, "What is the rank of this matrix?")
        for number in 1...10 {
            _ = await call(.ask("Door question \(number)"))
            try await over(app)
        }
        XCTAssertEqual(app.lastQuestion, "What is the rank of this matrix?")
        XCTAssertEqual(app.lastReply, "The rank is 3.", "The panel shows theirs, and that is what copying means")
        try await ask(app, "Why three?")
        XCTAssertEqual(try sent(11).earlier, ["What is the rank of this matrix?", "The rank is 3."])
        await app.shutdown()
    }

    func testEachConnectionKnowsOnlyItsOwnTalk() async throws {
        answer("The rank is 3.", "Owls.", "Two.", "Nothing.")
        let app = try openApp(cues: NotedCues())
        try await ask(app, "What is the rank of this matrix?")
        for words in ["What is on the screen?", "How many?"] {
            _ = await call(.ask(words))
            try await over(app)
        }
        XCTAssertEqual(try sent(1).earlier, [], "What the person has asked is not for them")
        XCTAssertEqual(try sent(2).earlier, ["What is on the screen?", "Owls."])
        _ = await call(.ask("What did they ask you before?"), by: DoorClient(at: address))
        XCTAssertEqual(try sent(3).earlier, [])
        await app.shutdown()
    }

    func testForgetConversationIsForAllOfThem() async throws {
        answer("Owls.", "What do you mean?")
        let app = try openApp(cues: NotedCues())
        _ = await call(.ask("What is on the screen?"))
        try await over(app)
        XCTAssertFalse(app.hasMemory, "None of it is the person's")
        app.clearHistory()
        _ = await call(.ask("How many?"))
        XCTAssertEqual(try sent(1).earlier, [])
        await app.shutdown()
    }

    func testTheListOfQuestionsIsThePersonsOwn() async throws {
        answer("The rank is 3.", "@board flow \"Owls\"\n@node a \"An owl\" start\nOwls.")
        let app = try openApp(cues: NotedCues())
        app.diary.turnOn()
        try await ask(app, "What is the rank of this matrix?")
        let before = app.diary.book
        _ = await call(.ask("Draw an owl"))
        try await over(app)
        XCTAssertEqual(app.diary.book, before, "Neither the question nor its board")
        app.diary.turnOff()
        await app.shutdown()
    }

    /// Cut off in the middle, what was said until then is not the person's either.
    func testWhatWasCutOffIsNotRememberedAsTheirs() async throws {
        answer("On it, I begin.\n@do key cmd+n\n@do done \"There.\"")
        let hands = NotedHands()
        hands.slows = { _ in .seconds(20) }
        let app = try openApp(hands, cues: NotedCues())
        let running = begin(.ask("Make a message"))
        try await eventually("it acts") { !hands.performed.isEmpty }
        app.cancel()
        _ = await running.value
        XCTAssertEqual(app.conversation, Conversation())
        XCTAssertEqual(app.lastReply, "")
        await app.shutdown()
    }

    // MARK: - Tasks

    func testABrokenOffTaskIsToldToWhoeverWantedIt() async throws {
        answer(Self.answerToSend, "Owls.", "What do you mean?", "Fine.", Self.answerToSend, "Okay.", "Hm.")
        let app = try openApp(cues: NotedCues())
        try await ask(app, "Send it")  // no, says the person
        _ = await call(.ask("What is on the screen?"))
        XCTAssertFalse(try sent(1).prompt.contains("they said no to a step"))
        try await over(app)
        try await ask(app, "Go on")
        XCTAssertTrue(try sent(2).prompt.contains("they said no to a step"), "Nobody else has used it up")
        try await ask(app, "What time is it?")

        _ = await call(.ask("Send it now"))
        try await over(app)
        try await ask(app, "What is this?")
        XCTAssertFalse(try sent(5).prompt.contains("they said no to a step"))
        _ = await call(.ask("Go on"))
        XCTAssertTrue(try sent(6).prompt.contains("they said no to a step"), "They hear what became of theirs")
        await app.shutdown()
    }

    /// "Go on with that", says somebody who has watched it.
    func testThePersonsNextQuestionSaysOnceWhatWasDoneForSomebodyElse() async throws {
        answer("Owls.", "Sure.\n@do key cmd+n\n@do done \"There.\"", "What do you mean?", "Fine.")
        let app = try openApp(cues: NotedCues())
        _ = await call(.ask("What is on the screen?"))
        try await over(app)
        let quiet = app.prompt(for: "Go on with that", board: nil)
        XCTAssertFalse(quiet.contains("Claude Code"), "Nothing was done")
        _ = await call(.ask("Make a new message"))
        try await over(app)
        try await ask(app, "Go on with that")
        let prompt = try sent(2).prompt
        XCTAssertTrue(prompt.contains("Claude Code, a program that they let use you, had this done on their Mac"), prompt)
        XCTAssertTrue(prompt.contains("Make a new message") && prompt.contains("press Command+N"), prompt)
        XCTAssertTrue(prompt.hasSuffix("Go on with that"))
        try await ask(app, "What is this?")
        XCTAssertFalse(try sent(3).prompt.contains("Claude Code"))
        await app.shutdown()
    }
}
