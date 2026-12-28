import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// While the companion is hidden, Wisp can be heard, so nothing stands there. Without the sound, answers are written as ever.
@MainActor
final class HiddenCaptionTests: TogetherTestCase {
    private nonisolated static let opening = "It is open until nine."

    private func shown(_ app: AppState) -> String? { app.speaker.paper.slip?.text.words }

    /// Returns while Wisp says the first sentence.
    private func talking(_ app: AppState, _ words: String = opening) async throws {
        let count = heard.all.count
        StubAPI.script([[words]])
        app.ask("When does it close?")
        try await eventually("it talks") { self.heard.all.count > count }
    }

    func testAHiddenWispHasNone() async throws {
        voice = patient(0.3)
        let app = try await wisp()
        app.isHidden = true
        answer("It is open until nine. On Sundays only until six.", "It is closed.")
        try await ask(app, "When does it close?")
        XCTAssertEqual(heard.all, [Self.opening, "On Sundays only until six."])
        XCTAssertEqual(captioned + written, [])
        app.isHidden = false
        try await ask(app, "And on Mondays?")
        XCTAssertEqual(captioned, ["It is closed."])
        await app.shutdown()
    }

    func testHiddenInTheMiddleTheyGoAtOnceAndComeBackWithTheEmber() async throws {
        voice = patient(6)
        let app = try await wisp()
        try await talking(app)
        try await eventually("it stands there") { self.shown(app) == Self.opening }
        app.showCompanion(false)
        XCTAssertNil(shown(app), "at once, or it would stand there without the ember")
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertNil(shown(app))
        XCTAssertTrue(app.speaker.isSpeaking)
        app.showCompanion()
        try await eventually("Wisp still talks") { self.shown(app) == Self.opening }
        app.cancel()
        await app.shutdown()
    }

    /// The last ones stay a moment longer than the voice.
    func testTheLastWordsGoWithTheEmber() async throws {
        voice = patient(0.2)
        let app = try await wisp()
        try await talking(app)
        try await finish(app)
        XCTAssertEqual(shown(app), Self.opening)
        app.showCompanion(false)
        XCTAssertNil(shown(app))
        await app.shutdown()
    }

    func testTheSentencesThatHideItAndBringItBack() async throws {
        voice = patient(0.3)
        let app = try await wisp()
        try await askWisp(app, "Hide yourself")
        XCTAssertEqual(captioned, [])
        try await askWisp(app, "Come back")
        XCTAssertEqual(captioned, ["Here I am."])
        XCTAssertEqual(heard.all.count, 2)
        await app.shutdown()
    }

    func testWithoutTheSoundItIsStillWritten() async throws {
        isMuted.withLock { $0 = true }
        let app = try await wisp()
        app.isHidden = true
        answer(Self.opening)
        try await ask(app, "When does it close?")
        XCTAssertEqual(written, [Self.opening])
        XCTAssertEqual(captioned, [])
        await app.shutdown()
    }

    /// No slip stands there that could be read on, so all of the sentence that nobody has heard to its end is written.
    func testMutedInTheMiddleTheRestIsWritten() async throws {
        voice = patient(60)
        let app = try await wisp()
        app.isHidden = true
        try await talking(app)
        XCTAssertEqual(written, [])
        isMuted.withLock { $0 = true }
        try await eventually("it is written") { self.written == [Self.opening] }
        XCTAssertEqual(captioned, [])
        app.cancel()
        await app.shutdown()
    }

    /// Nothing else would tell why none come.
    func testCaptionsOnSaysThatTheyWaitForTheEmber() async throws {
        let app = try await wisp()
        app.isHidden = true
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Captions off")), .says("Okay, no captions."))
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Captions on")), .says("Okay, captions once I'm back."))
        XCTAssertTrue(Switch.captions.isOn(in: app.defaults))
        app.isHidden = false
        app.defaults.set(false, forKey: Switch.captions.rawValue)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Captions on")), .says("Okay, captions are on."))
        await app.shutdown()
    }

    // MARK: - What was shown while it was away

    /// Hidden, a board that is open already gets a frame for a while. It may still be there when the ember is back.
    func testTheFrameAroundABoardComesFirst() async throws {
        let clock = ManualClock()
        voice = patient(8)
        let app = try await wisp()
        app.drawings.clock = clock
        answer(Self.text)
        app.ask("Write to Anna")
        try await eventually("the board is there") { app.drawings.boards.count == 1 }
        try await talking(app)
        app.isHidden = true
        XCTAssertTrue(app.reopen(try XCTUnwrap(app.shelf.entries.first)))
        XCTAssertNotNil(app.drawings.outline)
        app.isHidden = false
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertNil(shown(app), "The frame is still there")
        XCTAssertTrue(app.speaker.isSpeaking)
        clock.advance(by: .seconds(5))
        try await eventually("the words are there") { self.shown(app) == Self.opening }
        XCTAssertNil(app.drawings.outline)
        app.cancel()
        await app.shutdown()
    }

    func testWhateverStandsThereGivesWayToTheFrame() throws {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: Self.text) + drawings.finish()
        _ = drawings.begin(question: "And then?", on: TwoDisplays.pictures(), isDrawing: true)
        var hadFrame: [Bool] = []
        drawings.willShow = { [unowned drawings] in hadFrame += [drawings.outline != nil] }
        XCTAssertFalse(drawings.isShowing)
        drawings.pointOut(try XCTUnwrap(drawings.boards.first), "Here it is")
        XCTAssertEqual(hadFrame, [false], "right before it is there")
        XCTAssertTrue(drawings.isShowing)
        drawings.stop()
        XCTAssertFalse(drawings.isShowing)
    }

    /// What the ember would fly to is marked, and nobody points at anything once it is back.
    func testAMarkInPlaceOfTheEmberCountsAndTheEmberThatWentDoesNot() async throws {
        voice = patient(8)
        let app = try await wisp()
        app.isHidden = true
        try await talking(app, "@point 800 450 \"Save\"\nIt is up here.")
        XCTAssertTrue(app.drawings.isShowing)
        app.isHidden = false
        XCTAssertTrue(app.drawings.isShowing, "The mark is still there")
        app.cancel()
        try await talking(app, "@point 800 450 \"Save\"\nIt is up here.")
        XCTAssertTrue(app.drawings.isShowing)
        XCTAssertEqual(captioned, [])
        app.isHidden = true
        app.isHidden = false
        try await eventually("the ember is beside the pointer, and Wisp still talks") { self.shown(app) == "It is up here." }
        app.cancel()
        await app.shutdown()
    }
}
