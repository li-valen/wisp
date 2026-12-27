import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Write your answers" and "talk to me again" in whole questions, and the sentences that only sound like them.
@MainActor
final class WrittenWishTests: WrittenTestCase {
    func testWriteYourAnswersAndTalkToMeAgain() async throws {
        let app = try app()
        app.ask("Write your answers.")
        try await finish(app)
        XCTAssertFalse(Switch.speakAnswers.isOn(in: app.defaults))
        XCTAssertEqual(spoken, [])
        XCTAssertEqual(written.count, 1)
        app.ask("Talk to me again.")
        try await finish(app)
        XCTAssertTrue(Switch.speakAnswers.isOn(in: app.defaults))
        XCTAssertEqual(spoken.count, 1)
        XCTAssertEqual(written.count, 1)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    /// Or somebody would wait for a voice that cannot be heard.
    func testTalkToMeAgainSaysWhenTheMacIsMuted() async throws {
        let app = try app(isMuted: true)
        app.ask("Talk to me again.")
        try await finish(app)
        XCTAssertEqual(spoken, [])
        XCTAssertTrue(try XCTUnwrap(written.first).contains("sound"))
        isMuted.withLock { $0 = false }
        app.ask("Talk to me again.")
        try await finish(app)
        XCTAssertEqual(spoken.count, 1)
        XCTAssertFalse(spoken[0].contains("sound"), "It looks anew")
        await app.shutdown()
    }

    // MARK: Not about the voice

    /// With a worksheet in front this is a request like any other. It used to be lost, and Wisp stayed silent from then on.
    func testWriteTheAnswersIsSomethingToDo() async throws {
        let hands = NotedHands()
        let app = try app(hands: hands)
        let mark = StepMark.ofThisLaunch.text
        StubAPI.answer = ["Sure.\n", "\(mark) type \"x = 4\"\n", "\(mark) done \"It is there.\"\n"]
        app.ask("Write the answers.")
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertFalse(hands.performed.isEmpty)
        XCTAssertTrue(Switch.speakAnswers.isOn(in: app.defaults))
        XCTAssertEqual(written, [])
        await app.shutdown()
    }

    /// While Wisp talks anyway, "speak again" means "say that once more".
    func testSpeakAgainIsForClaudeWhileTheVoiceIsOn() async throws {
        let app = try app()
        for sentence in ["Speak again.", "Talk again", "Can you speak again?", "Say your answers again"] {
            XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence)), sentence)
        }
        app.defaults.set(false, forKey: Switch.speakAnswers.rawValue)
        XCTAssertNotNil(app.ownAnswer(to: Sentence(text: "Speak again.")), "but not once it has fallen silent")
        XCTAssertTrue(Switch.speakAnswers.isOn(in: app.defaults))
        await app.shutdown()
    }

    /// While it writes anyway, "write your answers" can only mean the sheet in front. The same if something on that was circled.
    func testWriteYourAnswersIsForClaudeWhenItCannotMeanTheVoice() async throws {
        let app = try app()
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Write your answers.", isAboutScreen: true)))
        XCTAssertTrue(Switch.speakAnswers.isOn(in: app.defaults))
        app.defaults.set(false, forKey: Switch.speakAnswers.rawValue)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Write your answers.")))
        XCTAssertNotNil(app.ownAnswer(to: Sentence(text: "Turn off speak answers.")), "This can mean nothing else")
        XCTAssertFalse(Switch.speakAnswers.isOn(in: app.defaults))
        await app.shutdown()
    }
}
