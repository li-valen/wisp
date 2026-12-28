import Combine
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Stop" ends a task, and they hear how far it got. What leaves one alone is in BesideTaskTests.
@MainActor
final class StoppedTaskTests: DiaryTestCase {
    private static let stopped = "Stopped. Part of it is done."

    private func working(_ hands: NotedHands, hearing words: String = "") async throws -> AppState {
        var heard = EarlyTestCase.script(words)
        heard.finalText = words
        let app = try await app(hands, keeps: true, hearing: heard)
        try await stop(app, hands, "Make a note", answering: "Sure.\n@do open \"Notes\"\n@do key cmd+n\n@do done \"It is in Notes.\"") { _ in }
        XCTAssertTrue(app.isActing)
        hands.slows = { _ in .zero }
        return app
    }

    /// Everything that was shown until nothing happens any more.
    private func shown(_ app: AppState, by act: () async throws -> Void) async throws -> [String] {
        var notices: [String] = []
        let watch = app.$notice.sink { if let words = $0 { notices += [words] } }
        defer { watch.cancel() }
        try await act()
        try await Task.sleep(for: .milliseconds(150))
        try await eventually("it is quiet") { app.phase == .idle }
        return notices
    }

    func testASpokenCommandSaysThatTheTaskIsOver() async throws {
        for words in ["Cancel that", "Stop"] {
            let hands = NotedHands()
            let app = try await working(hands, hearing: words)
            let notices = try await shown(app) {
                app.beginListening()
                try await Task.sleep(for: .milliseconds(600))
                app.finishListening()
                try await eventually("it was heard") { app.phase == .idle }
            }
            XCTAssertEqual(notices.last, Self.stopped, words)
            XCTAssertEqual(app.notice, Self.stopped, words)
            XCTAssertEqual(StubAPI.questions.count, 1, words)
            await app.shutdown()
            StubAPI.reset()
        }
    }

    func testATypedCommandSaysSoToo() async throws {
        for words in ["Stop", "never mind"] {
            let hands = NotedHands()
            let app = try await working(hands)
            // The panel closes before the first step, and takes what was shown before with it.
            app.isPanelOpen = true
            app.onAct = { app.isPanelOpen = false }
            let notices = try await shown(app) { app.ask(words) }
            XCTAssertEqual(notices.last, Self.stopped, words)
            XCTAssertEqual(app.notice, Self.stopped, words)
            await app.shutdown()
            StubAPI.reset()
        }
    }

    /// What the sentence itself has to say comes after it, and only that is said aloud. Somebody else's task ends with any word of the person's.
    func testBothAreShown() async throws {
        let app = try await working(NotedHands())
        app.stoppedLog = app.hands.log
        app.cancel()
        let words = app.ownAnswer(to: Sentence(text: "Write your answers", hasStoppedTask: true))
        XCTAssertEqual(words, .says("Okay, I'll write my answers."))
        try await app.tell("Okay, I'll write my answers.", answering: "Write your answers")
        XCTAssertEqual(app.notice, "\(Self.stopped) Okay, I'll write my answers.")
        XCTAssertFalse(heard.all.contains { $0.contains("Part of it") })
        await app.shutdown()
    }

    // MARK: - Cancel this

    /// With nothing going on, "this" is the order or the meeting in front.
    func testCancelThisIsForClaudeWhenNothingIsGoingOn() async throws {
        let app = try await app(keeps: true)
        for words in ["Cancel this", "Cancel it", "cancel that please"] {
            XCTAssertNil(app.ownAnswer(to: Sentence(text: words, pointer: .zero)), words)
        }
        for words in ["Cancel", "Stop", "never mind", "enough", "stop it"] {
            XCTAssertEqual(app.ownAnswer(to: Sentence(text: words, pointer: .zero)), .done, words)
        }
        script("It is cancelled.")
        try await ask(app, "Cancel this")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testCancelThisStopsWhatIsGoingOn() async throws {
        let app = try await app(keeps: true)
        answerSlowly()
        app.ask("How does it work?")
        try await eventually("it talks") { self.heard.all.contains("First this.") }
        app.ask("Cancel that")
        XCTAssertEqual(app.phase, .idle)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
        let hands = NotedHands()
        let other = try await working(hands)
        other.ask("Cancel this")
        XCTAssertEqual(other.notice, Self.stopped)
        await other.shutdown()
    }

    func testCancelThatStopsWhatTheHoldHasStopped() async throws {
        var heard = EarlyTestCase.script("Cancel that")
        heard.finalText = "Cancel that"
        let app = try await app(keeps: true, hearing: heard)
        answerSlowly()
        app.ask("How does it work?")
        try await eventually("it talks") { self.heard.all.contains("First this.") }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
        try await eventually("it is over") { app.phase == .idle }
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    // MARK: - Stop writing

    func testStopWritingStopsATask() async throws {
        let app = try await working(NotedHands())
        app.ask("Stop writing")
        XCTAssertFalse(app.isActing)
        XCTAssertEqual(app.notice, Self.stopped)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testStopWritingYourAnswersTurnsTheVoiceOn() async throws {
        let app = try await app(keeps: true)
        for words in ["Stop writing your answers", "Don't write your answers"] {
            XCTAssertNil(app.ownAnswer(to: Sentence(text: words)), "Wisp talks already, so it is about something else")
            app.defaults.set(false, forKey: Switch.speakAnswers.rawValue)
            XCTAssertNotNil(app.ownAnswer(to: Sentence(text: words)), words)
            XCTAssertTrue(Switch.speakAnswers.isOn(in: app.defaults), words)
        }
        app.defaults.set(false, forKey: Switch.speakAnswers.rawValue)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Stop writing")), .done)
        XCTAssertFalse(Switch.speakAnswers.isOn(in: app.defaults), "only what is being written now")
        XCTAssertFalse(app.instant.isComplete("stop writing"), "the rest may still come")
        await app.shutdown()
    }
}
