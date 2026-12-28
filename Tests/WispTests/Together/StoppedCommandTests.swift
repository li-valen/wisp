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

    /// It starts all the same, and nobody would know why it is not there yet.
    func testTheNextCommandSaysWhatIsStillStarting() async throws {
        hands.slows = { if case .open = $0 { .seconds(3) } else { .zero } }
        let app = try opened()
        app.ask("open github.com")
        try await eventually("it is under way") { self.hands.performed.count == 1 }
        app.ask("press command B")
        try await eventually("it says so") { app.notice == "github.com is still starting." && self.hands.places.count == 1 }
        app.ask("open github.com")
        try await eventually("it is under way again") { self.hands.performed.count == 3 }
        app.ask("stop")
        try await eventually("nothing of that") { app.notice == "Stopped." }
        XCTAssertEqual(hands.dropped, 1, "It shall not come forward any more")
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

    /// Its first step waits for a slow app when a command comes in between.
    func testAnAnswerThatWantsToActWaitsForTheCommandBesideIt() async throws {
        hands.readsSlowly(.milliseconds(700))
        answer("Sure, here it goes, and this is a longer sentence.\n@do key cmd+n\n@do done \"There.\"", "There is one already.")
        let app = try opened()
        app.ask("Make a new note")
        try await eventually("its first step waits for the list") { self.hands.watcher.onStop != nil }
        hands.slows = { if case let .key(chord, _) = $0, chord == KeyChord(.character("b"), .command) { .seconds(1.5) } else { .zero } }
        app.ask("press command B")
        XCTAssertNotNil(app.paused)
        try await eventually("Wisp is not busy for good", within: 8) { app.phase == .idle && app.commandAtWork == nil && app.paused == nil }
        XCTAssertEqual(StubAPI.questions.count, 2, "The key has changed what the answer was about, so Claude looks again")
        XCTAssertEqual(hands.places.count, 1)
        XCTAssertNil(app.draft)
        await app.shutdown()
    }

    /// The volume moves nothing, so the answer goes on with what it wanted to do.
    func testAnAnswerThatWantsToActGoesOnAfterTheVolume() async throws {
        hands.readsSlowly(.milliseconds(700))
        answer("Sure, here it goes, and this is a longer sentence.\n@do key cmd+n\n@do done \"There.\"")
        let app = try opened()
        app.instant.knob = SoundKnob(level: { SoundLevel(volume: 0.5, isMuted: false) }, turn: { _ in
            Thread.sleep(forTimeInterval: 1.2)
            return true
        })
        app.ask("Make a new note")
        try await eventually("its first step waits for the list") { self.hands.watcher.onStop != nil }
        app.ask("volume 40")
        XCTAssertNotNil(app.paused)
        try await eventually("it was done", within: 8) { app.phase == .idle && self.hands.places.count == 1 }
        await app.shutdown()
    }
}
