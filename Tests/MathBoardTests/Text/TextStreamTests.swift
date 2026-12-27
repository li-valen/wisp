import XCTest
@testable import WispCanvas

/// The lines of a board of text, from the stream to the board and back.
final class TextStreamTests: XCTestCase {
    static let stream = #"""
    @board text "Run the tests"
    @text "## Once"
    @text "1. Open **Terminal**"
    @text "2) Go to your project"
    @code "cd ~/work && \"
    @code "    swift test"
    @code ""
    @code "echo \"$HOME\""
    @text "- $T$ is linear"
    @text "Best,\nRobin"
    """#

    private func line(_ text: String) -> TextLine? {
        guard case let .text(lines, nil)? = math(text), lines.count == 1 else { return nil }
        return lines[0]
    }

    private func page(_ stream: String) -> [TextLine] { live(stream).math.page.lines.map(\.content) }

    func testALineIsAHeadingAStepAPointOrAParagraph() {
        XCTAssertEqual(math("@board text \"Groceries\""), .board(kind: .text, title: "Groceries"))
        XCTAssertEqual(line("@text \"## Then\""), TextLine(.heading, "Then"))
        XCTAssertEqual(line("@text \"1. Open Terminal\""), TextLine(.step(1), "Open Terminal"))
        XCTAssertEqual(line("@text \"12) Close it\""), TextLine(.step(12), "Close it"))
        XCTAssertEqual(line("  @text\t\"- milk\" \r"), TextLine(.point, "milk"))
        XCTAssertEqual(line("@text \"• eggs\""), TextLine(.point, "eggs"))
        XCTAssertEqual(line("@code \"swift test\""), TextLine(.code, "swift test"))
        for words in ["Friday at ten works for me.", "3.5 liters are enough", "-5 degrees", "1984. A novel", "#hashtag", "*almost*"] {
            XCTAssertEqual(line("@text \"\(words)\""), TextLine(.paragraph, words))
        }
    }

    func testCodeIsKeptAsItIs() {
        XCTAssertEqual(line("@code \"    if a == \\\"b\\\" { print($HOME) }  \""), TextLine(.code, "    if a == \"b\" { print($HOME) }"))
        XCTAssertEqual(line("@code \"\tindented\""), TextLine(.code, "    indented"))
        XCTAssertEqual(line(#"@code "docker run \""#), TextLine(.code, #"docker run \"#), "a command goes on in the next line")
        XCTAssertEqual(line(#"@code "a & b \\""#), TextLine(.code, #"a & b \\"#), "a row of a matrix")
        XCTAssertEqual(line(#"@code "printf(\"a\n\")""#), TextLine(.code, #"printf("a\n")"#))
        for written in [#"@code "say(\"\\\"hi\\\"\")""#, #"@code "say("\\"hi\\"")""#] {
            XCTAssertEqual(line(written), TextLine(.code, #"say("\"hi\"")"#), written)
        }
        XCTAssertEqual(line("@code \"- x\""), TextLine(.code, "- x"), "no list")
        XCTAssertEqual(line("@code \"\""), TextLine(.code, ""))
        XCTAssertEqual(line("@code \"a\u{202E}b\u{7}\""), TextLine(.code, "ab"))
    }

    /// People forget the backslash in a long sentence, and the sentence would be gone.
    func testQuotationMarksInsideAreNoEnd() {
        XCTAssertEqual(line("@text \"She said \"yes\" to it.\""), TextLine(.paragraph, "She said \"yes\" to it."))
        XCTAssertEqual(line("@code \"echo \"hi\"\""), TextLine(.code, "echo \"hi\""))
    }

    func testALineBreakStaysInAParagraphAndAListComesApart() {
        XCTAssertEqual(page(#"@text "Best,\nRobin""#), [TextLine(.paragraph, "Best,\nRobin")])
        XCTAssertEqual(page(#"@text "You need:\n- milk\n- eggs\n\n1. Mix them\nwell""#), [
            TextLine(.paragraph, "You need:"), TextLine(.point, "milk"), TextLine(.point, "eggs"), TextLine(.step(1), "Mix them\nwell"),
        ])
        XCTAssertEqual(page(#"@text "Hi Anna,\n\nFriday works.\n\n\nBest,\nRobin""#).map(\.text), ["Hi Anna,", "Friday works.", "Best,\nRobin"], "three paragraphs")
        XCTAssertEqual(page(#"@text "$\nabla f$ and `a\nb`""#), [TextLine(.paragraph, #"$\nabla f$ and `a\nb`"#)], "neither a formula nor code")
    }

    func testBrokenLinesAreDroppedAndNeverSpoken() {
        for line in [
            "@text", "@text hello", "@text \"no end", "@text one \"a\"", "@text 0 \"a\"", "@text 1 2 \"a\"", "@text \"a\" b", "@text \"He said \\\"yes\\\"", "@code",
            "@code \"", "@code 3", "@texts \"a\"",
        ] {
            XCTAssertEqual(pieces("Hi\n\(line)\nBye"), [.speech("Hi\nBye")], line)
        }
    }

    func testTheSameBoardWhereverTheStreamIsCut() {
        let text = "Look.\n" + Self.stream + "\n@text 3 \"Go home\"\nDone. 🎉"
        let whole = live(text)
        XCTAssertEqual(whole.math.page.lines.count, 9)
        for length in [1, 4, 11, 1000] {
            let cuts = stride(from: 0, to: text.count, by: length).map { String(text.dropFirst($0).prefix(length)) }
            XCTAssertEqual(joined(cuts), joined([text]), "pieces of \(length)")
            var splitter = ReplySplitter()
            let board = (cuts.flatMap { splitter.feed($0) } + splitter.finish()).reduce(LiveBoard()) { $0.applying($1) }
            XCTAssertEqual(board, whole, "pieces of \(length)")
        }
    }

    // MARK: Changing lines

    func testALineIsReplacedOrTakenAwayByItsNumber() {
        let changed = live(Self.stream + "\n@focus 1\n@text 9 \"Yours, V.\"\n@text 2 \"\"\n@text \"PS: thanks\"").math
        XCTAssertEqual(changed.page.lines.map(\.number), [1, 3, 4, 5, 6, 7, 8, 9, 10])
        XCTAssertEqual(changed.page.lines.first { $0.number == 9 }?.content.text, "Yours, V.")
        XCTAssertEqual(changed.page.lines.last?.content.text, "PS: thanks")
        XCTAssertNil(changed.focusedID, "the voice is somewhere else")
        XCTAssertEqual(page("@text \"\"\n@text 4 \"\""), [], "nothing is nothing")
        XCTAssertEqual(live("@text \"a\"\n@text \"b\"\n@text 1 \"\"\n@text 1 \"c\"").math.page.lines.map(\.content.text), ["c", "b"])
    }

    func testABoardAsTextMakesTheSameBoardAgain() {
        let odd = #"@text "- \"a\" \\" b"#.replacingOccurrences(of: " b", with: "") + "\n" + #"@code "x = \"\\\"\" \"# + "\"\n@code \"tail \\\\\""
        for stream in [Self.stream, Self.stream + "\n@text 2 \"\"\n@focus 3", "@board text \"\"\n@text \"- - a\"", "@board text \"Odd\"\n" + odd] {
            let board = live(stream)
            XCTAssertEqual(live(board.math.drawLines.joined(separator: "\n")), board, board.math.drawLines.joined(separator: "\n"))
            XCTAssertFalse(board.math.page.isEmpty)
        }
    }

    // MARK: Limits

    func testALongLineIsCutWhereItCanBeSeen() {
        let words = String(repeating: "word ", count: 300)
        for name in ["@text", "@code"] {
            let text = page("\(name) \"\(words)\"").first?.text ?? ""
            XCTAssertEqual(text.count, TextLimits.lineLength)
            XCTAssertTrue(text.hasSuffix("…"))
        }
        XCTAssertEqual(page("@code \"\(String(repeating: "x", count: 1000))\"").first?.text.count, 1000)
    }

    func testABoardHoldsSixtyLinesAndAnAnswerThreeTimesAsMany() {
        let lines = (1 ... 200).map { "@code \"\($0)\"" }
        XCTAssertEqual(live(lines.joined(separator: "\n")).math.page.lines.count, TextLimits.lines)
        XCTAssertEqual(maths(lines).count, TextLimits.linesOfAnswer)
        XCTAssertEqual(maths(lines + ["@board text \"Next\"", "@text \"a\""]).count, TextLimits.linesOfAnswer + 2)
    }

    // MARK: As text

    func testAsPlainTextItCanBePasted() {
        XCTAssertEqual(live(Self.stream).page?.plainText, #"""
        Once
        1. Open Terminal
        2. Go to your project

        cd ~/work && \
            swift test

        echo "$HOME"

        - T is linear

        Best,
        Robin
        """#)
        XCTAssertEqual(live(Self.stream).page?.cards, ["cd ~/work && \\\n    swift test\n\necho \"$HOME\""])
        XCTAssertEqual(live(Self.stream).page?.lastLineOfCode, "echo \"$HOME\"")
        let two = live(#"@code "a""# + "\n@text \"b\"\n" + #"@code "c \""# + "\n" + #"@code "d \""# + "\n@code \"e\"").page
        XCTAssertEqual(two?.cards, ["a", "c \\\nd \\\ne"])
        XCTAssertEqual(two?.lastLineOfCode, "c \\\nd \\\ne")
        XCTAssertEqual(live("@text \"a\"").page?.cards, [])
        XCTAssertNil(live("@text \"a\"").page?.lastLineOfCode)
        XCTAssertEqual(live("@text \"a\"\n@text \"## B\"\n@text \"c\"\n@text \"d\"").page?.plainText, "a\n\nB\nc\n\nd")
        XCTAssertEqual(live("@text \"It is $5 or `$6`, not **7**, 2 ** 3 ** 4\"").page?.plainText, "It is $5 or $6, not 7, 2 ** 3 ** 4")
        for (written, pasted) in [
            ("Add $HOME/bin:$PATH to it", "Add $HOME/bin:$PATH to it"), ("$AAPL/$TSLA fell", "$AAPL/$TSLA fell"), ("Set $A_$_B", "Set $A_$_B"),
            ("2**10 is 1024 and 2**8 is 256", "2**10 is 1024 and 2**8 is 256"), ("2**10 is **big**, really", "2**10 is big, really"),
            ("**Now** or (**later**).", "Now or (later)."), ("请**星期五**来", "请星期五来"), ("The $n$th one, $T$-stable", "The nth one, T-stable"),
        ] {
            XCTAssertEqual(live("@text \"\(written)\"").page?.plainText, pasted, written)
        }
    }

    func testOnlyABoardOfTextHasAPage() {
        XCTAssertNil(live("@board math \"t\"\n@math \"x\"\n@text \"a\"").page)
        XCTAssertNotNil(live("@text \"a\"").page, "the @board line was forgotten")
        XCTAssertNotNil(live("@board flow \"t\"\n@text \"a\"").page)
        XCTAssertNil(live("@board text \"t\"").page)
        XCTAssertNil(live("@board text \"t\"\n@node a \"A\"").page)
        XCTAssertFalse(live("@text \"a\"").isEmpty)
    }

    func testMathInItIsFoundButNoneInCode() {
        XCTAssertEqual(live("@text \"$T$ is linear\"").page?.hasMath, true)
        XCTAssertEqual(live("@code \"$a + $b\"\n@text \"`$a$` for $5 and $6\"").page?.hasMath, false)
    }
}
