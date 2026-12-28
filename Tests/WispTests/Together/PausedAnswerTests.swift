import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Scroll down" in the middle of an answer: it is done, and the answer goes on. Every other sentence ends the answer, as ever.
@MainActor
final class PausedAnswerTests: DiaryTestCase {
    private static let lines = 30
    private let hands = NotedHands()

    private func app(hearing words: String) async throws -> AppState {
        var heard = EarlyTestCase.script(words)
        heard.finalText = words
        return try await app(hands, keeps: true, hearing: heard)
    }

    /// Asks for a list that arrives line by line, and returns while it is written.
    private func write(_ app: AppState, after opening: String = "") async throws {
        let lines = (1 ... Self.lines).map { "@text \"- Thing \($0)\"\n" }
        (StubAPI.answer, StubAPI.pace) = ([opening + "@board text \"Trip\"\n"] + lines + ["Thirty things."], 0.05)
        app.ask("Write me a packing list")
        try await eventually("it writes") { self.count(app) > 5 }
    }

    private func count(_ app: AppState) -> Int { app.drawings.boards.first?.page?.lines.count ?? 0 }

    private func hold(_ app: AppState, for time: Duration = .milliseconds(700)) async throws {
        app.beginListening()
        try await Task.sleep(for: time)
        app.finishListening()
    }

    private func finished(_ app: AppState) async throws {
        try await eventually("it is all there", within: 15) { app.phase == .idle && self.count(app) == Self.lines }
        XCTAssertEqual(heard.all.last, "Thirty things.")
        XCTAssertEqual(app.lastReply, "Thirty things.")
        XCTAssertEqual(app.diary.book.entries.map(\.ending), [.answered])
        XCTAssertEqual(StubAPI.questions.count, 1)
    }

    // MARK: - It goes on

    func testAScrollLeavesTheAnswerAlone() async throws {
        let app = try await app(hearing: "Scroll down")
        try await write(app)
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        let written = count(app)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertLessThanOrEqual(count(app), written + 1, "it waits meanwhile")
        app.finishListening()
        try await eventually("it scrolled") { self.hands.performed.count == 1 }
        try await finished(app)
        XCTAssertNil(app.notice)
        await app.shutdown()
    }

    func testTheVoiceGoesOnWhereItWas() async throws {
        let app = try await app(hearing: "Next tab")
        answerSlowly()
        app.ask("How does it work?")
        try await eventually("it talks") { self.heard.all.count >= 2 }
        try await hold(app)
        try await eventually("it was done") { self.hands.performed.count == 1 }
        try await eventually("it goes on") { app.phase == .speaking && self.heard.all.count > 4 }
        XCTAssertEqual(app.diary.book.entries, [], "and is not over")
        app.cancel()
        await app.shutdown()
    }

    func testATypedCommandLeavesItAloneToo() async throws {
        let app = try await app(hearing: "")
        try await write(app)
        app.ask("scroll down")
        try await eventually("it scrolled") { self.hands.performed.count == 1 }
        try await finished(app)
        await app.shutdown()
    }

    /// Two commands right after each other.
    func testTheNextHoldFindsItStillWaiting() async throws {
        let app = try await app(hearing: "Scroll down")
        try await write(app)
        try await hold(app)
        try await Task.sleep(for: .milliseconds(100))
        try await hold(app)
        try await eventually("it scrolled") { !self.hands.performed.isEmpty }
        try await finished(app)
        await app.shutdown()
    }

    /// Another app's shortcut that was held for a while.
    func testAHoldThatWasNoneLeavesItAlone() async throws {
        let app = try await app(hearing: "")
        try await write(app)
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        app.abandonListening()
        try await finished(app)
        await app.shutdown()
    }

    /// What was marked moves away under the marks, and so does everything that the rest of the answer would mark.
    func testMarksDoNotStayOnAPageThatMoved() async throws {
        let app = try await app(hearing: "Scroll down")
        try await write(app, after: "@box 300 200 80 40 \"Here\"\n")
        XCTAssertEqual(app.drawings.screens.flatMap(\.marks).count, 1)
        try await hold(app)
        try await eventually("it scrolled") { self.hands.performed.count == 1 }
        try await finished(app)
        XCTAssertEqual(app.drawings.screens.flatMap(\.marks).count, 0)
        await app.shutdown()
    }

    /// Its places are those of before, so Claude looks again before anything is clicked.
    func testAnAnswerDoesNotActOnAPageThatMoved() async throws {
        let app = try await app(hearing: "Scroll down")
        StubAPI.pace = 0.4
        StubAPI.script([["Sure, ", "I will ", "send it ", "now, ", "one ", "moment.\n", "\(StepMark.ofThisLaunch.text) click e1\n"], ["It is further down."]])
        app.ask("Send it")
        try await eventually("it begins") { app.draft?.interrupted != nil || StubAPI.questions.count == 1 }
        try await hold(app)
        try await eventually("it is over", within: 10) { app.phase == .idle }
        XCTAssertEqual(hands.performed.count, 1, "only the scroll")
        XCTAssertEqual(StubAPI.questions.count, 2)
        let prompt = try sent(1).prompt
        XCTAssertTrue(prompt.hasPrefix("Steps: 1 not run."), prompt)
        XCTAssertEqual(app.lastReply, "Sure, I will send it now, one moment. It is further down.")
        await app.shutdown()
    }

    // MARK: - Copying what is still being written

    func testCopyThatWaitsForTheRest() async throws {
        let app = try await app(hearing: "Copy that")
        try await write(app)
        try await hold(app)
        try await eventually("it says that it waits") { app.notice == "I'll copy it when it is all there." }
        try await eventually("it was copied", within: 15) { app.phase == .idle && self.copied.count == 1 }
        XCTAssertEqual(copied.last?.components(separatedBy: "\n").count, Self.lines)
        XCTAssertEqual(heard.all.suffix(2), ["Thirty things.", "Copied."])
        XCTAssertEqual(app.notice, "Copied.")
        await app.shutdown()
    }

    // MARK: - It ends

    func testEverythingElseEndsIt() async throws {
        for words in ["Stop", "Where is Save?", "Write your answers"] {
            let app = try await app(hearing: words)
            try await write(app)
            (StubAPI.answer, StubAPI.pace) = (["In the File menu."], 0)
            try await hold(app)
            try await eventually("\(words) was answered") { app.phase == .idle }
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertLessThan(count(app), Self.lines, words)
            XCTAssertEqual(app.phase, .idle, words)
            XCTAssertEqual(app.diary.book.entries.first?.ending, .interrupted, words)
            XCTAssertFalse(heard.all.contains("Thirty things."), words)
            await app.shutdown()
            try FileManager.default.removeItem(at: questionsFolder)
            StubAPI.reset()
        }
    }

    /// As soon as the words say that it is a question, and not when the keys go up: what goes out early has to know that the answer is over.
    func testAQuestionEndsItWhileTheKeysAreDown() async throws {
        let app = try await app(hearing: "Where do I find the chart button")
        try await write(app)
        app.beginListening()
        try await eventually("it is over") { app.diary.book.entries.first?.ending == .interrupted }
        XCTAssertEqual(app.phase, .listening)
        app.cancel()
        await app.shutdown()
    }
}
