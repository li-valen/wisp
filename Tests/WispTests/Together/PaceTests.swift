import WispCore
import XCTest
@testable import Wisp

/// "Speak slower" and "say that again", which Claude could only claim to do.
@MainActor
final class PaceTests: TogetherTestCase {
    /// The voice of macOS was chosen, so nothing is fetched or loaded. It has the same slider.
    private func withVoice(at speed: Double = VoiceStyle.standardSpeed) async throws -> (AppState, NaturalVoice) {
        let defaults = try settings()
        VoiceStyle(name: nil, speed: speed).save(to: defaults)
        let voice = NaturalVoice(defaults: defaults)
        return (try await wisp(natural: voice), voice)
    }

    func testThePaceChangesAndIsKept() async throws {
        let (app, voice) = try await withVoice()
        try await askWisp(app, "Speak slower")
        XCTAssertEqual(voice.style.speed, 1.05, accuracy: 0.001)
        XCTAssertEqual(heard.all.last, "Okay, a bit slower.")
        try await askWisp(app, "You can talk faster")
        try await askWisp(app, "Faster")
        XCTAssertEqual(voice.style.speed, 1.25, accuracy: 0.001)
        XCTAssertEqual(heard.all.last, "Okay, a bit faster.")
        XCTAssertEqual(VoiceStyle(from: app.defaults).speed, 1.25, accuracy: 0.001, "as with the slider")
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testItEndsWhereTheSliderEnds() async throws {
        let (app, voice) = try await withVoice(at: 0.85)
        try await askWisp(app, "Speak slower")
        XCTAssertEqual(voice.style.speed, 0.8, accuracy: 0.001)
        try await askWisp(app, "Speak slower")
        XCTAssertEqual(heard.all.last, "This is as slow as I can speak.")
        await app.shutdown()
    }

    /// The same words, and nothing on the screen changes. Claude is not asked again, who would say something else.
    func testItSaysTheSameOnceMoreAndLeavesTheScreenAlone() async throws {
        let app = try await wisp()
        answer(Self.ring + Self.text + "Send it before noon.")
        try await ask(app, "Write to Anna, and where is Share?")
        let before = heard.all, notice = app.notice
        XCTAssertEqual(before.count, 3)
        try await askWisp(app, "Say that again")
        XCTAssertEqual(heard.all.suffix(before.count), before[...])
        XCTAssertEqual(heard.all.count, 2 * before.count)
        XCTAssertEqual(marks(app), ["Share"])
        XCTAssertEqual(app.drawings.boards.count, 1)
        XCTAssertEqual([StubAPI.questions.count, app.conversation.exchanges.count], [1, 1])
        XCTAssertEqual(app.notice, notice, "All of it stands in the panel anyway")
        await app.shutdown()
    }

    func testWithNothingSaidYetClaudeIsAsked() async throws {
        let app = try await wisp()
        answer("Hello.")
        try await ask(app, "Say that again")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// While a board moves, "slower" is about that.
    func testABoardThatMovesComesFirst() async throws {
        let (app, voice) = try await withVoice()
        app.drawings.motion.reducesMotion = { false }
        answer("@board plot \"Closing in\" -1..3 -1..7\n@put f x^2 \"x^2\"\n@put h 0.01 \"h\"\n@put l 1+(f(1+h)-f(1))/h*(x-1)\nTake two points.\n@move run h 1.5 slow\nNow one slides into the other.\n")
        try await ask(app, "What is a slope?")
        let speed = voice.style.speed
        app.ask("Slower")
        try await eventually("it is understood") { app.phase == .idle }
        XCTAssertEqual(voice.style.speed, speed)
        XCTAssertEqual(StubAPI.questions.count, 1)
        try await askWisp(app, "Speak slower")
        XCTAssertLessThan(voice.style.speed, speed)
        await app.shutdown()
    }
}
