import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Taking something off the list by saying so, and asking what is on it.
@MainActor
final class MemoryForgetTests: MemoryTestCase {
    /// Later on, "that" is about something that Claude said.
    func testForgetThatOnlyMeansWhatWasKeptJustNow() async throws {
        let app = try app()
        try await say("Remember that I use Arc", to: app)
        try await say("What is this?", to: app)
        try await say("Forget that", to: app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(app.memory.kept.facts, ["I use Arc"])
        XCTAssertTrue(try sent(1).prompt.contains("nothing was taken off the list"), "Claude must not say that it forgot something")
        await app.shutdown()
    }

    func testWhenSeveralThingsFitThePersonPicks() async throws {
        let app = try app()
        try await say("Remember that I use Arc at home", to: app)
        try await say("Remember that I use Arc at work", to: app)
        let words = try await say("Forget that I use Arc", to: app)
        XCTAssertEqual(words, RememberReply.whichOne)
        XCTAssertTrue(app.isShowingMore)
        XCTAssertEqual(app.memory.kept.facts.count, 2)
        await app.shutdown()
    }

    func testWhatIsNotOnTheListIsAQuestionForClaude() async throws {
        let app = try app()
        try await say("Forget that I use Safari", to: app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertTrue(try sent(0).prompt.contains("nothing was taken off the list"))
        await app.shutdown()
    }

    func testTellingOpensTheList() async throws {
        let app = try app()
        var opened = 0
        app.onDoublePress = { opened += 1 }
        let nothing = try await say("What do you know about me?", to: app)
        XCTAssertTrue(nothing.hasPrefix("Nothing yet."), nothing)
        XCTAssertEqual(opened, 0)
        try await say("Remember that I use Arc", to: app)
        try await say("Remember that in Mail I sign with Best, Sam", to: app)
        let words = try await say("What do you know about me?", to: app)
        XCTAssertEqual(words, "You use Arc. In Mail, you sign with Best, Sam.")
        XCTAssertEqual(opened, 1)
        XCTAssertTrue(app.isShowingMore)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testForgettingAllOfItCanBeUndoneOnTheList() async throws {
        let app = try app()
        try await say("Remember that I use Arc", to: app)
        try await say("Call me Sam", to: app)
        try await say("Forget everything about me", to: app)
        XCTAssertTrue(app.memory.kept.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        app.toggleMemory(.fact("Call me Sam"))
        XCTAssertEqual(app.memory.kept.facts, ["Call me Sam"])
        await app.shutdown()
    }

    func testForgetConversationLeavesItAlone() async throws {
        let app = try app()
        try await say("Remember that I use Arc", to: app)
        try await say("What is this?", to: app)
        app.clearHistory()
        XCTAssertEqual(app.memory.kept.facts, ["I use Arc"])
        XCTAssertTrue(app.system.contains("- I use Arc"))
        await app.shutdown()
    }

    /// Nobody has heard an answer in between, but the question was not about the list.
    func testForgetThatIsNotAboutTheListOnceAQuestionWentOut() async throws {
        for hasForgottenConversation in [true, false] {
            StubAPI.reset()
            let app = try app()
            try await say("Call me Sam", to: app)
            if hasForgottenConversation {
                try await say("What is this?", to: app)
                app.clearHistory()
            } else {
                StubAPI.pace = 30
                app.ask("What is this?")
                try await eventually("it was asked") { StubAPI.questions.count == 1 }
                app.cancel()
                StubAPI.pace = 0
            }
            XCTAssertTrue(app.conversation.exchanges.isEmpty)
            try await say("Forget that", to: app)
            XCTAssertEqual(StubAPI.questions.count, 2)
            XCTAssertEqual(app.memory.kept.facts, ["Call me Sam"])
            try await say("Forget my name", to: app)
            await app.shutdown()
        }
    }

    // MARK: - Something else was meant

    func testCallingOffAMailTakesNothingOff() async throws {
        let app = try app()
        try await say("Remember that my email is sam@example.com", to: app)
        try await say("Never mind, forget about the email", to: app)
        XCTAssertEqual(StubAPI.questions.count, 1, "That was for Claude")
        XCTAssertEqual(app.memory.kept.facts, ["My email is sam@example.com"])

        var opened = 0
        app.onDoublePress = { opened += 1 }
        let words = try await say("Forget about the email", to: app)
        XCTAssertEqual(words, RememberReply.whichOne)
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(app.memory.kept.facts, ["My email is sam@example.com"])

        let gone = try await say("Forget my email", to: app)
        XCTAssertEqual(gone, "Okay, I forgot your email.", "It says which")
        XCTAssertTrue(app.memory.kept.isEmpty)
        await app.shutdown()
    }

    /// The task was stopped a moment ago, so this is about the task.
    func testAfterATaskForgetAboutItIsAboutTheTask() async throws {
        let hands = NotedHands()
        hands.slows = { _ in .seconds(30) }
        let app = try app(hands: hands)
        try await say("Remember that Anna is my sister", to: app)
        answer("Sure.\n@do key cmd+n\n", "All right.")
        app.ask("Write to Anna that I'm late")
        try await eventually("it acts") { !hands.performed.isEmpty }
        app.cancel()
        try await say("Forget about Anna", to: app)
        XCTAssertEqual(app.memory.kept.facts, ["Anna is my sister"])
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    // MARK: - The way back

    /// "Stop answering in French" is what people say, and French must not come back after a restart.
    func testAStandingWishIsStopped() async throws {
        let app = try app()
        try await say("From now on answer in French", to: app)
        try await say("What is this?", to: app)
        let words = try await say("Stop answering in French", to: app)
        XCTAssertEqual(words, "Okay, “Answer in French” is off the list.")
        XCTAssertFalse(app.system.contains("French"))
        XCTAssertTrue(memory().kept.isEmpty, "Also on the disk")

        try await say("From now on answer in French", to: app)
        try await say("Stop answering in English", to: app)
        XCTAssertTrue(try sent(1).prompt.contains("still counts for every question: \"Answer in French\""))
        await app.shutdown()
    }

    /// A misheard name takes the place of the right one, and "forget that" is the first thing that anybody says then.
    func testTheOldNameComesBack() async throws {
        let app = try app()
        try await say("Remember that I use Arc", to: app)
        try await say("Call me Sam", to: app)
        let words = try await say("Call me Psalm", to: app)
        XCTAssertEqual(words, "Okay, Psalm.")
        XCTAssertEqual(app.memory.kept.facts, ["I use Arc", "Call me Psalm"])
        XCTAssertEqual(app.memory.listed.facts, ["I use Arc", "Call me Sam", "Call me Psalm"], "The old one is crossed off")
        let again = try await say("Forget that", to: app)
        XCTAssertEqual(again, "Okay, Sam again.")
        XCTAssertEqual(app.memory.kept.facts, ["I use Arc", "Call me Sam"])
        XCTAssertEqual(memory().kept.facts, ["I use Arc", "Call me Sam"])
        await app.shutdown()
    }
}
