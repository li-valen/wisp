import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Nothing of a draw line may be spoken, wherever Claude puts it and however the stream is cut.
final class AnswerSplitterTests: XCTestCase {
    private func split(_ answer: String, every length: Int) -> (words: String, commands: [DrawCommand]) {
        var pieces: [String] = []
        var rest = answer[...]
        while !rest.isEmpty {
            pieces += [String(rest.prefix(length))]
            rest = rest.dropFirst(length)
        }
        return split(pieces)
    }

    private func split(_ pieces: [String]) -> (words: String, commands: [DrawCommand]) {
        var splitter = AnswerSplitter()
        let all = pieces.flatMap { splitter.feed($0) } + splitter.finish()
        return all.reduce(into: ("", [])) { result, piece in
            switch piece {
            case let .speech(text): result.0 += text
            case let .draw(command): result.1 += [command]
            case .math, .stage, .note, .unread: XCTFail("math in an answer without any")
            }
        }
    }

    /// The same result for every way to cut the answer.
    private func check(
        _ answer: String, words: String, _ commands: [DrawCommand], file: StaticString = #filePath, line: UInt = #line
    ) {
        for length in [1, 2, 3, 5, 8, 13, 1000] {
            let result = split(answer, every: length)
            XCTAssertEqual(result.words, words, "pieces of \(length)", file: file, line: line)
            XCTAssertEqual(result.commands, commands, "pieces of \(length)", file: file, line: line)
        }
    }

    private let share = DrawCommand.point(at: CGPoint(x: 1312, y: 64), label: "Share")

    func testWordsAndDrawLinesComeApart() {
        check("@point 1312 64 \"Share\"\nIt is up here.\n@clear\nClick it.", words: "It is up here.\nClick it.", [share, .clear])
    }

    func testADrawLineBehindWordsIsStillOne() {
        check("It is up here. @point 1312 64 \"Share\"\nClick it.", words: "It is up here. \nClick it.", [share])
        check("- @point 1312 64 \"Share\"\nClick it.", words: "- \nClick it.", [share])
    }

    func testSeveralDrawLinesOnOneLine() {
        check(
            "@col \"Memory\" @item \"Very fast\" @item \"Gone\"\nIt is fast.", words: "It is fast.",
            [.col(title: "Memory"), .item(text: "Very fast"), .item(text: "Gone")]
        )
    }

    func testALabelMayHoldAnythingEvenACommand() {
        check("@node a \"Say \\\"@box\\\" @step 1\"\nDone.", words: "Done.", [.node(id: "a", text: "Say \"@box\" @step 1")])
    }

    func testAddressesAndOtherWordsAreSpoken() {
        for words in ["Write to ana@box.com today.", "Meet @ noon.", "Thank @anna for it.", "A lone @", "Ask her @p."] {
            check(words, words: words.replacingOccurrences(of: "A lone @", with: "A lone "), [])
        }
    }

    func testABrokenOrCutOffDrawLineIsNeverSpoken() {
        check("Look. @point 1312 \"Share\nClick it.", words: "Look. \nClick it.", [])
        check("Look. @highlight", words: "Look. @highlight", [])  // not a command, so a word
        for cut in ["@", "@poi", "@point", "@point 13", "@point 1312 64 \"Sha"] {
            let (words, commands) = split("Look here. " + cut, every: 1)
            XCTAssertEqual(words.trimmingCharacters(in: .whitespacesAndNewlines), "Look here.", cut)
            XCTAssertEqual(commands, [], cut)
        }
    }

    func testMathIsDrawnWhereverItStands() {
        let answer = "Look. @board math \"Sums\" @math \"T(u + v) = T(u) + T(v)\" \"$T$ is linear\"\nEach goes alone. @obj a 1 1 \"\\ker T\"\n@map a a \"f\" epi\n@commute a b c\nDone."
        for length in [1, 2, 3, 5, 8, 13, 1000] {
            var splitter = AnswerSplitter()
            let cuts = stride(from: 0, to: answer.count, by: length).map { String(answer.dropFirst($0).prefix(length)) }
            let pieces = cuts.flatMap { splitter.feed($0) } + splitter.finish()
            let words = pieces.compactMap { if case let .speech(text) = $0 { text } else { nil } }.joined()
            let math = pieces.compactMap { if case let .math(command) = $0 { command } else { nil } }
            XCTAssertEqual(AnswerSplitter.joined(words), "Look. Each goes alone. Done.", "pieces of \(length)")
            XCTAssertEqual(math, [
                .board(kind: .math, title: "Sums"), .math(latex: "T(u + v) = T(u) + T(v)", note: "$T$ is linear"),
                .obj(id: "a", row: 1, col: 1, latex: "\\ker T"), .map(from: "a", to: "a", latex: "f", kind: .epi), .commute(ids: ["a", "b", "c"]),
            ], "pieces of \(length)")
        }
    }

    func testRandomCutsNeverChangeTheResult() {
        let answer = "@board flow \"Caf\u{E9}, \u{1F525}\"\n@node a \"One\" start\nFirst, one. @node b \"Two\"\r\n@edge a b \"yes\"\nThen \u{1F468}\u{200D}\u{1F469} two."
        let whole = split([answer])
        XCTAssertEqual(whole.commands.count, 4)
        for _ in 0..<500 {
            var pieces: [String] = []
            var rest = answer.unicodeScalars[...]
            while !rest.isEmpty {
                let length = Int.random(in: 1...9)
                pieces += [String(String.UnicodeScalarView(rest.prefix(length)))]
                rest = rest.dropFirst(length)
            }
            let result = split(pieces)
            XCTAssertEqual(Array(result.words.unicodeScalars), Array(whole.words.unicodeScalars))
            XCTAssertEqual(result.commands, whole.commands)
        }
    }

    // MARK: The prompt

    func testEveryExampleInThePromptIsDrawn() throws {
        let prompt = VoicePrompt.system(isDrawing: true)
        let examples = try XCTUnwrap(prompt.components(separatedBy: "\nExamples\n").last)
        let lines = examples.split(separator: "\n").filter { $0.hasPrefix("@") }
        XCTAssertGreaterThan(lines.count, 6)
        for line in lines {
            var splitter = AnswerSplitter()
            let pieces = splitter.feed(String(line)) + splitter.finish()
            XCTAssertEqual(pieces.filter { if case .speech = $0 { false } else { true } }.count, 1, String(line))
        }
        var splitter = AnswerSplitter()
        let spoken = (splitter.feed(examples) + splitter.finish()).compactMap { if case let .speech(text) = $0 { text } else { nil } }.joined()
        XCTAssertFalse(spoken.contains("@"))
    }

    /// The engine can learn new commands. They have to be known here, or one behind a sentence would be read out.
    func testEveryCommandOfTheEngineIsKnownAndTaught() {
        let taught = (CanvasPrompt.instructions + MathPrompt.rules).matches(of: #/@([a-z]+)/#).map { String($0.1) }
        XCTAssertGreaterThan(taught.count, 15)
        let prompt = VoicePrompt.system(isDrawing: true)
        for command in Set(taught) {
            XCTAssertTrue(AnswerSplitter.commands.contains(command), command)
            // The highlighter took its place. It is still drawn.
            XCTAssertEqual(prompt.contains("@\(command)"), command != "underline", command)
        }
    }

    func testWithDrawingOffClaudeIsOnlyToldHowToPoint() {
        XCTAssertFalse(VoicePrompt.system(isDrawing: true).contains("hint"), "That is up to the switch and its note")
        let left = MathPrompt.rules.components(separatedBy: "\n- ").filter { !VoicePrompt.system(isDrawing: true).contains($0) }
        XCTAssertEqual(left.count, 1, "All else of the chapter on math is there: \(left)")
        let prompt = VoicePrompt.system(isDrawing: false)
        XCTAssertTrue(prompt.contains("@point x y"))
        for command in AnswerSplitter.commands where command != "point" { XCTAssertFalse(prompt.contains("@\(command)"), command) }
        XCTAssertTrue(prompt.hasPrefix(WispPrompt.system))
    }

    /// What is marked is small, comes with its own sentence, and is never a frame around text.
    func testThePromptAsksForSmallMarksOneForEachSentence() throws {
        let prompt = VoicePrompt.system(isDrawing: true)
        for rule in ["A small question gets one mark", "Mark only what you see in the newest picture", "Never a paragraph, a column or the page", "One mark, one plain sentence", "never text", "one to three words"] {
            XCTAssertTrue(prompt.contains(rule), rule)
        }
        let page = try XCTUnwrap(prompt.components(separatedBy: "Asked what is on a page:\n").last?.components(separatedBy: "\n\n").first)
        let lines = page.split(separator: "\n").map { $0.hasPrefix("@") }
        XCTAssertEqual(lines, [true, false, true, false, true, false, true, false])
        let labels = prompt.matches(of: #/@(?:circle|marker|box|point) [\d ]+"([^"]+)"/#).map { $0.1.split(separator: " ").count }
        XCTAssertGreaterThan(labels.count, 4)
        XCTAssertLessThanOrEqual(labels.max() ?? 0, 3)
    }

    /// The chapter on tasks says to act after one sentence and to mark nothing that is used. What was looked up is an answer like any other.
    func testThePromptAsksForNoDrawingOfATaskButOfWhatItFindsOut() {
        let prompt = VoicePrompt.system(isDrawing: true)
        XCTAssertTrue(prompt.contains("a question back or a step goes without. What they ask with a task, and what it finds out, is shown first."))
        XCTAssertFalse(VoicePrompt.system(isDrawing: false).contains("what it finds out"))
    }

    /// Without an example of it, a name or a number was only said in 3 of 10 answers. A question about the screen still begins with its mark.
    func testThePromptAsksForABoardForASingleFact() throws {
        let prompt = VoicePrompt.system(isDrawing: true)
        XCTAssertTrue(prompt.contains("always a board, also for a name, a number, a word or a yes"))
        XCTAssertTrue(prompt.contains("Only with a board, one short sentence with the answer comes first"))
        let fact = try XCTUnwrap(prompt.components(separatedBy: "Asked who wrote Emma:\n").last?.components(separatedBy: "\n\n").first)
        let lines = fact.split(separator: "\n")
        XCTAssertEqual(lines.filter { $0.hasPrefix("@node") }.count, 2)
        XCTAssertFalse(try XCTUnwrap(lines.first).hasPrefix("@"))
        XCTAssertFalse(try XCTUnwrap(lines.last).hasPrefix("@"))
    }

    func testThePromptStaysShort() {
        XCTAssertLessThan(VoicePrompt.system(isDrawing: true).split(whereSeparator: \.isWhitespace).count, 1940, "All of the instructions together have a limit of their own, in HandsQuestionTests")
    }
}
