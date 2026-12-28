import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// A short command can ask, wait or open something for a while, and nothing says so. What is said meanwhile is about that.
@MainActor
final class StoppedCommandTests: HandsTestCase {
    private let hands = TwoApps()

    private func opened(hearing words: String = "") throws -> AppState {
        var script = SpokenScript()
        if !words.isEmpty { (script, script.finalText) = (EarlyTestCase.script(words), words) }
        let app = try app(hands, hearing: script)
        app.drawings.frontApp = { [hands] in hands.pid }
        app.defaults.set(true, forKey: AppState.stopHintKey)
        return app
    }

    func testCancelThatStopsACommandThatIsNotDoneYet() async throws {
        answer("I pressed Cancel for you.")
        hands.slows = { _ in .seconds(5) }
        let app = try opened(hearing: "Cancel that.")
        app.ask("press command N")
        try await eventually("it is under way") { self.hands.performed.count == 1 }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        try await eventually("it says so") { app.notice == "Stopped." && app.phase == .idle }
        app.ask("press command N")
        try await eventually("the next one is under way") { self.hands.performed.count == 2 }
        app.ask("cancel this")
        try await eventually("it says so again") { app.notice == "Stopped." && app.phase == .idle }
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(hands.places, [], "neither was carried out")
        await app.shutdown()
    }

    /// With nothing going on it is about something on the screen.
    func testCancelThatIsForClaudeOnceTheCommandIsDone() async throws {
        answer("I pressed Cancel for you.")
        let app = try opened()
        app.ask("press command N")
        try await eventually("it is done") { self.hands.places.count == 1 && app.commandAtWork == nil }
        try await ask(app, "cancel that")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

}
