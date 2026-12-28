import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whatever Wisp only shows stands beside the companion or in the panel. While the companion is gone it is said, once each.
@MainActor
final class HiddenNewsTests: TogetherTestCase {
    private static let stopped = "Stopped. Part of it is done."
    private let hands = NotedHands()

    private func away(hearing words: String? = nil) async throws -> AppState {
        let app = try await wisp(hands, hearing: words)
        app.isHidden = true
        return app
    }

    /// In the middle of a task that has done something already.
    private func working(_ app: AppState) async throws {
        hands.slows = { if case .key = $0 { .seconds(30) } else { .zero } }
        let before = hands.performed.count
        answer("Sure.\n@do open \"Notes\"\n@do key cmd+n\n@do done \"It is in Notes.\"")
        app.ask("Make a note")
        try await eventually("it acts") { self.hands.performed.count == before + 2 }
        hands.slows = { _ in .zero }
    }

    private func hold(_ app: AppState, for time: Duration = .milliseconds(700)) async throws {
        app.beginListening()
        try await Task.sleep(for: time)
        app.finishListening()
    }

    // MARK: - A task that is over

    func testWhyATaskStoppedIsSaidBeforeWhatTheSentenceHasToSay() async throws {
        let app = try await away()
        try await working(app)
        try await ask(app, "Remember that I use Arc")
        XCTAssertEqual(heard.all.suffix(3), ["Sure.", Self.stopped, "Okay, you use Arc."])
        XCTAssertEqual(app.notice, "\(Self.stopped) Okay, you use Arc.")
        await app.shutdown()
    }

    /// The command is done a moment later, and the panel would show both once more then.
    func testItIsSaidOnceBesideACommand() async throws {
        let app = try await away()
        for words in ["Scroll down", "Show my boards", "Stop"] {
            try await working(app)
            let said = heard.all.count
            app.ask(words)
            try await Task.sleep(for: .milliseconds(300))
            try await finish(app)
            XCTAssertEqual(Array(heard.all.dropFirst(said)), [Self.stopped], words)
            StubAPI.reset()
        }
        await app.shutdown()
    }

    func testAHoldThatWasNoQuestionSaysItToo() async throws {
        let app = try await away()
        try await working(app)
        app.beginListening()
        app.abandonListening()
        XCTAssertEqual(heard.all.last, Self.stopped)
        await app.shutdown()
    }

    /// With the companion there, it is only shown.
    func testWithTheCompanionItIsNotSaid() async throws {
        let app = try await wisp(hands)
        try await working(app)
        try await ask(app, "Remember that I use Arc")
        XCTAssertFalse(heard.all.contains(Self.stopped))
        XCTAssertEqual(app.notice, "\(Self.stopped) Okay, you use Arc.")
        await app.shutdown()
    }

    /// Nor can it be heard then, so it stands on a slip.
    func testWithoutTheSoundItIsWritten() async throws {
        isMuted.withLock { $0 = true }
        let app = try await away()
        try await working(app)
        try await ask(app, "Scroll down")
        try await eventually("it is written") { self.written.last == Self.stopped }
        XCTAssertFalse(heard.all.contains(Self.stopped))
        await app.shutdown()
    }

    // MARK: - An answer that waits, and boards

    func testCopyThatInTheMiddleSaysThatItWaitsAndThatItIsDone() async throws {
        let app = try await away(hearing: "Copy that")
        let lines = (1 ... 30).map { "@text \"- Thing \($0)\"\n" }
        (StubAPI.answer, StubAPI.pace) = (["@board text \"Trip\"\n"] + lines + ["Thirty things."], 0.05)
        app.ask("Write me a packing list")
        try await eventually("it writes") { app.drawings.boards.first?.page?.lines.count ?? 0 > 5 }
        try await hold(app)
        try await eventually("it was copied", within: 15) { app.phase == .idle && self.copied.count == 1 }
        XCTAssertEqual(copied.last?.components(separatedBy: "\n").count, 30)
        XCTAssertEqual(heard.all, [AppState.wordsForLater, "Thirty things.", "Copied."])
        XCTAssertEqual(app.lastReply, "Thirty things.", "What Wisp says in the middle is no part of the answer")
        await app.shutdown()
    }

    /// What the companion would have flown to is a mark then, and it goes with what is under it like any other.
    func testAPlaceThatIsMarkedInsteadGoesWithAScroll() async throws {
        let app = try await away()
        (StubAPI.answer, StubAPI.pace) = (["@point 800 450 \"Save\"\nHere. "] + Array(repeating: "And so on. ", count: 8) + ["@point 200 300 \"Later\"\nAnd there."], 0.2)
        app.ask("Where is it?")
        try await eventually("it marks") { self.marks(app) == ["Save"] }
        app.ask("Scroll down")
        try await eventually("it scrolled") { self.hands.performed.count == 1 }
        XCTAssertEqual(marks(app), [])
        try await finish(app)
        XCTAssertEqual(heard.all.last, "And there.")
        XCTAssertEqual(marks(app), [], "Nor is anything of the rest marked, because it is measured in the old picture")
        await app.shutdown()
    }

    func testThatThingsHaveMovedIsSaid() async throws {
        let app = try await away(hearing: "Scroll down")
        (StubAPI.answer, StubAPI.pace) = (["Sure, ", "I will ", "send it ", "now, ", "one ", "moment.\n", "\(StepMark.ofThisLaunch.text) click e1\n"], 0.4)
        app.ask("Send it")
        try await eventually("it begins") { app.draft != nil }
        try await hold(app)
        try await eventually("it stopped", within: 10) { app.notice == AppState.wordsForMovedPage }
        XCTAssertEqual(heard.all.last, AppState.wordsForMovedPage)
        XCTAssertEqual(hands.performed.count, 1, "only the scroll")
        await app.shutdown()
    }

    func testABoardThatIsPutBackIsToldOfOnce() async throws {
        let app = try await away()
        answer(Self.text, "@text 1 \"Thursday works.\"\nIt says Thursday now.")
        try await ask(app, "Write to Anna")
        try await ask(app, "Make it Thursday")
        try await ask(app, "Undo that")
        XCTAssertEqual(heard.all.filter { $0 == AppState.wordsForPutBack }.count, 1)
        XCTAssertEqual(app.drawings.boards.compactMap(\.page?.plainText), ["Friday works."])
        await app.shutdown()
    }
}
