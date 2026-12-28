import WispCanvas
import WispVisuals
import XCTest
@testable import Wisp
@testable import WispPlayer

/// Boards that move, on the cards that somebody would see. Nothing here gives a player its card by hand: that is what is tested.
@MainActor
final class BoardWindowTests: XCTestCase {
    private func desk() -> Drawings {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.motion.setting = { .automatic }
        drawings.motion.reducesMotion = { false }
        return drawings
    }

    private func answered(_ text: String, on drawings: Drawings) throws -> OpenBoard {
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: text) + drawings.finish()
        drawings.voiceEnded()
        return try XCTUnwrap(drawings.boards.last)
    }

    func testItMovesInAnAnswer() async throws {
        let drawings = desk(), windows = UnseenWindows(drawings)
        let board = try answered(StageBoardTests.slope, on: drawings)
        XCTAssertNotNil(windows.card(board.id)?.player)
        let moves = try await windows.waits(3) { drawings.motion.isOpen }
        XCTAssertTrue(moves)
        drawings.motion.quiet()
        windows.close()
    }

    /// It plays once by itself, and again when somebody asks. Nothing but its own arrival tells the window about it.
    func testItMovesWhenItComesBackFromTheShelf() async throws {
        let board = try answered(StageBoardTests.slope, on: desk())
        let drawings = desk(), windows = UnseenWindows(drawings)
        XCTAssertTrue(drawings.open(board.board, id: board.id, isPinned: false))
        drawings.look(at: board.id)
        XCTAssertNotNil(windows.card(board.id)?.player)
        let byItself = try await windows.waits(3) { drawings.motion.isOpen }
        XCTAssertTrue(byItself)
        drawings.motion.quiet()
        drawings.playAgain(board.id)
        let whenAsked = try await windows.waits(1) { drawings.motion.isOpen }
        XCTAssertTrue(whenAsked)
        drawings.motion.quiet()
        windows.close()
    }

    /// Closed in the middle of an answer that is then taken back.
    func testItCanMoveAfterAnAnswerWasTakenBack() async throws {
        let drawings = desk(), windows = UnseenWindows(drawings)
        let board = try answered(StageBoardTests.slope, on: drawings)
        _ = drawings.begin(question: "And now?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@clear\nSorry.\n")
        XCTAssertEqual(drawings.boards.count, 0)
        drawings.withdraw()
        XCTAssertEqual(drawings.boards.map(\.id), [board.id])
        XCTAssertNotNil(windows.card(board.id)?.player)
        _ = try await windows.waits(0.2) { false }
        drawings.playAgain(board.id)
        let moves = try await windows.waits(1) { drawings.motion.isOpen }
        XCTAssertTrue(moves)
        drawings.motion.quiet()
        windows.close()
    }

    /// The setting in the panel is about cards that are open already.
    func testOpenCardsLearnOfTheSetting() throws {
        let drawings = desk(), windows = UnseenWindows(drawings), board = try answered(StageBoardTests.slope, on: drawings)
        var setting = MotionSetting.automatic
        drawings.motion.setting = { setting }
        XCTAssertEqual(windows.card(board.id)?.canPlay, true)
        setting = .never
        drawings.motionChanged()
        XCTAssertEqual(windows.card(board.id)?.canPlay, false)
        windows.close()
    }

    // MARK: - Escape

    /// Escape closes the old board while Wisp thinks. The next one still moves with its words and not before.
    func testEscapeWhileWispThinksTakesNothingFromTheNextBoard() async throws {
        let drawings = desk(), windows = UnseenWindows(drawings)
        _ = try answered("@board flow \"Old\"\n@node a \"One\"\nSo.\n", on: drawings)
        var voice = 0
        drawings.voice = { voice }
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.escape(over: nil, after: SilencingEsc())
        XCTAssertEqual(drawings.boards.count, 0)
        _ = drawings.words(in: StageBoardTests.slope) + drawings.finish()
        drawings.voiceMoved()
        let moves = try await windows.waits(1) { drawings.motion.isOpen }
        XCTAssertFalse(moves, "nobody has said a word yet")
        voice = 10_000
        drawings.voiceMoved()
        let movesThen = try await windows.waits(2) { drawings.motion.isOpen }
        XCTAssertTrue(movesThen)
        drawings.motion.quiet()
        windows.close()
    }

    /// The same press still ends what moves, and it does not begin again by itself.
    func testEscapeEndsWhatMovesWhileTheNextAnswerIsThoughtAbout() async throws {
        let drawings = desk(), windows = UnseenWindows(drawings), board = try answered(StageBoardTests.slope, on: drawings)
        _ = try await windows.waits(3) { drawings.motion.isOpen }
        _ = drawings.begin(question: "And?", on: TwoDisplays.pictures(), isDrawing: true)
        XCTAssertTrue(drawings.motion.isOpen)
        _ = drawings.escape(over: nil, after: SilencingEsc())
        XCTAssertFalse(drawings.motion.isOpen)
        XCTAssertEqual(drawings.boards.map(\.id), [board.id], "one press does one thing")
        XCTAssertTrue(drawings.motion.isAnswering)
        windows.close()
    }

    // MARK: - Four connections that nothing else notices

    /// After "pause" the pointer must hold a play no longer than ever.
    func testNothingIsHeldAfterAnAnswerWasStopped() throws {
        let drawings = desk()
        drawings.voice = { 0 }
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: StageBoardTests.slope)
        drawings.pause()
        XCTAssertTrue(drawings.motion.isHeld)
        drawings.stop()
        XCTAssertFalse(drawings.motion.isHeld)
    }

    /// Where an enlarged part goes is only known once it was worked out, and a board may be there already.
    func testABoardMakesWayForANoteThatWasWorkedOut() async throws {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: -9000, y: -9000) })
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@board flow \"Beside\"\n@node a \"One\"\nSo.\n")
        let board = try XCTUnwrap(drawings.boards.first)
        let place = drawings.screens[0].inPicture(board.sheet)
        // The area is clear of the board, and only its brace and label are not.
        _ = drawings.words(in: "@bracket \(Int(place.minX - 130)) \(Int(place.minY + 40)) 70 200 \"these belong together\"\nLook.\n")
        let before = drawings.boards[0].frame
        XCTAssertEqual(before, board.frame)
        for _ in 0 ..< 400 where drawings.screens[0].notes.values.contains(where: { $0.sheet == nil }) { try await Task.sleep(for: .milliseconds(5)) }
        let zones = drawings.screens[0].markedAreas
        XCTAssertFalse(zones.contains { $0.intersects(drawings.boards[0].frame) }, "\(before) and then \(drawings.boards[0].frame), marks \(zones)")
    }

    /// Kept marks need no picture any more, and one takes some 15 MB.
    func testKeptMarksLetGoOfThePictures() throws {
        let drawings = desk()
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@circle 100 100 80 40 \"Share\"\nHere.\n") + drawings.finish()
        let texture = ScreenTexture(try XCTUnwrap(CGContext(
            data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage()), size: CGSize(width: 64, height: 64))
        drawings.screens = drawings.screens.map { $0.with(texture: texture) }
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertTrue(drawings.screens.allSatisfy { $0.texture == nil })
    }
}
