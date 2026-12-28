import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// While the companion is hidden, Wisp can be heard, so nothing stands there. Without the sound, answers are written as ever.
@MainActor
final class HiddenCaptionTests: TogetherTestCase {
    private static let opening = "It is open until nine."

    private func shown(_ app: AppState) -> String? { app.speaker.paper.slip?.text.words }

    /// Returns while Wisp says the first sentence.
    private func talking(_ app: AppState, _ words: String = opening) async throws {
        let count = heard.all.count
        StubAPI.script([[words]])
        app.ask("When does it close?")
        try await eventually("it talks") { self.heard.all.count > count }
    }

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
        drawings.onDraw = { [unowned drawings] in hadFrame += [drawings.outline != nil] }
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
