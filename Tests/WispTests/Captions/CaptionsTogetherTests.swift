import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Captions with marks that are kept or covered, an answer that waits while something is said in the middle of it, and a task that was stopped.
@MainActor
final class CaptionsTogetherTests: DoorTogetherCase {
    private static let mark = "@circle 100 100 80 40 \"Share\"\n"
    private static let place = "@point 800 450 \"Save\"\n"
    private static let stopped = "Stopped. Part of it is done."
    private let hands = NotedHands()

    private func shown(_ app: AppState) -> String? { app.speaker.paper.slip?.text.words }

    /// Asks something with an answer that goes on for a while, and returns while Wisp talks.
    private func talking(_ app: AppState, _ opening: String = "") async throws {
        (StubAPI.answer, StubAPI.pace) = ([opening + "First comes this one. "] + (1 ... 60).map { "Then comes number \($0). " }, 0.2)
        app.ask("How does it work?")
        try await eventually("it talks") { self.heard.all.contains("First comes this one.") && app.phase == .speaking }
    }

    /// The keys are down, and so far it can be a command.
    private func listening(_ app: AppState) async throws {
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
    }

    private func hold(_ app: AppState) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
    }

    // MARK: - Marks that are kept

    func testKeptMarksKeepNoWordsAway() async throws {
        voice = patient(0.3)
        let app = try await wisp()
        answer(Self.mark + "It is up here.", "It opens a small menu.")
        try await ask(app, "Where is Share?")
        XCTAssertEqual(captioned, [])
        try await askWisp(app, "Keep that there")
        XCTAssertEqual(captioned, [heard.all.last], "What Wisp says about it is no part of the answer")
        try await ask(app, "What does it do?")
        XCTAssertEqual(captioned.dropFirst(), ["It opens a small menu."])
        XCTAssertEqual(marks(app), ["Share"])
        await app.shutdown()
    }

    func testAMarkOfItsOwnBesideThemDoes() async throws {
        voice = patient(0.3)
        let app = try await wisp()
        answer(Self.mark + "It is up here.", "@circle 600 500 80 40 \"Export\"\nIt is down there.")
        try await ask(app, "Where is Share?")
        try await askWisp(app, "Keep that there")
        try await ask(app, "And Export?")
        XCTAssertEqual(heard.all.last, "It is down there.")
        XCTAssertEqual(captioned.count, 1, "that it stays")
        XCTAssertEqual(Set(marks(app)), ["Share", "Export"])
        await app.shutdown()
    }

    /// Whoever keeps them while the answer goes on still sees them.
    func testWhatThisAnswerHasDrawnCountsAlsoOnceItIsKept() {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: Self.mark)
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertTrue(drawings.isShowing)
        _ = drawings.finish()
        _ = drawings.begin(question: "And then?", on: TwoDisplays.pictures(), isDrawing: true)
        XCTAssertFalse(drawings.isShowing, "The next answer did not draw them")
        XCTAssertTrue(drawings.hasAnyMarks)
    }

    // MARK: - Marks that are covered

    /// Marks go out of sight with their window, and come back with it.
    func testUnderAnotherWindowAMarkIsNotToBeSeen() async throws {
        let page = DeskWindow(number: 7, process: 100, frame: CGRect(x: 0, y: 70, width: 1500, height: 870), title: "Prices")
        let other = DeskWindow(number: 8, process: 200, frame: CGRect(x: 0, y: 70, width: 1500, height: 870), title: "Chat")
        desk.withLock { $0 = [page] }
        voice = patient(20)
        let app = try await wisp()
        answer(Self.mark + "It is up here.")
        app.ask("Where is Share?")
        // The pen begins a moment after the voice, and until then the mark counts as shown whatever is in front of its window.
        try await eventually("it talks, and the mark is there") { self.heard.all.count == 1 && self.marks(app) == ["Share"] }
        app.drawings.looked(at: [page])
        XCTAssertTrue(app.drawings.isShowing)
        XCTAssertNil(shown(app))
        app.drawings.looked(at: [other, page])
        XCTAssertFalse(app.drawings.isShowing)
        try await eventually("the words are there instead") { self.shown(app) == "It is up here." }
        app.drawings.looked(at: [page, other])
        try await eventually("they make way again") { self.shown(app) == nil }
        XCTAssertEqual(marks(app), ["Share"])
        app.cancel()
        await app.shutdown()
    }

    // MARK: - An answer that waits

    /// The slip stands there as long as it waits, and turns again with the voice.
    func testAHoldThatWasNoQuestionLeavesTheSlip() async throws {
        voice = patient(0.8)
        let app = try await wisp(hands, hearing: "Scroll down")
        try await talking(app)
        try await eventually("it stands there") { self.shown(app) != nil }
        try await listening(app)
        let (slip, count) = (try XCTUnwrap(app.speaker.paper.slip), captioned.count)
        try await Task.sleep(for: .milliseconds(1200))
        XCTAssertEqual(app.speaker.paper.slip, slip)
        app.abandonListening()
        try await eventually("they go on") { self.captioned.count > count + 1 }
        XCTAssertEqual(written, [])
        app.cancel()
        XCTAssertNil(shown(app))
        await app.shutdown()
    }

    /// The marks were measured before the page moved, so they are gone, and nothing else says what Wisp says.
    func testAScrollInTheMiddleBringsTheWordsUp() async throws {
        voice = patient(0.8)
        let app = try await wisp(hands, hearing: "Scroll down")
        try await talking(app, Self.mark)
        XCTAssertEqual(captioned, [])
        try await hold(app)
        try await eventually("it scrolled") { self.hands.performed.count == 1 }
        try await eventually("the words are there") { self.captioned.count > 1 }
        XCTAssertEqual(marks(app), [])
        XCTAssertEqual(StubAPI.questions.count, 1)
        app.cancel()
        await app.shutdown()
    }

    /// The marks are still there then.
    func testAfterAHoldThatWasNoQuestionMarksKeepThemAway() async throws {
        voice = patient(0.5)
        let app = try await wisp(hands, hearing: "Scroll down")
        try await talking(app, Self.mark)
        try await listening(app)
        app.abandonListening()
        let said = heard.all.count
        try await eventually("it goes on") { self.heard.all.count > said + 2 }
        XCTAssertEqual(captioned, [])
        app.cancel()
        await app.shutdown()
    }

    /// Listening brings the ember home, and it does not fly back.
    func testTheEmberThatCameHomePointsAtNothing() async throws {
        voice = patient(0.8)
        let app = try await wisp(hands, hearing: "Scroll down")
        try await talking(app, Self.place)
        XCTAssertEqual(companion.calls, ["fly to Save"])
        XCTAssertEqual(captioned, [])
        try await listening(app)
        app.abandonListening()
        try await eventually("the words are there") { self.captioned.count > 1 }
        app.cancel()
        await app.shutdown()
    }

    /// It is over then, and what Wisp says about it is no part of it.
    func testKeepThatInTheMiddleIsSaidWithACaption() async throws {
        voice = patient(0.5)
        let app = try await wisp(hands, hearing: "Keep that there")
        try await talking(app, Self.mark)
        try await hold(app)
        try await eventually("it is said") { self.heard.all.last?.hasPrefix("It stays until") == true }
        try await finish(app)
        XCTAssertEqual(captioned, [heard.all.last])
        XCTAssertEqual(marks(app), ["Share"])
        await app.shutdown()
    }

    // MARK: - Beside a task

    /// It goes on, and what else was done for them is only shown.
    func testWhatIsToldBesideATaskIsInTheBubbleAndOnNoSlip() async throws {
        voice = patient(0.3)
        let app = try await wisp(hands)
        hands.slows = { if case .key = $0 { .seconds(30) } else { .zero } }
        answer("Sure.\n@do key cmd+n\n@do done \"It is there.\"")
        app.ask("Make a note")
        try await eventually("it acts") { self.hands.performed.count == 1 && self.heard.all == ["Sure."] }
        let before = captioned.count
        app.ask("Remember that I use Arc")
        try await eventually("it goes on") { app.notice == "Okay, you use Arc." && app.paused == nil }
        XCTAssertFalse(app.speaker.shows("Okay, you use Arc."), "so it hangs there")
        XCTAssertEqual([captioned.count, heard.all.count], [before, 1])
        XCTAssertTrue(app.isActing)
        app.cancel()
        await app.shutdown()
    }

    /// Claude Code's is over then. That stands in front of what the sentence has to say, and all of that is in the bubble.
    func testWhatHangsInTheBubbleWithTheEndOfATaskHasNoCaption() async throws {
        voice = patient(0.3)
        let app = try await open(hands)
        hands.slows = { if case .key = $0 { .seconds(30) } else { .zero } }
        answer("Sure.\n@do open \"Notes\"\n@do key cmd+n\n@do done \"It is in Notes.\"")
        let running = begin(.ask("Make a note"))
        try await eventually("it acts") { self.hands.performed.count == 2 }
        let before = captioned.count
        try await askWisp(app, "Remember that I use Arc")
        XCTAssertEqual(app.notice, "\(Self.stopped) Okay, you use Arc.")
        XCTAssertFalse(app.speaker.shows(try XCTUnwrap(app.notice)), "so it hangs there")
        XCTAssertEqual(captioned.count, before, "and the same words are not on a slip as well")
        XCTAssertEqual(heard.all.last, "Okay, you use Arc.")
        try await askWisp(app, "Remember that Anna works at Google")
        XCTAssertEqual(captioned.count, before + 1, "This has nothing to do with the task")
        _ = await running.value
        await app.shutdown()
    }
}
