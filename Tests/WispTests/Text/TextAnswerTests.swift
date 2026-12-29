import WispCanvas
import WispCore
import WispHandsCore
import WispVisuals
import XCTest
@testable import Wisp

/// What Claude is told about boards of text, and how its answers come apart.
final class TextAnswerTests: XCTestCase {
    private func split(_ answer: String, every length: Int) -> (words: String, lines: [MathCommand]) {
        var splitter = AnswerSplitter()
        let cuts = stride(from: 0, to: answer.count, by: length).map { String(answer.dropFirst($0).prefix(length)) }
        return (cuts.flatMap { splitter.feed($0) } + splitter.finish()).reduce(into: ("", [])) { result, piece in
            switch piece {
            case let .speech(text): result.0 += text
            case let .math(command): result.1 += [command]
            case .draw, .stage, .note, .unread: XCTFail("a draw line in \(answer)")
            }
        }
    }

    private func check(_ answer: String, words: String, _ lines: [MathCommand], line: UInt = #line) {
        for length in [1, 2, 3, 5, 8, 13, 1000] {
            let result = split(answer, every: length)
            XCTAssertEqual(result.words, words, "pieces of \(length)", line: line)
            XCTAssertEqual(result.lines, lines, "pieces of \(length)", line: line)
        }
    }

    func testTextAndCodeInsideASentenceAreWords() {
        for words in [
            "Put it in the @text block of the page.", "Use @code or @text here.", "Python calls it @code 3 times.", "It is called @text, I think.", "So write @code\nand then stop.",
        ] {
            check(words, words: words, [])
        }
    }

    func testALineBehindASentenceIsStillDrawn() {
        let test = TextLine(.code, "swift test")
        check("Try this. @code \"swift test\"\nIt takes a minute.", words: "Try this. \nIt takes a minute.", [.text([test])])
        check("Now this: @code 2 \"swift test\" @text \"- all\"\n", words: "Now this: \n", [.text([test], number: 2), .text([TextLine(.point, "all")])])
        check("@code \"@text \\\"a\\\" @point 1 2\"\nDone.", words: "Done.", [.text([TextLine(.code, "@text \"a\" @point 1 2")])])
    }

    func testACutOffLineIsNeverSpoken() {
        for cut in ["@tex", "@text", "@text 3", "@text \"Hi An", "@code \"rm -"] {
            let (words, lines) = split("Look here. " + cut, every: 1)
            XCTAssertEqual(words.trimmingCharacters(in: .whitespacesAndNewlines), "Look here.", cut)
            XCTAssertEqual(lines, [], cut)
        }
    }

    // MARK: The prompt

    /// Claude does what the examples do, and must not read a board aloud.
    func testTheExampleWritesATextAndSaysOneSentence() throws {
        let prompt = VoicePrompt.system(isDrawing: true)
        let example = try XCTUnwrap(prompt.components(separatedBy: "Asked to answer Anna:\n").last?.components(separatedBy: "\n\n").first)
        let (words, lines) = split(example, every: 1000)
        XCTAssertEqual(lines, [.board(kind: .text, title: "To Anna"), .text([TextLine(.paragraph, "Friday works.\nSee you!")])])
        XCTAssertEqual(words.split(separator: ".").filter { !$0.allSatisfy(\.isWhitespace) }.count, 1)
        XCTAssertTrue(example.hasPrefix("It says yes"), "The answer comes first, and then the board")
        XCTAssertFalse(words.contains("See you"), "not what is on the board")
    }

    /// It got 45 words, and gave 43 back: an example was longer than it had to be, and a sentence was there twice.
    func testItTakesNoMoreThanItsShare() throws {
        let prompt = VoicePrompt.system(isDrawing: true)
        func count(_ text: some StringProtocol) -> Int { text.split(whereSeparator: \.isWhitespace).count }
        let rule = try XCTUnwrap(prompt.components(separatedBy: "\n").first { $0.hasPrefix("@board text \"title\"") })
        let example = try XCTUnwrap(prompt.range(of: "Asked to answer Anna:")).lowerBound
        let taught = count(rule) + count(prompt[example...].components(separatedBy: "\n\n")[0])
        XCTAssertLessThanOrEqual(taught, 45)
        let whole = count(prompt) + count(HandsPrompt.instructions(asksBeforeRisky: true))
        XCTAssertLessThanOrEqual(whole - StagePrompt.mostWords, 2_330, "2,187 without boards of text, some forty for a single fact, a hundred for tasks, and stages have a share of their own")
        print("Text boards take \(taught) words, all of the instructions \(whole)")
    }

    func testWithDrawingOffNothingOfItIsTaught() {
        let prompt = VoicePrompt.system(isDrawing: false)
        for word in ["@text", "@code", "@board"] { XCTAssertFalse(prompt.contains(word), word) }
    }

    /// What is said still has no lists and no code in it. Only a board has.
    func testWhatIsSaidStaysPlain() {
        XCTAssertTrue(WispPrompt.system.contains("Apart from draw lines"))
        XCTAssertTrue(WispPrompt.system.contains("Leave out markdown, lists, headings, code blocks"))
    }
}

/// Whole questions about a text, with a scripted Claude.
@MainActor
final class TextQuestionTests: LaTeXTestCase {
    func testADraftIsWrittenDownAndOnlyOneSentenceIsSaid() async throws {
        let app = try app()
        StubAPI.answer = ["@board text \"To Anna\"\n@text \"Hi Anna,\"\n@te", "xt \"Friday at ten works.\"\nIt says yes to Friday."]
        try await ask(app, "Write me a reply to this")
        XCTAssertEqual(heard.all, ["It says yes to Friday."])
        XCTAssertEqual(app.drawings.boards.map { $0.board.page?.plainText }, ["Hi Anna,\n\nFriday at ten works."])
        XCTAssertEqual(app.shelf.entries.map(\.kind), ["text"])
        try await ask(app, "Copy that")
        XCTAssertEqual(pasted, "Hi Anna,\n\nFriday at ten works.")
        await app.shutdown()
    }

    /// "Type it here" needs no Claude (TextCommandTests). For another place Claude types it, so it needs the words. They come along as they do for every
    /// question about a board.
    func testTypingItSomewhereBringsTheTextAlong() async throws {
        let app = try app()
        open(ShelfFixture.text, on: app)
        StubAPI.answer = ["Sure."]
        try await ask(app, "Type it in the second field")
        let question = try asked()
        XCTAssertTrue(question.contains("@text 1 \"Hi Anna,\""), question)
        XCTAssertTrue(question.contains(BoardText.changingText))
        XCTAssertTrue(app.mayAct(on: "Type it in the second field", check: nil, latex: nil))
        await app.shutdown()
    }

    func testAnAnswerThatOnlyWritesSaysWhereToLook() async throws {
        let app = try app()
        StubAPI.answer = ["@board text \"Port\"\n@code \"lsof -ti:3000\"\n"]
        try await ask(app, "What is the command for that?")
        XCTAssertEqual(heard.all, [Drawings.wordsForSilence])
        await app.shutdown()
    }

    func testItComesBackFromTheShelf() async throws {
        let app = try app()
        open(ShelfFixture.text, on: app)
        let board = app.drawings.boards[0]
        app.drawings.close(board.id)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Bring back the text")), .done)
        XCTAssertEqual(app.drawings.boards.map(\.board), [board.board])
        XCTAssertEqual(app.drawings.boards.map(\.paper), [board.paper])
        await app.shutdown()
    }
}
