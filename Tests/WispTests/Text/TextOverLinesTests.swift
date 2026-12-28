import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Claude may press Return inside a string, most likely in a letter. That is still text for the paper, and not for the voice.
final class TextOverLinesTests: XCTestCase {
    private func split(_ chunks: [String]) -> (words: String, lines: [MathCommand], drawn: Int) {
        var splitter = AnswerSplitter()
        return (chunks.flatMap { splitter.feed($0) } + splitter.finish()).reduce(into: ("", [], 0)) { result, piece in
            switch piece {
            case let .speech(text): result.0 += text
            case let .math(command): result.1 += [command]
            case .draw, .stage, .note, .unread: result.2 += 1
            }
        }
    }

    /// The same wherever the answer is cut.
    private func check(_ answer: String, words: String, _ lines: [TextLine], drawn: Int = 0, line: UInt = #line) {
        let whole = [answer], scalars = answer.map(String.init)
        for chunks in [whole, scalars] + (1 ..< max(answer.count, 2)).map({ [String(answer.prefix($0)), String(answer.dropFirst($0))] }) {
            let result = split(chunks)
            XCTAssertEqual(result.words, words, "\(chunks.count): \(chunks[0].suffix(12))", line: line)
            XCTAssertEqual(result.lines.flatMap { if case let .text(lines, _) = $0 { lines } else { [TextLine]() } }, lines, "\(chunks[0].suffix(12))", line: line)
            XCTAssertEqual(result.drawn, drawn, line: line)
        }
    }

    func testALetterStaysOnThePaper() {
        check("@text \"Hi Anna,\n\nFriday works.\n\nBest,\nRobin\"\nIt says yes.", words: "It says yes.", [
            TextLine(.paragraph, "Hi Anna,"), TextLine(.paragraph, "Friday works."), TextLine(.paragraph, "Best,\nRobin"),
        ])
        check("Here. @text \"She said \\\"yes\\\"\n to it.\"\nDone.", words: "Here. \nDone.", [TextLine(.paragraph, "She said \"yes\"\nto it.")])
    }

    func testAListComesApartAndAnAddressDoesNot() {
        check("@text \"You need:\n- milk\n- 2 eggs\n12. Mix\n## Then\nbake\"\nDone.", words: "Done.", [
            TextLine(.paragraph, "You need:"), TextLine(.point, "milk"), TextLine(.point, "2 eggs"), TextLine(.step(12), "Mix"), TextLine(.heading, "Then"),
            TextLine(.paragraph, "bake"),
        ])
        check("@text \"Robin\n12 Main Street\n-5 degrees\"\nDone.", words: "Done.", [TextLine(.paragraph, "Robin\n12 Main Street\n-5 degrees")])
    }

    func testCodeKeepsItsLinesAndItsBlanks() {
        check("@code \"if a {\n    b()\n\n}\"\nDone.", words: "Done.", [
            TextLine(.code, "if a {"), TextLine(.code, "    b()"), TextLine(.code, ""), TextLine(.code, "}"),
        ])
        check("@code \"cd ~ && \\\nls\"\nDone.", words: "Done.", [TextLine(.code, "cd ~ && \\"), TextLine(.code, "ls")])
        check("@code \"cd ~ && \\\"\n@code \"ls\"\nDone.", words: "Done.", [TextLine(.code, "cd ~ && \\"), TextLine(.code, "ls")])
    }

    func testALineWithANumberStaysOne() {
        let answer = "@text 3 \"Best,\n\nRobin\"\nDone."
        XCTAssertEqual(split([answer]).lines, [.text([TextLine(.paragraph, "Best,\n\nRobin")], number: 3)])
        XCTAssertEqual(split(answer.map(String.init)).lines, [.text([TextLine(.paragraph, "Best,\n\nRobin")], number: 3)])
    }

    func testAStringThatNeverEndsIsWrittenAndNotSpoken() {
        check("@text \"Hi Anna,\nFriday works.\n@point 10 20 \"Send\"\nThere.", words: "There.", [TextLine(.paragraph, "Hi Anna,\nFriday works.")], drawn: 1)
        check("@text \"Hi Anna,\n@text \"Friday works.\"\nThere.", words: "There.", [TextLine(.paragraph, "Hi Anna,"), TextLine(.paragraph, "Friday works.")])
        check("@text \"Hi Anna,\nFriday works.\n", words: "", [TextLine(.paragraph, "Hi Anna,\nFriday works.")])
        check("@text \"Hi,\n@anna can you look?\nThanks\"\nThere.", words: "There.", [TextLine(.paragraph, "Hi,\n@anna can you look?\nThanks")])
    }

    func testWhatIsNoOpenStringStaysAsItWas() {
        check("Say \"yes\nor no\" to it.", words: "Say \"yes\nor no\" to it.", [])
        check("@text \"a\" b\nBye.", words: "Bye.", [])
        check("@text hello\nBye.", words: "Bye.", [])
        check("@text \"She said \"yes\" to it.\"\nBye.", words: "Bye.", [TextLine(.paragraph, "She said \"yes\" to it.")])
        check("@node a \"No end\nBye.", words: "Bye.", [])
    }

    /// Every answer goes through it, letter by letter.
    func testAnOrdinaryAnswerPaysNothing() {
        let answer = Array(String(repeating: "The kernel is all that a map sends to zero, so it holds zero itself. @point 10 20 \"Here\"\n", count: 20).unicodeScalars)
        var (reader, output) = (StringOverLines(), String.UnicodeScalarView())
        let time = ContinuousClock().measure { for scalar in answer { reader.read(scalar, into: &output) } }
        print("Reading \(answer.count) characters for strings over lines takes \(time)")
        XCTAssertEqual(Array(output), answer)
        XCTAssertLessThan(time, .milliseconds(20), "in a debug build, over a whole answer")
    }

    /// Each point is a line of its own, so the whole list may be longer than one line can be.
    func testALongListInOneStringIsNotCut() {
        let points = (1 ... 55).map { "- Point number \($0), with a few more words" }
        for text in ["@text \"\(points.joined(separator: "\n"))\"\n", "@text \"\(points.joined(separator: "\\n"))\"\n"] {
            XCTAssertEqual(split([text]).lines.flatMap { if case let .text(lines, _) = $0 { lines } else { [TextLine]() } }.count, 55)
        }
        let letter = (1 ... 30).map { "Paragraph \($0) of a long letter. " + String(repeating: "It goes on and on. ", count: 10) }
        let lines = split(["@text \"\(letter.joined(separator: "\\n\\n"))\"\n"]).lines
        XCTAssertEqual(lines.flatMap { if case let .text(lines, _) = $0 { lines } else { [TextLine]() } }.count, 30)
    }
}

/// The same in a whole question.
@MainActor
final class LetterQuestionTests: LaTeXTestCase {
    func testOnlyTheSentenceAfterTheLetterIsSaid() async throws {
        let app = try app()
        StubAPI.answer = ["@board text \"To Anna\"\n@text \"Hi Anna,\n\nFriday works.\n\nBest,\nRobin\"\nIt says yes."]
        try await ask(app, "Write me a reply to this")
        XCTAssertEqual(heard.all, ["It says yes."])
        XCTAssertEqual(app.drawings.boards.map { $0.board.page?.plainText }, ["Hi Anna,\n\nFriday works.\n\nBest,\nRobin"])
        await app.shutdown()
    }
}
