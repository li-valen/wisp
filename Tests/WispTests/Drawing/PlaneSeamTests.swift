import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// A plane beside the other things that Wisp does by itself: the shelf, LaTeX, and what "again" means after them.
@MainActor
final class PlaneSeamTests: LaTeXTestCase {
    private func plane(on app: AppState) throws -> LaidOutSheet { try XCTUnwrap(app.drawings.boards.first { $0.laidOut.replayed != nil }).laidOut }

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

    func testAgainIsAQuestionAfterAnythingElseThatWispDid() async throws {
        let app = try app()
        app.shelf.onShow = { _ in }
        open(Self.derivation, on: app)
        app.drawings.togglePin(app.drawings.boards[0].id)
        for sentence in ["Show my boards", "Copy the proof as LaTeX", "Bring back the kernel board"] {
            open("@clear\n" + ShelfFixture.plane, on: app)
            XCTAssertNotNil(app.drawings.shownPlane, sentence)
            app.ask(sentence)
            try await eventually("\(sentence): done") { app.phase == .idle && app.drawings.shownPlane == nil }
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
