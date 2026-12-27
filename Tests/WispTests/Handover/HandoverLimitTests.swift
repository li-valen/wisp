import WispCore
import XCTest
@testable import Wisp

/// What is never offered, and what becomes of an offer when the window has gone or the time is over.
@MainActor
final class HandoverLimitTests: HandoverTestCase {
    private static let point = "@point 640 312 \"Share\"\nUp here.\n"

    // MARK: Never offered

    /// A check of a proof, LaTeX, more of a hint, and a question about a board that was circled.
    func testAnAnswerThatDoesNotCountIsNeitherOfferedNorHandedOver() {
        for text in [Self.twoSteps, Self.point] {
            answer(Self.howTo, text, counts: false)
            XCTAssertNil(handover.slip)
            XCTAssertNil(handover.takes("Do it for me"))
        }
    }

    func testHelpThatIsHeldBackIsNeitherOfferedNorHandedOver() {
        begin("How do I print this proof?")
        _ = drawings.words(in: Self.point)
        XCTAssertEqual(handover.offer, .coming)
        handover.holdsBack()
        XCTAssertEqual(handover.offer, .none)
        _ = drawings.finish()
        handover.answered("Up here.")
        drawings.voiceEnded()
        XCTAssertNil(handover.slip)
        XCTAssertNil(handover.takes("Do it for me"))
    }

    /// Boards and planes explain, and there is nothing on them to click. What was marked on the screen besides can still be handed over in words.
    func testAnAnswerWithABoardGetsNoSlip() {
        let boards = ["@board flow \"Export\"\n@node a \"Open the menu\"\n", "@board plane \"Shear\"\n@matrix 1 1 0 1\n"]
        for text in boards.flatMap({ [$0 + Self.point, Self.point + $0] }) {
            answer(Self.howTo, text)
            XCTAssertEqual(drawings.boards.count, 1, text)
            XCTAssertNil(handover.slip, text)
            XCTAssertEqual(handover.takes("Do it for me"), .all, text)
            drawings.forget()
        }
        answer(Self.howTo, Self.point)
        XCTAssertNotNil(handover.slip)
    }

    /// A board from before is no part of the answer.
    func testAnOpenBoardDoesNotStandInTheWayOfTheSlip() throws {
        answer("What happens at a login?", "@board flow \"Login\"\n@node a \"Sign in\"\nThis.\n")
        answer(Self.howTo, Self.point)
        let (slip, board) = (try XCTUnwrap(handover.slip), try XCTUnwrap(drawings.boards.first))
        XCTAssertFalse(slip.intersects(board.frame))
    }

    /// The slip is a window of Wisp's like any other, so a board from the shelf goes beside it.
    func testABoardThatOpensLeavesTheSlipInView() throws {
        answer("What happens at a login?", "@board flow \"Login\"\n@node a \"Sign in\"\nThis.\n")
        let board = try XCTUnwrap(drawings.boards.first)
        let usual = board.frame
        drawings.close(board.id)
        // The companion points right where the board opened.
        let x = Int(usual.midX * 1600 / 1512), y = Int((982 - usual.midY) * 1039 / 982)
        answer(Self.howTo, "@point \(x) \(y) \"Share\"\nHere.\n")
        let slip = try XCTUnwrap(handover.slip)
        XCTAssertTrue(slip.intersects(usual))
        XCTAssertTrue(drawings.open(board.board, id: board.id, isPinned: false))
        XCTAssertFalse(try XCTUnwrap(drawings.boards.first).frame.intersects(slip))
        XCTAssertEqual(handover.slip, slip)
    }

    // MARK: The window has gone

    func testTheSlipStaysForItsOwnAppAndGoesWithAnother() {
        answer(Self.howTo, Self.point)
        drawings.appActivated(100)
        XCTAssertNotNil(handover.slip)
        drawings.appActivated(200)
        XCTAssertNil(handover.slip)
        XCTAssertNotNil(handover.takes("Do it for me"), "The words still work")
    }

    /// They closed it or went elsewhere while Wisp was still talking, also without a click.
    func testThereIsNoSlipWhenItsWindowHasGoneByTheEndOfTheVoice() {
        for left in [WorkPlace(app: "Preview", process: 100, window: 8), WorkPlace(app: "Preview", process: 100), WorkPlace(app: "Mail", process: 200, window: 9)] {
            place = WorkPlace(app: "Preview", process: 100, window: 7)
            begin(Self.howTo)
            _ = drawings.words(in: Self.point) + drawings.finish()
            handover.answered("Up here.")
            place = left
            drawings.voiceEnded()
            XCTAssertNil(handover.slip, "\(left)")
        }
    }

    func testClaudeHearsThatTheWindowIsAnotherOne() throws {
        answer(Self.howTo, Self.twoSteps)
        XCTAssertFalse(try XCTUnwrap(handover.note(for: "Do it for me")).contains("Another window is in front"))
        place.window = 8
        let note = try XCTUnwrap(handover.note(for: "Do it for me"))
        XCTAssertTrue(note.contains("Another window is in front now than then"), note)
        for place in ["640", "312", "655", "488"] { XCTAssertFalse(note.contains(place), note) }
    }

    /// Wisp's own panel may have been in front, or macOS did not say.
    func testWhatIsNotKnownIsNoOtherWindow() {
        let here = WorkPlace(app: "Preview", process: 100, window: 7)
        XCTAssertFalse(here.hasLeft(WorkPlace()))
        XCTAssertFalse(here.hasLeft(here))
        XCTAssertFalse(WorkPlace().hasLeft(WorkPlace(app: "Preview", process: 100)))
        XCTAssertTrue(here.hasLeft(WorkPlace(app: "Mail", process: 200)))
        XCTAssertTrue(WorkPlace().hasLeft(here), "No window is left at all")
    }

    // MARK: The time is over

    /// The Mac was asleep, for example. The click still asks, but nothing of what was shown goes along.
    func testAClickOnAnOldSlipHandsOverNothingOld() {
        answer(Self.howTo, Self.twoSteps)
        now += .seconds(180)
        var asked: [String] = []
        handover.onAccept = { [handover] in
            XCTAssertNil(handover.note(for: $0))
            asked += [$0]
        }
        handover.accept()
        XCTAssertEqual(asked, ["Do it for me"])
        XCTAssertNil(handover.slip)
    }

    // MARK: Asking uses nothing up

    /// The head start asks for every pause, and most of these questions never go out.
    func testLookingUpTheNoteChangesNothing() {
        answer(Self.howTo, Self.twoSteps)
        let notes = (0..<5).map { _ in handover.note(for: "Do it for me") }
        XCTAssertNotNil(notes[0])
        XCTAssertEqual(Set(notes).count, 1)
        XCTAssertNil(handover.note(for: "Who won the match?"))
        XCTAssertNotNil(handover.slip)
        XCTAssertEqual(begin("Do it for me"), notes[0])
    }

    /// "Do this for me" with a circle around something else, for example.
    func testAQuestionThatWentWithoutTheNoteIsNoHandover() {
        answer(Self.howTo, Self.twoSteps)
        handover.begin("Do this for me", isHandover: false)
        handover.replyEnded()
        XCTAssertFalse(handover.isOnlyClaim)
        XCTAssertNil(handover.ending(after: "Fine."))
        XCTAssertNil(handover.takes("Do it for me"), "It was a question of its own")
    }
}
