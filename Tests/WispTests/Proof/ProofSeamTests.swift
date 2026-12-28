import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// A check of a proof beside the other things that Wisp knows: circles, boards, and sentences it answers by itself.
@MainActor
final class ProofSeamTests: ProofTestCase {
    private func loop(_ box: CGRect) -> PointerMark { .loop(ScriptedPointer.Leg.around(box).line) }

    /// Asks with something circled, and waits until the question is on its way.
    private func send(_ app: AppState, _ question: String, marked: Traced) async throws -> Sent {
        let before = StubAPI.questions.count
        let screens = try await app.camera.capture()
        let answer = Task { try await app.respond(to: question, on: screens, marked: marked) }
        try await eventually("it was sent", within: 15) { StubAPI.questions.count > before }
        let sent = try sent()
        try await answer.value
        return sent
    }

    /// The place of a circle has to be in the pixels of the picture that is really sent, which is the sharp one.
    func testACircledStepIsMeasuredInTheSharpPicture() async throws {
        let app = try app()
        let step = CGRect(x: 378, y: 400, width: 756, height: 60)  // the middle half of the laptop
        let sent = try await send(app, "Check my proof, is this step right?", marked: Traced([loop(step)], on: []))
        let sharp = Self.sharp(Self.laptop)
        XCTAssertEqual(try sent.pictures.map(Self.size).first, sharp)
        let parts = sent.prompt.components(separatedBy: "\n\n")
        XCTAssertTrue(parts[0].hasPrefix("While asking, the person marked"), parts[0])
        let place = try XCTUnwrap(parts[0].components(separatedBy: "\n").first { $0.hasPrefix("1. ") })
        let numbers = place.dropFirst(3).split(separator: " ").prefix(4).compactMap { Double($0) }
        XCTAssertEqual(numbers.count, 4, place)
        XCTAssertEqual(numbers[0], Double(sharp.width) / 4, accuracy: 25, place)
        XCTAssertEqual(numbers[2], Double(sharp.width) / 2, accuracy: 50, place)
        XCTAssertTrue(parts[1].hasPrefix("Check the person's proof"), parts[1])
        XCTAssertTrue(sent.prompt.hasSuffix("\n\nCheck my proof, is this step right?"))
        await app.shutdown()
    }

    /// A board is Wisp's own. No picture shows it, and the text that is selected in the app in front has nothing to do with it.
    func testACircledBoardIsNoProofOfThePerson() async throws {
        selection = { SelectedText("Dear Sam,") }
        let app = try app()
        _ = app.drawings.begin(question: "", on: TwoDisplays.pictures(), isDrawing: true)
        _ = app.drawings.words(in: "@board math \"The kernel\"\n@math \"T(0) = 0\"\n") + app.drawings.finish()
        app.drawings.tellTheRest()  // all of it was heard
        let board = try XCTUnwrap(app.drawings.boards.first)
        let traced = Traced([loop(board.paperFrame.insetBy(dx: -board.paperFrame.width / 4, dy: -board.paperFrame.height / 4))], on: [board])
        XCTAssertEqual(traced.boards.map(\.id), [board.id])
        let sent = try await send(app, "Is this proof right?", marked: traced)
        XCTAssertEqual([notes.sharpPictures, selectionReads], [0, 0])
        XCTAssertFalse(sent.prompt.contains("Check the person's proof") || sent.prompt.contains("Dear Sam"), sent.prompt)
        XCTAssertTrue(sent.prompt.contains("T(0) = 0") && sent.prompt.contains("all of the board \"The kernel\""), sent.prompt)
        XCTAssertFalse(app.drawings.hasLastingMarks)
        await app.shutdown()
    }

    /// The same with the pointer on it, or when the question names the board.
    func testAProofOnABoardThatIsPointedAtIsNoProofOfThePerson() async throws {
        selection = { SelectedText("Dear Sam,") }
        let app = try app()
        _ = app.drawings.begin(question: "", on: TwoDisplays.pictures(), isDrawing: true)
        _ = app.drawings.words(in: "@board math \"Sums stay in the kernel\"\n@math \"T(0) = 0\"\n") + app.drawings.finish()
        app.drawings.tellTheRest()  // all of it was heard
        let board = try XCTUnwrap(app.drawings.boards.first)
        let questions = [("Is this proof complete?", true), ("Is the proof on this board right?", true), ("Is the proof on the board right?", false)]
        for (question, isOnBoard) in questions {
            pointer = isOnBoard ? CGPoint(x: board.frame.midX, y: board.frame.midY) : CGPoint(x: 700, y: 500)
            try await ask(app, question)
            let prompt = try sent().prompt
            XCTAssertFalse(prompt.contains("Check the person's proof") || prompt.contains("Dear Sam"), prompt)
            XCTAssertTrue(prompt.contains("T(0) = 0"), "Claude gets its lines")
            XCTAssertFalse(app.drawings.hasLastingMarks)
        }
        XCTAssertEqual([notes.sharpPictures, selectionReads], [0, 0])
        // The pointer may only rest there.
        pointer = CGPoint(x: board.frame.midX, y: board.frame.midY)
        try await ask(app, "Check my proof")
        XCTAssertTrue(try sent().prompt.contains("Check the person's proof"))
        pointer = CGPoint(x: 700, y: 500)
        try await ask(app, "Is this proof complete?")
        XCTAssertTrue(try sent().prompt.contains("Check the person's proof"), "This one is on the screen")
        await app.shutdown()
    }

    /// Showing the boards is no question, so the check is still open after it.
    func testASentenceForWispItselfDoesNotEndACheck() async throws {
        let app = try app()
        try await ask(app, "Check my proof")
        var shown = 0
        app.shelf.onShow = { _ in shown += 1 }
        app.ask("Show my boards")
        XCTAssertEqual(shown, 1)
        XCTAssertFalse(app.drawings.hasLastingMarks, "Something else is shown now")
        try await ask(app, "Next gap")
        XCTAssertTrue(try sent().prompt.contains("Zero is left out."))
        await app.shutdown()
    }

    func testTheNotesHaveOneOrder() async throws {
        let app = try app()
        let prompt = app.prompt(for: "Give me the LaTeX for this", board: "The open board", check: "The check")
        XCTAssertEqual(prompt.components(separatedBy: "\n\n"), ["The open board", "The check", LaTeXNote.rules, "Give me the LaTeX for this"])
        await app.shutdown()
    }

    /// What tests and the bench get must never see what the user has selected right now.
    func testOnlyTheAppReadsTheSelection() async throws {
        let ready = try await ProofDesk().prepare("Check my proof", on: [], via: .apiKey, model: .sonnet, isDrawing: true)
        XCTAssertFalse(try XCTUnwrap(ready.note).contains("<selection"))
    }
}
