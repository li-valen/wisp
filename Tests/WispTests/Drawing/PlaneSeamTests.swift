import WispCanvas
import WispCore
import WispVisuals
import XCTest
@testable import Wisp

/// A plane beside the other things that Wisp does by itself: the shelf, LaTeX, and what "again" means after them.
@MainActor
final class PlaneSeamTests: LaTeXTestCase {
    private func plane(on app: AppState) throws -> LaidOutVisual { try XCTUnwrap(app.drawings.boards.first { $0.laidOut.replayed != nil }).laidOut }

    func testItIsPlayedAgainWithoutAWordToClaude() async throws {
        let app = try app()
        open(ShelfFixture.plane, on: app)
        let first = try plane(on: app)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Play it again")), .done)
        XCTAssertEqual(try plane(on: app), first.replayed, "Once, and not twice")
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Play it again with a 3 in the corner")))
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    /// A plane that comes back moves once, and it is what was shown last. So is one that the ember only had to point at.
    func testAPlaneFromTheShelfIsWhatAgainMeans() async throws {
        let app = try app()
        open(ShelfFixture.plane, on: app)
        app.drawings.close(app.drawings.boards[0].id)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Again")), "Nothing to play")
        for sentence in ["Bring back the shear board", "Bring back the plane"] {
            app.ask(sentence)
            let shown = try plane(on: app)
            app.ask("Play it again")
            XCTAssertEqual(try plane(on: app), shown.replayed, sentence)
        }
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    /// A shear and a rotation side by side. The rotation was shown last.
    func testThePlaneThatIsPointedAtOrCircledIsPlayed() async throws {
        let app = try app()
        open(ShelfFixture.plane, on: app)
        open("@board plane \"A turn\"\n@matrix 0 -1 1 0", on: app)
        let (shear, turn) = (app.drawings.boards[0], app.drawings.boards[1])
        XCTAssertEqual(app.drawings.shownMotion, turn.id)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Play that again", board: shear)), .done)
        XCTAssertEqual(app.drawings.boards.map(\.laidOut), [shear.laidOut.replayed, turn.laidOut])
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Again")), .done)
        XCTAssertEqual(app.drawings.boards[0].laidOut, shear.laidOut.replayed?.replayed, "That one is meant from then on")
        app.drawings.playAgain(turn.id)  // a click on its paper
        XCTAssertEqual(app.drawings.shownMotion, turn.id)
        // After a question that Wisp only answered with words, the pointer still says which one.
        app.drawings.lookAway()
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Play it again")))
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Play it again", board: turn)), .done)
        await app.shutdown()
    }

    func testSomethingCircledOnTheScreenIsNotThePlane() async throws {
        let app = try app()
        open(ShelfFixture.plane, on: app)
        let before = app.drawings.boards
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Show me that again", isAboutScreen: true)))
        XCTAssertEqual(app.drawings.boards, before)
        await app.shutdown()
    }

    /// The motion is over before anybody looks, so it is offered again.
    func testAPlaneHasAButtonToPlayItAgain() throws {
        let app = try app()
        for stream in [ShelfFixture.plane, Self.derivation, Self.flow] { open(stream, on: app) }
        let widths = app.drawings.boards.map { open in
            BoardCard(laidOut: open.laidOut, paper: open.paper, isPinned: false, hasLaTeX: open.board.latexKind != nil).buttonsWidth
        }
        let step = BoardButtons.button.width + BoardButtons.gap
        XCTAssertEqual(widths, [widths[2] + step, widths[2] + step, widths[2]])
        XCTAssertGreaterThanOrEqual(BoardCard.size(for: .zero).width, widths[0], "There is room for it on a small sheet")
    }

    func testAgainIsAQuestionAfterAnythingElseThatWispDid() async throws {
        let app = try app()
        app.shelf.onShow = { _ in }
        open(Self.derivation, on: app)
        app.drawings.togglePin(app.drawings.boards[0].id)
        for sentence in ["Show my boards", "Copy the proof as LaTeX", "Bring back the kernel board"] {
            open("@clear\n" + ShelfFixture.plane, on: app)
            XCTAssertNotNil(app.drawings.shownMotion, sentence)
            app.ask(sentence)
            try await eventually("\(sentence): done") { app.phase == .idle && app.drawings.shownMotion == nil }
            XCTAssertNil(app.ownAnswer(to: Sentence(text: "Again")), sentence)
        }
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testItSaysThatItHasNoLaTeX() async throws {
        let app = try app()
        open(ShelfFixture.plane, on: app)
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(heard.all, ["A moving plane has no LaTeX form. Ask for the matrix on a board of its own first."])
        XCTAssertEqual(pasted, Self.before)
        // With math beside it, that is meant.
        open(Self.derivation, on: app)
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(pasted, Self.copied)
        await app.shutdown()
    }

    /// A line for a plane that cannot be read is lost like one of a proof.
    func testALostLineIsCounted() throws {
        let app = try app()
        open("@board plane \"P\"\n@vector 1 two \"v\"\n@matrix 1 1 0 1\n@matrix 1 1 0\n", on: app)
        XCTAssertEqual(app.drawings.boards.map(\.lostLines), [2])
    }
}
