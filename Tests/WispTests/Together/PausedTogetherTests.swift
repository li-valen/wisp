import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// An answer that waits while something is said in the middle of it, with what else there is: marks that stay until the words are known, kept marks,
/// the memory, the shelf, the microphone in the panel, the settings under More and what an answer costs.
@MainActor
final class PausedTogetherTests: TogetherTestCase {
    private static let mark = "@circle 100 100 80 40 \"Share\"\n"
    private let hands = NotedHands()

    /// Asks something with an answer that goes on for half a minute, and returns while Wisp talks.
    private func talking(_ app: AppState, _ opening: String = "") async throws {
        (StubAPI.answer, StubAPI.pace) = ([opening + "First this. "] + Array(repeating: "Then that. ", count: 100), 0.3)
        app.ask("How does it work?")
        try await eventually("it talks") { self.heard.all.contains("First this.") && app.phase == .speaking }
    }

    private func hold(_ app: AppState, for time: Duration = .milliseconds(700)) async throws {
        app.beginListening()
        try await Task.sleep(for: time)
        app.finishListening()
    }

    private func goesOn(_ app: AppState, line: UInt = #line) async throws {
        let said = heard.all.count
        try await eventually("it goes on (line \(line))") { app.phase == .speaking && self.heard.all.count > said + 1 }
        XCTAssertFalse(app.diary.book.entries.contains { $0.ending != .answered }, line: line)
    }

    /// Keeps the ring on the screen with the pointer, and one on the other screen.
    private func keepTwo(_ app: AppState) async throws {
        answer(Self.mark + "@circle 100 100 80 40 \"Export\" s2\nHere.")
        try await ask(app, "Where are they?")
        try await ask(app, "Keep that there")
        XCTAssertEqual(Set(marks(app)), ["Share", "Export"])
    }

    // MARK: - Marks

    /// They may be about to say "keep that there", and until then nobody knows that it was no question.
    func testWhatTheAnswerMarkedStaysWhileItWaitsAndAfterwards() async throws {
        let app = try await wisp(hands)
        try await talking(app, Self.mark)
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        XCTAssertEqual(marks(app), ["Share"])
        app.abandonListening()
        try await goesOn(app)
        XCTAssertEqual(marks(app), ["Share"])
        app.cancel()
        await app.shutdown()
    }

    func testKeepThatInTheMiddleKeepsTheMarkAndEndsTheAnswer() async throws {
        let app = try await wisp(hands, hearing: "Keep that there")
        try await talking(app, Self.mark)
        try await hold(app)
        try await finish(app)
        XCTAssertEqual(app.drawings.keeper.kept.map { $0.screen.shown.compactMap { $0.shown?.0 } }, [["Share"]])
        XCTAssertEqual(app.diary.book.entries.map(\.ending), [.interrupted])
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// The same for one that only waits until all of it is there.
    func testCopyingLaterLeavesTheMark() async throws {
        let app = try await wisp(hands, hearing: "Copy that")
        try await talking(app, Self.mark + Self.text)
        try await hold(app)
        try await eventually("it says that it waits") { app.notice == AppState.wordsForLater }
        try await goesOn(app)
        XCTAssertEqual(marks(app), ["Share"])
        app.cancel()
        await app.shutdown()
    }

    /// The text under the pointer moves, and nothing on the other screen does.
    func testAScrollTakesOnlyTheKeptMarksUnderThePointer() async throws {
        let app = try await wisp(hands, hearing: "Scroll down")
        try await keepTwo(app)
        try await talking(app, "@box 600 500 80 40 \"New\"\n")
        XCTAssertEqual(Set(marks(app)), ["Share", "Export", "New"])
        try await hold(app)
        try await eventually("it scrolled") { self.hands.performed.count == 1 }
        try await goesOn(app)
        XCTAssertEqual(marks(app), ["Export"])
        app.cancel()
        await app.shutdown()
    }

    /// Kept marks belong to their page, which has another title. Those of the answer belong to a picture that is not true any more.
    func testAnotherTabTakesOnlyTheMarksOfTheAnswer() async throws {
        let app = try await wisp(hands, hearing: "Next tab")
        try await keepTwo(app)
        try await talking(app, "@box 600 500 80 40 \"New\"\n")
        try await hold(app)
        try await eventually("it was done") { self.hands.performed.count == 1 }
        try await goesOn(app)
        XCTAssertEqual(Set(marks(app)), ["Share", "Export"])
        app.cancel()
        await app.shutdown()
    }

    /// It is the same page with the same title, and everything on it is somewhere else.
    func testZoomingTakesKeptMarksOfTheWindowInFront() async throws {
        let app = try await wisp(hands)
        let window = DeskWindow(number: 7, process: 100, frame: CGRect(x: 0, y: 0, width: 1512, height: 940), title: "Prices")
        desk.withLock { $0 = [window] }
        answer(Self.mark + "Here.")
        try await ask(app, "Where is Share?")
        try await ask(app, "Keep that there")
        app.drawings.looked(at: [window])
        app.ask("Next tab")
        try await eventually("it was done") { self.hands.performed.count == 1 }
        XCTAssertEqual(marks(app), ["Share"])
        app.ask("Zoom in")
        try await eventually("it was done, too") { self.hands.performed.count == 2 }
        XCTAssertEqual(marks(app), [])
        await app.shutdown()
    }

    /// Claude sometimes still ends with a place in brackets. That is measured in the picture as well.
    func testAnOldTagPointsAtNothingOnceThePageHasMoved() async throws {
        let app = try await wisp(hands)
        for hasMoved in [false, true] {
            (StubAPI.answer, StubAPI.pace) = (Array(repeating: "And so on. ", count: hasMoved ? 16 : 1) + ["It is here. [POINT:800,450:Save:screen1]"], 0.3)
            app.ask("Where is it?")
            try await eventually("it talks") { app.phase == .speaking }
            if hasMoved {
                try await press("Scroll down", in: app)
                XCTAssertNotNil(app.draft, "the tag is still to come")
            }
            try await finish(app)
            XCTAssertEqual(companion.calls, ["fly to Save"], "moved: \(hasMoved)")
        }
        await app.shutdown()
    }

    // MARK: - The memory and the shelf

    func testRememberInTheMiddleIsKeptAndEndsTheAnswer() async throws {
        let app = try await wisp(hands, hearing: "Remember that I use Arc")
        try await talking(app)
        try await hold(app)
        try await finish(app)
        XCTAssertEqual(app.memory.kept.places.map(\.said), ["I use Arc"])
        XCTAssertEqual(heard.all.last, "Okay, you use Arc.")
        XCTAssertEqual(app.diary.book.entries.map(\.ending), [.interrupted])
        await app.shutdown()
    }

    /// Crossed off in the panel while Wisp talks. The key would take back what the person has just written.
    func testUndoThatInTheMiddleIsAboutWhatWasCrossedOff() async throws {
        let app = try await wisp(hands, hearing: "Undo that")
        try await ask(app, "Remember that I use Arc")
        try await talking(app)
        app.toggleMemory(app.memory.kept.places[0])
        XCTAssertTrue(app.memory.kept.isEmpty)
        try await hold(app)
        try await finish(app)
        XCTAssertEqual(app.memory.kept.places.map(\.said), ["I use Arc"])
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    private func press(_ keys: String..., in app: AppState) async throws {
        for words in keys {
            let before = hands.performed.count
            app.ask(words)
            try await eventually("\(words) was done") { self.hands.performed.count == before + 1 }
        }
    }

    /// The fact is a few seconds old, and the key is what came last, whether or not Wisp still says that it has kept the fact.
    func testUndoThatAfterAKeyIsAboutTheKey() async throws {
        let app = try await wisp(hands)
        for isLater in [true, false] {
            app.ask("Remember that I use Arc")
            try await eventually("it says so") { app.phase == .speaking }
            if isLater { try await finish(app) }
            try await press("Press command B", "Undo that", in: app)
            XCTAssertEqual(app.memory.kept.places.count, 1)
            app.cancel()
        }
        await app.shutdown()
    }

    /// The first one is still at it, or just done, when the second one is typed. The answer waits for both, and neither waits for the answer.
    func testTwoCommandsRightAfterEachOtherAreBothDone() async throws {
        let app = try await wisp(hands)
        try await talking(app)
        for turns in 0 ..< 14 {
            let before = hands.performed.count, end = ContinuousClock.now + .seconds(5)
            app.ask("Press command B")
            while hands.performed.count == before, .now < end { await Task.yield() }
            for _ in 0 ..< turns { await Task.yield() }
            app.ask("Next tab")
            try await eventually("both were done, \(turns) turns apart") { self.hands.performed.count == before + 2 }
        }
        try await goesOn(app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        app.cancel()
        await app.shutdown()
    }

    /// In the middle of an answer the key goes back. Once that has written something, this is what came last.
    func testUndoThatAfterAKeyBesideAnAnswer() async throws {
        let app = try await wisp(hands)
        try await talking(app)
        try await press("Press command B", "Undo that", in: app)
        try await goesOn(app)
        app.cancel()
        (StubAPI.answer, StubAPI.pace) = (["First ", "this. "] + Array(repeating: "And this. ", count: 5) + ["\n@board text \"To Anna\"\n", "@text \"Friday works.\"\n", "It says yes."], 0.4)
        app.ask("Write to Anna")
        try await eventually("it talks") { app.phase == .speaking }
        try await press("Press command B", in: app)
        try await finish(app)
        XCTAssertEqual(app.drawings.boards.count, 1)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Undo that", pointer: pointer)))
        XCTAssertEqual(hands.performed.count, 3)
        await app.shutdown()
    }

    /// Nothing that a key takes back. Claude hears that they were wiped, and can mark it again.
    func testUndoThatAfterClearThatIsForClaude() async throws {
        let app = try await wisp(hands)
        answer(Self.ring, "Here it is again.")
        try await ask(app, "Where is Share?")
        app.ask("Clear that")
        XCTAssertEqual(marks(app), [])
        try await ask(app, "Undo that")
        XCTAssertEqual(hands.performed, [])
        XCTAssertTrue(try sent(1).prompt.contains("the person has wiped it"))
        await app.shutdown()
    }

    func testMyBoardsInTheMiddleOpenTheShelfAndEndTheAnswer() async throws {
        let app = try await wisp(hands, hearing: "Show my boards")
        var searches: [String] = []
        app.shelf.onShow = { searches += [$0] }
        try await talking(app, Self.text)
        try await hold(app)
        try await finish(app)
        XCTAssertEqual(searches.count, 1)
        XCTAssertEqual(app.drawings.boards.count, 1, "The text stays open beside it")
        XCTAssertEqual(app.diary.book.entries.map(\.ending), [.interrupted])
        await app.shutdown()
    }

    /// The list has the keyboard, so the key would land in its search field.
    func testTheListGoesBeforeAKeyIsPressedBesideAnAnswer() async throws {
        let app = try await wisp(hands)
        let door = DiaryDoor(state: app, onOpen: { _ in }, onClose: {}, onAsk: {})
        try await talking(app)
        door.open()
        XCTAssertNotNil(door.model)
        try await press("Press command B", in: app)
        XCTAssertNil(door.model)
        try await goesOn(app)
        app.cancel()
        await app.shutdown()
    }

    // MARK: - The panel

    /// A click on the microphone in the panel. The pointer is on the panel then, so nothing is under it.
    func testATalkFromThePanelLetsItGoOnAsWell() async throws {
        let app = try await wisp(hands, hearing: "Scroll down")
        app.isPanelOpen = true
        try await talking(app)
        app.clickMicrophone()
        XCTAssertEqual(app.phase, .listening)
        try await Task.sleep(for: .milliseconds(600))
        app.clickMicrophone()
        try await eventually("it scrolled") { self.hands.performed.count == 1 }
        try await goesOn(app)
        app.clickMicrophone()
        app.dropTalk()
        try await goesOn(app)
        app.cancel()
        await app.shutdown()
    }

    /// Whoever looks something up there while Wisp talks, or thinks, finds it as it was.
    func testMoreStaysOpenWhenTheAnswerGoesOn() async throws {
        let app = try await wisp(hands, hearing: "Scroll down")
        try await talking(app)
        app.isShowingMore = true
        try await hold(app)
        try await eventually("it scrolled") { self.hands.performed.count == 1 }
        try await goesOn(app)
        XCTAssertTrue(app.isShowingMore)
        app.cancel()
        (StubAPI.answer, StubAPI.pace) = (["Later."], 3)
        app.ask("And why?")
        try await eventually("it thinks") { app.draft != nil }
        app.isShowingMore = true
        try await hold(app)
        try await eventually("it scrolled again") { self.hands.performed.count == 2 }
        try await eventually("it waits for Claude again") { app.phase == .thinking && app.paused == nil }
        XCTAssertTrue(app.isShowingMore)
        app.cancel()
        await app.shutdown()
    }

    /// Its answer stands where the settings are.
    func testMoreClosesForAQuestionInTheMiddle() async throws {
        let app = try await wisp(hands, hearing: "Undo that sentence in the letter")
        try await talking(app)
        app.isShowingMore = true
        (StubAPI.answer, StubAPI.pace) = (["Done, it is out."], 0)
        try await hold(app)
        try await eventually("Claude was asked") { StubAPI.questions.count == 2 }
        XCTAssertFalse(app.isShowingMore)
        try await finish(app)
        await app.shutdown()
    }

    // MARK: - What it cost

    /// Its looks and times are in the report and under the answer, as if nobody had said anything.
    func testWhatIsDoneBesideAnAnswerLeavesItsRecordAlone() async throws {
        let app = try await wisp(hands, hearing: "Scroll down")
        try await talking(app)
        let times = try XCTUnwrap(app.record.times)
        try await hold(app)
        try await eventually("it scrolled") { self.hands.performed.count == 1 }
        try await goesOn(app)
        XCTAssertEqual(app.record.times?.start, times.start)
        XCTAssertEqual(app.record.times?.isSpoken, false)
        XCTAssertNil(app.record.times?.reached[.transcript])
        XCTAssertEqual(app.record.looks.count, 1)
        XCTAssertFalse(app.report().text.contains("Claude was not asked."))
        app.cancel()
        XCTAssertEqual(app.record.shown.count, 1)
        await app.shutdown()
    }

    /// The words are only known after the release, so for a moment there are two: the one that waits, and the new one.
    func testAQuestionInTheMiddleHasARecordOfItsOwnAndTheOldOneKeepsItsLine() async throws {
        let app = try await wisp(hands, hearing: "Undo that sentence in the letter", isHeardLate: true)
        try await talking(app)
        (StubAPI.answer, StubAPI.pace) = (["Done, ", "it is out."], 1)
        try await hold(app)
        try await eventually("Claude was asked") { StubAPI.questions.count == 2 }
        XCTAssertTrue(app.lastReply.hasPrefix("First this."), app.lastReply)
        XCTAssertEqual(app.record.shown.count, 1, "What stands in the panel is the old one")
        try await finish(app)
        XCTAssertEqual(app.lastReply, "Done, it is out.")
        let times = try XCTUnwrap(app.record.times)
        XCTAssertTrue(times.isSpoken)
        for step in [Milestone.transcript, .pictures, .asked, .firstText] { XCTAssertNotNil(times.reached[step], "\(step)") }
        XCTAssertGreaterThan(try XCTUnwrap(times.reached[.asked]), try XCTUnwrap(times.reached[.transcript]))
        XCTAssertEqual([app.record.shown.count, app.record.looks.count], [1, 1])
        await app.shutdown()
    }
}
