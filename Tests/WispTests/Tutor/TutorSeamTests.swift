@testable import WispCanvas
import WispCore
import WispVisuals
import XCTest
@testable import Wisp

/// Held hints beside the other things that Wisp knows: the shelf, LaTeX, planes, circles and checks of proofs.
@MainActor
final class TutorSeamTests: TutorTestCase {
    private func ladder(_ text: String? = nil) async throws -> AppState {
        let app = try app()
        StubAPI.answer = pieces(text ?? Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        StubAPI.answer = ["Look at the second line."]
        return app
    }

    private func loop(_ box: CGRect) -> PointerMark { .loop(ScriptedPointer.Leg.around(box).line) }

    // MARK: Which sentence is whose

    func testEverySentenceHasOneTaker() async throws {
        let app = try await ladder()
        for sentence in ["Another hint", "Show me", "Hints first", "Just give me the answers"] {
            XCTAssertNil(ShelfPhrase(sentence), sentence)
            XCTAssertNil(LaTeXWords.wish(in: sentence), sentence)
            XCTAssertFalse(PlayAgain.isAsked(in: sentence), sentence)
        }
        for sentence in ["Show my boards", "Bring back the kernel board", "Copy that as LaTeX", "Play it again", "Show me again", "Once more", "Next gap"] {
            XCTAssertNil(TutorWords.wish(in: sentence), sentence)
        }
        await app.shutdown()
    }

    /// Showing the shelf or copying a board says nothing about the hints.
    func testOtherSentencesForWispKeepTheHints() async throws {
        let app = try await ladder()
        app.ask("Show my boards")
        XCTAssertEqual(app.tutor.rungsLeft, 3)
        try await say(app, "Tutor mode off")
        let spoken = try await say(app, "Another hint")
        XCTAssertEqual(spoken, Self.words[1])
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    // MARK: The shelf

    /// What is held back must not be found on the shelf, and a board that is opened again for more is still the same board.
    func testTheShelfHasOneBoardWithOnlyWhatWasHeard() async throws {
        let app = try await ladder()
        let id = try XCTUnwrap(app.drawings.boards.first).id
        XCTAssertEqual(app.shelf.entries.map(\.id), [id])
        let lines = app.shelf.entries[0].lines.joined(separator: "\n")
        for secret in Self.secrets where secret != "proof" { XCTAssertFalse(lines.contains(secret), "\(secret) in \(lines)") }

        app.drawings.close(id)
        try await say(app, "Another hint")
        XCTAssertEqual(app.drawings.boards.map(\.id), [id])
        XCTAssertEqual(app.shelf.entries.map(\.id), [id], "No second copy")
        XCTAssertTrue(app.shelf.entries[0].lines.joined().contains("linearity decides"))
        XCTAssertFalse(app.shelf.entries[0].lines.joined().contains("both vanish"))

        app.drawings.close(id)
        app.ask("Bring back the kernel board")
        XCTAssertEqual(app.drawings.boards.map(\.id), [id])
        try await say(app, "Another hint")
        XCTAssertEqual(app.drawings.boards.map(\.board.math.lines.count), [3], "It goes on with the one from the shelf")
        XCTAssertEqual(app.shelf.entries.map(\.id), [id])
        await app.shutdown()
    }

    /// The deleted one can still be put back, so it must not be written over.
    func testABoardThatWasDeletedComesBackAsANewOne() async throws {
        let app = try await ladder()
        let id = try XCTUnwrap(app.drawings.boards.first).id
        app.deleteBoard(id)
        XCTAssertEqual(app.shelf.entries, [])
        try await say(app, "Another hint")
        XCTAssertEqual(app.drawings.boards.map(\.board.math.lines.count), [2])
        XCTAssertNotEqual(app.drawings.boards.map(\.id), [id])
        await app.shutdown()
    }

    // MARK: LaTeX

    func testCopyingABoardCopiesOnlyWhatWasHeard() async throws {
        var copied: [String] = []
        let app = try app(clipboard: Clipboard(write: { copied += [$0.string(forType: .string) ?? ""]; return true }))
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        try await say(app, "Copy that as LaTeX")
        XCTAssertEqual(copied.count, 1)
        XCTAssertTrue(copied[0].contains("T(u)"), copied[0])
        for secret in ["linearity", "vanish", "+", "ker"] { XCTAssertFalse(copied[0].contains(secret), copied[0]) }
        let spoken = try await say(app, "Another hint")
        XCTAssertEqual(spoken, Self.words[1])
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// Half a formula would be copied if a part of it was held back.
    func testAQuestionForLaTeXGetsNoHints() async throws {
        let app = try await ladder()
        StubAPI.answer = ["@board math \"LaTeX\"\n@math \"e = f\"\nThere it is."]
        try await ask(app, "Give me the LaTeX for this")
        let last = try XCTUnwrap(request().texts.last)
        XCTAssertFalse(last.contains("Tutor mode is on"), last)
        XCTAssertTrue(last.contains("They heard 1 part of your last answer"), last)
        XCTAssertTrue(last.contains(LaTeXNote.rules), last)
        await app.shutdown()
    }

    // MARK: Planes

    private static let planeRungs = [
        "@board plane \"What it does\"\n@matrix 2 1 1 3\nWhere do the arrows go?\n",
        "@board plane \"What it does\"\n@matrix 2 1 1 3\n@focus eigen\nTwo lines stay.\n",
        "@matrix 2 1 1 3\nWatch it once more.\n", "@vector 1 2 \"v\"\nFollow this one.\n",
    ]

    func testARungGoesOnWithAPlane() async throws {
        let app = try await ladder(Self.planeRungs.joined(separator: "@hold\n"))
        let first = try XCTUnwrap(app.drawings.boards.first)
        try await say(app, "Another hint")
        let second = try XCTUnwrap(app.drawings.boards.first)
        XCTAssertEqual(second.id, first.id)
        XCTAssertEqual(second.board.math.focusedID, "eigen")
        XCTAssertEqual(second.laidOut.plays, 0, "Naming it again plays nothing")
        try await say(app, "Another hint")
        let third = try XCTUnwrap(app.drawings.boards.first)
        XCTAssertEqual(third.laidOut.plays, 1, "The matrix alone moves it once more")
        try await say(app, "Show me")
        let last = try XCTUnwrap(app.drawings.boards.first)
        XCTAssertEqual(last.board.math.plane.vectors.map(\.label), ["v"])
        XCTAssertEqual([first, second, third, last].map(\.frame), Array(repeating: first.frame, count: 4))
        XCTAssertEqual(app.drawings.boards.count, 1)
        app.ask("Play it again")
        XCTAssertEqual(app.drawings.boards.first?.laidOut.plays, 2, "The plane was shown last")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// A plane with the title of the lines is another drawing.
    func testAPlaneIsNotLinesUnderTheSameTitle() async throws {
        let app = try await ladder("@board math \"A\"\n@math \"\\det A = 5\"\nWhat does that mean?\n@hold\n@board plane \"A\"\n@matrix 2 1 1 3\nSee.\n")
        try await say(app, "Show me")
        XCTAssertNotNil(app.drawings.boards.last?.laidOut.replayed)
        await app.shutdown()
    }

    /// After a hint that only talks, "again" is not about the plane from before.
    func testAHintEndsWhatAgainMeans() async throws {
        let app = try await ladder(Self.planeRungs[0] + "@hold\nThink of the columns.\n@hold\nThat is all.\n")
        XCTAssertNotNil(app.drawings.shownMotion)
        try await say(app, "Another hint")
        XCTAssertNil(app.drawings.shownMotion)
        await app.shutdown()
    }

    // MARK: Circles

    /// "I'm stuck" with something circled is about that. Claude sees it, and knows how much was heard.
    func testACircleOnTheScreenIsNotTheLastHint() async throws {
        let app = try await ladder()
        for sentence in ["I'm stuck", "Another hint", "Show me"] {
            XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence, isAboutScreen: true)), sentence)
        }
        XCTAssertEqual(app.tutor.rungsLeft, 3)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Just give me the answers", isAboutScreen: true)), "To this exercise")
        XCTAssertFalse(app.isTutoring)
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        let step = Traced([loop(CGRect(x: 1200, y: 100, width: 160, height: 60))], on: [])
        let prompt = app.prompt(for: "I'm stuck", board: "The open board", marked: step, on: TwoDisplays.pictures())
        let parts = prompt.components(separatedBy: "\n\n")
        XCTAssertEqual(parts.count, 5)
        XCTAssertTrue(parts[1].hasPrefix("While asking, the person marked"), parts[1])
        XCTAssertTrue(parts[2].hasPrefix("What you marked last."), parts[2])
        XCTAssertTrue(parts[3].hasPrefix("Tutor mode is on.") && parts[3].contains("They heard 1 part"), parts[3])
        XCTAssertEqual(parts[4], "I'm stuck")
        await app.shutdown()
    }

    // MARK: Checks of proofs

    /// A check names one gap and stops by itself. Parts to hold back would contradict that.
    func testACheckOfAProofGetsNoHints() async throws {
        let app = try await ladder()
        StubAPI.answer = ["You show it.\n@underline 100 100 200 \"gap\"\nZero is left out."]
        try await ask(app, "Check my proof")
        let last = try XCTUnwrap(request().texts.last)
        XCTAssertFalse(last.contains("Tutor mode is on"), last)
        XCTAssertTrue(last.contains("Check the person's proof"), last)
        let order = ["The board that is open now", "They heard 1 part of your last answer", "Check the person's proof", "Check my proof"]
        let places = try order.map { try XCTUnwrap(last.range(of: $0, options: $0 == "Check my proof" ? .backwards : []), $0).lowerBound }
        XCTAssertEqual(places, places.sorted())
        XCTAssertTrue(app.drawings.hasLastingMarks)

        // "Another hint" is about the gap now, and there is nothing held back.
        try await ask(app, "Another hint")
        XCTAssertTrue(try XCTUnwrap(request().texts.last).contains("Give one hint in one or two sentences"))
        await app.shutdown()
    }

    /// The check came to nothing, so its hints are the last thing that was told. They are no gaps that Claude has named.
    func testAHeldHintIsNoAnswerToACheck() async throws {
        let app = try await ladder()
        (StubAPI.answer, StubAPI.stop) = ([], nil)
        app.ask("Check my proof")
        try await eventually("it failed", within: 15) { if case .failed = app.phase { true } else { false } }
        let spoken = try await say(app, "Another hint")
        XCTAssertEqual(spoken, Self.words[1])
        StubAPI.reset()
        try await ask(app, "Next gap")
        let last = try XCTUnwrap(request().texts.last)
        XCTAssertTrue(last.contains("Then find the first step that does not follow"), last)
        XCTAssertFalse(last.contains(ProofNote.namedHeading), last)
        await app.shutdown()
    }

    // MARK: What a board looks like later

    /// The reasons stand further to the right on a board that hints go on with. A question with the mode off must not move them, and
    /// one with the mode on must not move those of an older board.
    func testReasonsStayWhereTheyAreWhateverTheModeIs() async throws {
        for isTutoring in [true, false] {
            let app = try app(isTutoring: isTutoring)
            StubAPI.answer = ["@board math \"The kernel\"\n@math \"T(u) = 0\" \"$u$ is in it\"\nSo."]
            try await ask(app, "What is the kernel?")
            let first = try XCTUnwrap(app.drawings.boards.first)
            app.defaults.set(!isTutoring, forKey: Switch.hintsFirst.rawValue)
            StubAPI.answer = ["@math \"= 0\" \"so\"\nAnd that."]
            try await ask(app, "Add a line to the kernel board")
            let second = try XCTUnwrap(app.drawings.boards.first)
            XCTAssertEqual(second.board.math.lines.count, 2)
            XCTAssertEqual(try notes(second)[0], try notes(first)[0], accuracy: 0.5, "tutoring at first: \(isTutoring)")
            app.defaults.removeObject(forKey: Switch.hintsFirst.rawValue)
            await app.shutdown()
        }
    }

    private func notes(_ open: OpenBoard) throws -> [CGFloat] {
        guard case let .sheet(.lines(lines)) = open.laidOut else { throw XCTSkip("No lines") }
        return lines.rows.compactMap(\.note?.frame.minX)
    }
}

private extension LaidOutVisual {
    var plays: Int? { if case let .sheet(.plane(plane)) = self { plane.plays } else { nil } }
}
