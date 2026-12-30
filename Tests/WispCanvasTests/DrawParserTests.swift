import WispCanvas
import XCTest

final class DrawParserTests: XCTestCase {
    // MARK: Grammar

    func testReadsEveryScreenLine() {
        let rect = CGRect(x: 10, y: 20, width: 300, height: 40)
        let expected: [(String, DrawCommand)] = [
            (#"@point 10 20 "Save""#, .point(at: CGPoint(x: 10, y: 20), label: "Save")),
            (#"@circle 10 20 300 40 "Tabs""#, .circle(around: rect, label: "Tabs")),
            (#"@box 10 20 300 40 "Form""#, .box(around: rect, label: "Form")),
            (#"@arrow 1 2 3 4 "Drag""#, .arrow(from: CGPoint(x: 1, y: 2), to: CGPoint(x: 3, y: 4), label: "Drag")),
            (#"@underline 5 6 70 "Total""#, .underline(at: CGPoint(x: 5, y: 6), width: 70, label: "Total")),
            (#"@step 2 8 9 "Open""#, .step(number: 2, at: CGPoint(x: 8, y: 9), label: "Open")),
        ]
        expected.forEach { line, command in XCTAssertEqual(draw(line), command, line) }
    }

    func testReadsEveryBoardLine() {
        let expected: [(String, DrawCommand)] = [
            (#"@board flow "Login""#, .board(kind: .flow, title: "Login")),
            (#"@node a "Ask""#, .node(id: "a", text: "Ask", kind: .step)),
            (#"@node a "Valid?" decision"#, .node(id: "a", text: "Valid?", kind: .decision)),
            (#"@edge a b "yes""#, .edge(from: "a", to: "b", label: "yes")),
            (#"@group g "Server" a b c"#, .group(id: "g", title: "Server", members: ["a", "b", "c"])),
            (#"@bar "2024" -3.5"#, .bar(label: "2024", value: -3.5)),
            (#"@dot "Oslo" 1.5 2e3"#, .dot(label: "Oslo", x: 1.5, y: 2000)),
            (#"@axis "Weight, kg" "Price, $""#, .axis(x: "Weight, kg", y: "Price, $")),
            (#"@axis "Weight, kg""#, .axis(x: "Weight, kg")),
            (#"@col "Pros""#, .col(title: "Pros")),
            (#"@item "Fast""#, .item(text: "Fast")),
            ("@focus a", .focus(id: "a")),
            ("@clear", .clear),
        ]
        expected.forEach { line, command in XCTAssertEqual(draw(line), command, line) }
    }

    func testReadsEveryBoardAndNodeKind() {
        for kind in BoardKind.allCases {
            XCTAssertEqual(draw("@board \(kind.rawValue)"), .board(kind: kind))
        }
        for kind in NodeKind.allCases {
            XCTAssertEqual(draw("@node n \"T\" \(kind.rawValue)"), .node(id: "n", text: "T", kind: kind))
        }
    }

    func testLabelAndScreenAreOptional() {
        let origin = CGPoint(x: 1, y: 2)
        XCTAssertEqual(draw("@point 1 2"), .point(at: origin))
        XCTAssertEqual(draw("@point 1 2 s2"), .point(at: origin, screen: 2))
        XCTAssertEqual(draw(#"@point 1 2 "x" s3"#), .point(at: origin, label: "x", screen: 3))
        XCTAssertEqual(draw("@edge a b"), .edge(from: "a", to: "b"))
    }

    func testNodeIDsMayLookLikeAScreen() {
        XCTAssertEqual(draw(#"@group g "T" s1 s2"#), .group(id: "g", title: "T", members: ["s1", "s2"]))
    }

    func testToleratesIndentsTabsAndWindowsLineEnds() {
        XCTAssertEqual(pieces("  \t@focus   a\t \r\nHi\r\n"), [.draw(.focus(id: "a")), .speech("Hi\r\n")])
    }

    // MARK: Strings

    func testReadsEscapes() {
        XCTAssertEqual(draw(#"@item "say \"hi\"""#), .item(text: #"say "hi""#))
        XCTAssertEqual(draw(#"@item "a\\""#), .item(text: #"a\"#))
        XCTAssertEqual(draw(#"@item "one\ntwo""#), .item(text: "one two"))
        XCTAssertEqual(draw(#"@item "50\% \d""#), .item(text: #"50\% \d"#))
    }

    func testKeepsUnicodeLabelsAndIDs() {
        for text in ["Zürich", "e\u{301}te\u{301}", "東京 → 大阪", "👩‍👩‍👧‍👦🏳️‍🌈", "مرحبا", "π ≈ 3"] {
            XCTAssertEqual(scalars(draw("@item \"\(text)\"")), [text].map { Array($0.unicodeScalars) })
        }
        XCTAssertEqual(draw(#"@node é "x""#), .node(id: "é", text: "x"))
    }

    func testCleansControlAndBidiCharactersFromLabels() {
        XCTAssertEqual(draw("@item \" a\u{0}\u{1B}[31m\u{2028}b  c \""), .item(text: "a [31m b c"))
        XCTAssertEqual(draw("@item \"\u{202E}abc\u{2066}\""), .item(text: "abc"))
    }

    func testCutsLongLabels() throws {
        let limit = CanvasLimits.labelLength
        let exact = String(repeating: "é", count: limit)
        XCTAssertEqual(draw("@item \"\(exact)\""), .item(text: exact))
        let cut = String(repeating: "é", count: limit - 1) + "…"
        XCTAssertEqual(draw("@item \"\(exact)é\""), .item(text: cut))
    }

    // MARK: Malformed lines

    func testDropsMalformedLinesWithoutSpeakingThem() {
        let malformed = [
            "@", "@ point 1 2", "@@point 1 2", "@Point 1 2", "@robin hello", "@point", "@point 1", "@point 1 2 3",
            "@point a b", "@point 1 2 x", "@point nan 2", "@point 1 inf", "@point 0x10 2", "@point 1e999 2",
            "@point 1e9 2", "@point \"1\" 2", "@point 1 2 s0", "@point 1 2 s", "@point 1 2 s99", "@point ١ 2",
            #"@point 1 2 "a" "b""#, #"@point 1 2 s2 "a""#, #"@point 1 2"a""#, #"@point 1 2 "a"s2"#, "@point 1 2 “a”",
            "@circle 1 2 3", "@circle 1 2 0 5", "@box 1 2 5 -5", "@underline 1 2 0", "@step -1 2 3", "@step 1.5 2 3",
            "@step 1000 2 3", "@board", "@board pie", #"@board "x""#, "@node a", #"@node a """#, #"@node a "  ""#,
            #"@node "a" "x""#, #"@node a "x" blob"#, #"@node a "x" step y"#, "@edge a", "@edge a b c",
            "@group g a b", #"@group g "T""#, #"@group g "T" a "b""#, #"@bar "x""#, "@bar x 1", #"@bar "x" 5,0"#,
            #"@bar "x" 1e300"#, #"@bar "" 1"#, #"@dot "x" 1"#, "@col", "@col x", "@item", #"@item """#, "@focus",
            "@focus a b", "@clear now",
        ]
        for line in malformed {
            XCTAssertEqual(pieces(line), [], line)
            XCTAssertEqual(pieces("Hi\n\(line)\nBye"), [.speech("Hi\nBye")], line)
        }
    }

    func testReadsAmountsAsPeopleWriteThem() {
        for (word, value) in [("$1,200", 1200.0), ("42%", 42), ("35€", 35), ("1,234,567.5", 1_234_567.5), ("-3", -3), ("~7", 7)] {
            XCTAssertEqual(draw("@bar \"x\" \(word)"), .bar(label: "x", value: value), word)
        }
        XCTAssertEqual(draw(#"@dot "x" 1,300 $25,000"#), .dot(label: "x", x: 1300, y: 25000))
        for word in ["1,2", "1,2,3", ",100", "$", "%", "1,0000"] { XCTAssertEqual(pieces("@bar \"x\" \(word)"), [], word) }
    }

    func testAnUnclosedQuoteEndsWithItsLine() {
        for line in [#"@node a "open"#, #"@node a "open\""#, #"@node a "open\"#, #"@node a "x" ""#, "@node a \""] {
            XCTAssertEqual(pieces("\(line)\n@focus a\nBye"), [.draw(.focus(id: "a")), .speech("Bye")], line)
            XCTAssertEqual(pieces(line), [], line)
        }
    }

    func testDropsAnEndlessLineAndRecovers() {
        var splitter = StreamSplitter()
        XCTAssertEqual(splitter.feed(#"@item ""#), [])
        for _ in 0..<2_000 { XCTAssertEqual(splitter.feed("aaaaaaaaaa"), []) }
        XCTAssertEqual(splitter.feed("\"\n@focus a\nBye"), [.draw(.focus(id: "a")), .speech("Bye")])
    }

    // MARK: Speech

    func testPassesSpeechOnAtOnce() {
        var splitter = StreamSplitter()
        XCTAssertEqual(splitter.feed("Hel"), [.speech("Hel")])
        XCTAssertEqual(splitter.feed("lo @point 1 2\n"), [.speech("lo @point 1 2\n")])
        XCTAssertEqual(splitter.feed("\n"), [.speech("\n")])
        XCTAssertEqual(splitter.feed("  "), [])
        XCTAssertEqual(splitter.feed("x"), [.speech("  x")])
        XCTAssertEqual(splitter.finish(), [])
    }

    func testDrawsAsSoonAsTheLineEnds() {
        var splitter = StreamSplitter()
        XCTAssertEqual(splitter.feed("@foc"), [])
        XCTAssertEqual(splitter.feed("us a"), [])
        XCTAssertEqual(splitter.feed("\n"), [.draw(.focus(id: "a"))])
    }

    func testKeepsOrderAndJoinsSpeechWithinOneChunk() {
        let text = "One\nTwo\n@focus a\n@bad\nThree\n@focus b\nFour"
        XCTAssertEqual(pieces(text), [
            .speech("One\nTwo\n"), .draw(.focus(id: "a")), .speech("Three\n"), .draw(.focus(id: "b")), .speech("Four"),
        ])
    }

    func testFinishFlushesWhatIsHeldAndStartsAfresh() {
        var splitter = StreamSplitter()
        XCTAssertEqual(splitter.feed("@focus a"), [])
        XCTAssertEqual(splitter.finish(), [.draw(.focus(id: "a"))])
        XCTAssertEqual(splitter.finish(), [])
        XCTAssertEqual(splitter.feed(" \t"), [])
        XCTAssertEqual(splitter.finish(), [.speech(" \t")])
        XCTAssertEqual(splitter.feed("Hi"), [.speech("Hi")])
        XCTAssertEqual(splitter.finish(), [])
        XCTAssertEqual(splitter.feed("@focus b\n"), [.draw(.focus(id: "b"))])
    }

    func testEmptyInputGivesNothing() {
        var splitter = StreamSplitter()
        XCTAssertEqual(splitter.feed(""), [])
        XCTAssertEqual(splitter.finish(), [])
    }

    // MARK: Limits

    func testStopsAtTheNodeLimitButStillUpdatesNodes() {
        let lines = (0..<100).map { "@node n\($0) \"T\"" } + [#"@node n0 "New""#]
        let drawn = draws(lines)
        XCTAssertEqual(drawn.count, CanvasLimits.nodes + 1)
        XCTAssertEqual(drawn.last, .node(id: "n0", text: "New"))
    }

    func testStopsAtEveryOtherLimit() {
        let cases: [(String, Int)] = [
            ("@edge a b#", CanvasLimits.edges), (#"@group g# "T" a"#, CanvasLimits.nodes),
            (#"@bar "b#" 1"#, CanvasLimits.marks), (#"@dot "d" # 1"#, CanvasLimits.marks),
            (#"@col "c#""#, CanvasLimits.nodes), (#"@item "i#""#, CanvasLimits.nodes - 1),
            ("@point # 1", CanvasLimits.marks), ("@step 1 # 1", CanvasLimits.marks),
        ]
        for (line, limit) in cases {
            let lines = (0..<300).map { line.replacingOccurrences(of: "#", with: String($0)) }
            XCTAssertEqual(draws(lines).count, limit, line)
        }
    }

    func testANewBoardResetsBoardLimitsButNotMarks() {
        let nodes = (0..<70).map { "@node n\($0) \"T\"" }
        let marks = (0..<150).map { "@point \($0) 1" }
        for reset in ["@board flow", "@clear"] {
            let drawn = draws(nodes + marks + [reset] + nodes + marks)
            XCTAssertEqual(drawn.count, 2 * CanvasLimits.nodes + CanvasLimits.marks + 1, reset)
        }
    }

    func testAgreesWithTheBoardAboutLimits() {
        let lines = (0..<90).flatMap { ["@node n\($0) \"T\"", "@col \"c\"", "@item \"i\"", "@edge a n\($0 * 2)"] }
        let board = draws(lines).reduce(Board()) { board, command in
            let next = board.applying(command)
            XCTAssertNotEqual(next, board, "\(command)")
            return next
        }
        XCTAssertEqual(board.nodes.count, CanvasLimits.nodes)
    }

    // MARK: Chunk boundaries

    func testEverySplitPositionGivesTheSamePieces() {
        let all = Array(Self.sample.unicodeScalars)
        let whole = joined([Self.sample])
        XCTAssertEqual(whole.filter(\.isDraw).count, 16)
        for cut in 0...all.count {
            XCTAssertEqual(joined([text(all[..<cut]), text(all[cut...])]), whole, "cut at \(cut)")
        }
    }

    func testEveryChunkSizeGivesTheSamePieces() {
        let all = Array(Self.sample.unicodeScalars)
        let whole = joined([Self.sample])
        for size in 1...40 {
            let chunks = stride(from: 0, to: all.count, by: size).map { text(all[$0..<min($0 + size, all.count)]) }
            XCTAssertEqual(joined(chunks), whole, "chunks of \(size)")
        }
    }

    func testRandomHostileInputIsStableAndNeverSpeaksADrawLine() {
        let alphabet = ["@", "@node ", "@point ", "\"", "\\", "\n", "\r\n", " ", "s2", "1", "-", "é", "\u{301}", "👩‍👧", "\u{0}", "a"]
        var random = ParserTestRandom(state: 7)
        for _ in 0..<3_000 {
            let parts = (0..<Int.random(in: 1...30, using: &random)).map { _ in alphabet.randomElement(using: &random)! }
            let whole = parts.joined()
            let result = joined([whole])
            XCTAssertEqual(joined(parts), result, whole.debugDescription)
            XCTAssertEqual(spoken(result), expectedSpeech(whole), whole.debugDescription)
        }
    }

    // MARK: Prompt

    func testEveryPromptExampleLineDraws() throws {
        let examples = try XCTUnwrap(CanvasPrompt.instructions.components(separatedBy: "# Examples").last)
        let lines = examples.components(separatedBy: "\n").filter { $0.hasPrefix("@") }
        XCTAssertGreaterThan(lines.count, 10)
        for line in lines { XCTAssertNotNil(draw(line), line) }
    }

    func testPromptNamesEveryCommandAndKind() {
        let names = ["point", "circle", "box", "arrow", "underline", "step", "board", "node", "edge", "group", "bar",
                     "dot", "axis", "col", "item", "focus", "clear"].map { "@\($0)" }
        let kinds = BoardKind.allCases.map(\.rawValue) + NodeKind.allCases.map(\.rawValue)
        for word in names + kinds { XCTAssertTrue(CanvasPrompt.instructions.contains(word), word) }
    }

    // MARK: Speed

    func testALongReplyParsesFarFasterThanItStreams() {
        let chunks = Array(repeating: Self.sample, count: 200).joined().unicodeScalars.map { String($0) }
        let elapsed = ContinuousClock().measure { _ = joined(chunks) }
        // Even a debug build must stay well under the pace of a stream, about 1 ms per character.
        XCTAssertLessThan(elapsed / chunks.count, .microseconds(50))
    }
}

// MARK: - Helpers

private extension DrawParserTests {
    static let sample = """
    Sure, here’s how it works. Email me @home.\r
    @board flow "How \\"login\\" works — été 東京"
    @node a "Ask 👩‍👩‍👧‍👦" start
      @node b "Valid?" decision
    @edge a b "e\u{301}"

    @group g "Server" a b
    Then it checks you.
       Indented speech, \u{301}odd marks.
    @node broken "never closed
    @robin is not a command
    @point 120 340 "Save \\\\ exit" s2\r
    @circle 10 20 30 40
    @step 1 5 6 "Open"
    @arrow 1 2 3 4 "Drag" s2
    @bar "Q1" 12.5
    @dot "" 1 -2
    @col "Pros"
    @item "Fast"
    @focus b
    \t
    That is it! 🎉
    @clear
    @underline 5 6 70 "End"
    """

    func pieces(_ text: String) -> [Piece] {
        var splitter = StreamSplitter()
        return splitter.feed(text) + splitter.finish()
    }

    /// The command of a single line, or nil when it is dropped.
    func draw(_ line: String) -> DrawCommand? {
        guard case let .draw(command)? = pieces(line).first else { return nil }
        return command
    }

    func draws(_ lines: [String]) -> [DrawCommand] {
        pieces(lines.joined(separator: "\n")).compactMap { piece in
            guard case let .draw(command) = piece else { return nil }
            return command
        }
    }

    func scalars(_ command: DrawCommand?) -> [[Unicode.Scalar]] {
        guard case let .item(text)? = command else { return [] }
        return [Array(text.unicodeScalars)]
    }

    func text(_ scalars: ArraySlice<Unicode.Scalar>) -> String {
        String(String.UnicodeScalarView(scalars))
    }

    /// Feeds the chunks and joins neighbouring speech, whose cuts depend on the chunks. Compares speech by scalar.
    func joined(_ chunks: [String]) -> [JoinedPiece] {
        var splitter = StreamSplitter()
        let all = chunks.flatMap { splitter.feed($0) } + splitter.finish()
        return all.reduce(into: []) { result, piece in
            switch piece {
            case let .draw(command):
                result.append(.draw(command))
            case let .speech(text):
                XCTAssertFalse(text.isEmpty)
                guard case let .speech(before)? = result.last else { return result.append(.speech(Array(text.utf8))) }
                result[result.count - 1] = .speech(before + text.utf8)
            }
        }
    }

    func spoken(_ pieces: [JoinedPiece]) -> [UInt8] {
        pieces.flatMap { piece -> [UInt8] in
            guard case let .speech(bytes) = piece else { return [] }
            return bytes
        }
    }

    /// The input without its draw lines, worked out the slow way.
    func expectedSpeech(_ text: String) -> [UInt8] {
        let lines = Array(text.utf8).split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        let isDraw = lines.map { $0.first { ![9, 13, 32].contains($0) } == UInt8(ascii: "@") }
        return lines.indices.filter { !isDraw[$0] }.flatMap { index in
            Array(lines[index]) + (index < lines.count - 1 ? [UInt8(ascii: "\n")] : [])
        }
    }
}

private enum JoinedPiece: Equatable {
    case speech([UInt8])
    case draw(DrawCommand)

    var isDraw: Bool {
        guard case .draw = self else { return false }
        return true
    }
}

private struct ParserTestRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}
