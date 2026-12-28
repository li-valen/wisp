import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// "Open Notes" and "type hello there" from Claude Code. They are carried out as fast as the person's own, but the person has asked for nothing, so nothing of
/// theirs is taken for it.
@MainActor
final class DoorShortTests: DoorAppCase {
    private let hands = TwoApps()

    private func opened() throws -> AppState {
        let app = try openApp(hands, cues: NotedCues())
        app.drawings.frontApp = { [hands] in hands.pid }
        app.defaults.set(true, forKey: AppState.stopHintKey)
        return app
    }

    private func writes(for time: Duration) async throws {
        let end = ContinuousClock.now + time
        while ContinuousClock.now < end {
            hands.personTypes()
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// The words of a guest say nothing of what the person has done until then.
    func testATextDoesNotComeIntoTheMiddleOfTheirWord() async throws {
        let app = try opened()
        try await writes(for: .milliseconds(300))
        let running = begin(.ask("type hello there"))
        try await writes(for: .milliseconds(500))
        let end = await running.value
        XCTAssertFalse(end.hasFailed, end.text)
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(hands.rested.first), HandsTiming.rest)
        try await over(app)
        await app.shutdown()
    }

    func testNothingThatAGuestOpensComesToTheFront() async throws {
        let app = try opened()
        let short = await call(.ask("open github.com"))
        XCTAssertEqual(short.text, "github.com is behind the person's window.")
        _ = await call(.steps(["open \"github.com\""]))
        answer("Sure.\n@do open \"Notes\"\n@do done \"It is open.\"")
        _ = await call(.ask("Open Notes for my list, please, and tell me when it is there"))
        XCTAssertEqual(hands.fronts, [false, false, false], "nobody at the Mac waits for it")
        try await over(app)
        app.ask("open github.com")
        try await eventually("their own is open") { self.hands.fronts.count == 4 && app.commandAtWork == nil }
        XCTAssertEqual(hands.fronts.last, true)
        await app.shutdown()
    }

    func testAShortCommandLeavesAHalfWrittenQuestionInThePanel() async throws {
        let app = try opened()
        var closes: [String] = []
        app.onCommand = { closes += ["whatever is in it"] }
        app.onAct = { closes += ["unless something is typed"] }
        let end = await call(.ask("press command T"))
        XCTAssertFalse(end.hasFailed, end.text)
        XCTAssertEqual(closes, ["unless something is typed"])
        try await over(app)
        await app.shutdown()
    }

    func testTheSlipIsThereAsLongAsAShortCommandTakes() async throws {
        hands.slows = { _ in .milliseconds(1500) }
        let app = try opened()
        for words in ["open github.com", "press command W"] {
            let running = begin(.ask(words))
            try await eventually("it says who does what") { app.speaker.paper.slip?.text.lines.joined(separator: " ").contains(words) == true }
            _ = await running.value
            XCTAssertNil(app.speaker.paper.slip)
            try await over(app)
        }
        await app.shutdown()
    }
}
