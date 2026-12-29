import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// The one place where whole sentences are handled on the Mac before Claude is asked, whichever feature knows them.
@MainActor
final class OwnAnswerTests: LaTeXTestCase {
    private static let latexBoard = "@board math \"LaTeX\"\n@math \"x = 1\"\nThere it is."

    /// Both ways to ask go through the same list.
    func testAFeatureHearsWhatIsSaidAndWhatIsTyped() async throws {
        let app = try app(hearing: SpokenScript(timedWords: [.init("Show", 60...150), .init("my", 160...230), .init("boards", 240...400)]))
        var shown: [String] = []
        app.shelf.onShow = { shown += [$0] }
        app.ask("Show my boards.")
        XCTAssertEqual(shown, [""], "Nothing waits, and nothing happens twice")
        XCTAssertEqual(app.phase, .idle)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        XCTAssertEqual(app.phase, .thinking)
        try await eventually("the shelf was shown") { shown.count > 1 }
        try await eventually("Wisp was done") { app.phase == .idle }
        XCTAssertEqual(shown, ["", ""])
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    /// Boards that Claude read a formula onto used to be called "LaTeX", and some are on the shelf. Both features know that word.
    func testTheShelfComesBeforeLaTeX() async throws {
        let app = try app()
        open(Self.latexBoard, on: app)
        app.drawings.close(app.drawings.boards[0].id)
        app.ask("Show me the LaTeX board")
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["LaTeX"])
        XCTAssertEqual(pasted, Self.before, "Showing is not copying")
        try await ask(app, "Copy the LaTeX")
        XCTAssertEqual(pasted, "x = 1")
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    /// Taking a sentence already does something, so nobody may be asked twice.
    func testASentenceIsTakenOnce() async throws {
        var writes = 0
        let app = try app(clipboard: Clipboard(write: { _ in writes += 1; return true }))
        open(Self.derivation, on: app)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Copy that as LaTeX")), .says("Copied."))
        XCTAssertEqual(writes, 1)
        await app.shutdown()
    }

    func testEverythingElseIsForClaude() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        let sentences = [
            "Where do I save this?", "What does this error mean?", "Why is the kernel a subspace?", "Show me how to export a PDF", "Copy that",
            "Open the settings", "What is LaTeX?", "Click on save", "Scroll to the comments", "Type a reply to Anna", "Go back", "Zoom in on the chart", "again", "Can you explain the second line again, but slower and with an example from the lecture notes?",
        ]
        let time = ContinuousClock().measure {
            for sentence in sentences { XCTAssertNil(app.ownAnswer(to: Sentence(text: sentence)), sentence) }
        }
        // This stands between the last word and the question, and gets longer with every feature.
        XCTAssertLessThan(time / sentences.count, .milliseconds(5))
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    /// The same for all that is worked out about an ordinary question before it goes out, with hints on.
    func testWhatIsWorkedOutAboutAQuestionTakesNoTime() async throws {
        let app = try app()
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        open(Self.derivation, on: app)
        let question = "Can you explain the second line again, but slower and with an example from the lecture notes?"
        func workOut() async throws {
            let check = try await app.proofs.prepare(question, on: [], via: .plan, model: .sonnet, isDrawing: true).note
            let isHinting = app.wantsHints(for: question, check: check)
            app.tutor.begin(isOn: isHinting, for: question)
            XCTAssertTrue(app.prompt(for: question, board: nil, check: check).hasPrefix("Tutor mode is on."))
        }
        try await workOut()  // the first time compiles the patterns, which takes 2 ms
        let rounds = 20
        let time = try await ContinuousClock().measure { for _ in 0 ..< rounds { try await workOut() } }
        XCTAssertLessThan(time / rounds, .milliseconds(10))
        print("Worked out in \(time / rounds)")
        await app.shutdown()
    }

    func testTheNotesComeBeforeTheQuestionInTheirOrder() async throws {
        let app = try app()
        let question = "Give me the LaTeX for this"
        let whole = app.prompt(for: question, board: "The open board")
        XCTAssertEqual(whole.components(separatedBy: "\n\n"), ["The open board", LaTeXNote.rules, question])
        XCTAssertEqual(app.prompt(for: "What is that?", board: nil), "What is that?".asSent)
        XCTAssertEqual(app.prompt(for: "How do I save this?", board: "The open board"), ["The open board", GuideNote.rules, "How do I save this?"].joined(separator: "\n\n"))
        let both = "How do I write this in LaTeX?"
        XCTAssertFalse(app.prompt(for: both, board: nil).contains(GuideNote.rules), "They want to copy it")
        XCTAssertEqual(app.prompt(for: "How do I fix this?", board: nil, check: "The proof"), "The proof\n\nHow do I fix this?")
        await app.shutdown()
    }
}
