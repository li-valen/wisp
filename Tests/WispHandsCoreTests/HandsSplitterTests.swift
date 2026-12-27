import XCTest
@testable import WispHandsCore

final class HandsSplitterTests: XCTestCase {
    private let reply = """
    Sure, one shopping list. 🧾
    @do open "Notes"
      @do key cmd+n\r
    @dot "Espresso" 30 63
    \t
    @do type "Milch\\nKäse 👩‍👩‍👧 e\u{301}"
    That's it: a@do.b @do click e1
    @do
    @do click 640
    @do done "Fertig." sends
    """

    func testTakesTheStepsOutAndLeavesTheRestAsItIs() {
        XCTAssertEqual(pieces(of: [reply]), [
            .text("Sure, one shopping list. 🧾\n"),
            .step(HandStep(.open("Notes"))),
            .step(HandStep(.key(KeyChord(.character("n"), .command)))),
            .text("@dot \"Espresso\" 30 63\n\t\n"),
            .step(HandStep(.type(text: "Milch\nKäse 👩‍👩‍👧 e\u{301}"))),
            .text("That's it: a@do.b @do click e1\n"),
            .unreadable,
            .unreadable,
            .step(HandStep(.done("Fertig."), risk: .send)),
        ])
    }

    func testTheResultIsTheSameWhereverTheReplyIsCut() {
        let whole = pieces(of: [reply])
        let scalars = Array(reply.unicodeScalars)
        for cut in 0...scalars.count {
            XCTAssertEqual(pieces(of: [string(scalars[..<cut]), string(scalars[cut...])]), whole, "cut at \(cut)")
        }
        for size in 1...9 {
            let chunks = stride(from: 0, to: scalars.count, by: size).map {
                string(scalars[$0..<min($0 + size, scalars.count)])
            }
            XCTAssertEqual(pieces(of: chunks), whole, "pieces of \(size)")
        }
    }

    func testRandomTextIsTheSameWhereverItIsCut() {
        var random = SeededRandom(state: 42)
        let parts = ["@do", "@do ", "@", "d", "o", " ", "\t", "\r", "\n", "\r\n", "click e1", "\"", "\\", "é", "\u{301}", "👍🏽", "t"]
        for _ in 0..<400 {
            let chunks = (0..<Int.random(in: 1...24, using: &random)).map { _ in parts.randomElement(using: &random) ?? "" }
            let text = chunks.joined()
            let whole = pieces(of: [text])
            XCTAssertEqual(pieces(of: chunks), whole, text.debugDescription)
            XCTAssertEqual(pieces(of: text.unicodeScalars.map { String($0) }), whole, text.debugDescription)
            XCTAssertEqual(spokenBytes(whole), bytesWithoutSteps(text), text.debugDescription)
        }
    }

    func testTextGoesOnAtOnce() {
        var splitter = HandsSplitter()
        XCTAssertEqual(splitter.feed("Hello wor"), [.text("Hello wor")])
        XCTAssertEqual(splitter.feed("ld @do"), [.text("ld @do")])
        XCTAssertEqual(splitter.feed("\nNow"), [.text("\nNow")])
        XCTAssertEqual(splitter.feed(""), [])
    }

    func testOnlyWhatCouldBecomeAStepIsHeld() {
        var splitter = HandsSplitter()
        XCTAssertEqual(splitter.feed("  @d"), [])
        XCTAssertEqual(splitter.feed("o"), [])
        XCTAssertEqual(splitter.feed("t \"a\""), [.text("  @dot \"a\"")])
        XCTAssertEqual(splitter.feed("\n@point"), [.text("\n@point")])
        XCTAssertEqual(splitter.feed("\n   \n"), [.text("\n   \n")])
    }

    func testAStepActsAsSoonAsItsLineEnds() {
        var splitter = HandsSplitter()
        XCTAssertEqual(splitter.feed("@do click 640 3"), [])
        XCTAssertEqual(splitter.feed("12"), [])
        XCTAssertEqual(splitter.feed("\n@do "), [.step(HandStep(.click(.pixel(PicturePixel(x: 640, y: 312)))))])
        XCTAssertEqual(splitter.feed("wait\nDone"), [.step(HandStep(.wait())), .text("Done")])
    }

    func testFinishTakesTheLastLineAndStartsAfresh() {
        var splitter = HandsSplitter()
        XCTAssertEqual(splitter.feed("@do click e4"), [])
        XCTAssertEqual(splitter.finish(), [.step(HandStep(.click(.element(ElementID(4)))))])
        XCTAssertEqual(splitter.finish(), [])
        XCTAssertEqual(splitter.feed(" @"), [])
        XCTAssertEqual(splitter.finish(), [.text(" @")])
        XCTAssertEqual(splitter.feed("@do"), [])
        XCTAssertEqual(splitter.finish(), [.unreadable])
        XCTAssertEqual(splitter.feed("@do click"), [])
        XCTAssertEqual(splitter.finish(), [.unreadable])
    }

    func testAnUnreadableLineIsReportedAndNeverSpoken() {
        let hostile = [
            "@do rm -rf /", "@do click", "@do type \"never closed", "@do\t", "@do @do click e1", "@do click e1 e2",
            "@do type \"a\" \"b\"", "@do click \u{0}", "@do key cmd+q\u{0}",
        ]
        for line in hostile {
            XCTAssertEqual(pieces(of: ["Yes.\n\(line)\nBye."]), [.text("Yes.\n"), .unreadable, .text("Bye.")], line)
        }
    }

    func testAnEndlessLineIsReportedOnceAndNotKept() {
        var splitter = HandsSplitter()
        let filler = String(repeating: "a", count: 1_000)
        XCTAssertEqual(splitter.feed("@do type \""), [])
        let pieces = (0..<100).flatMap { _ in splitter.feed(filler) }
        XCTAssertEqual(pieces, [.unreadable])
        XCTAssertEqual(splitter.feed("\"\nBack.\n@do wait\n"), [.text("Back.\n"), .step(HandStep(.wait()))])
    }

    func testTheLongestLineIsTheSameInOnePieceAndInMany() {
        let start = "@do type \"a\"", limit = LineLimits.bytes
        for (length, expected) in [(limit, HandsPiece.step(HandStep(.type(text: "a")))), (limit + 1, .unreadable)] {
            let line = start + String(repeating: " ", count: length - start.utf8.count)
            XCTAssertEqual(pieces(of: [line + "\n"]), [expected])
            XCTAssertEqual(pieces(of: line.map(String.init) + ["\n"]), [expected])
        }
    }

    func testALookalikeIsText() {
        for line in ["@done", "@do\u{301} click e1", "@\u{200B}do click e1", "\u{200B}@do click e1", "- @do click e1", "＠do click e1"] {
            XCTAssertEqual(pieces(of: [line]), [.text(line)], line)
        }
    }

    // MARK: - Helpers

    /// What comes out, with neighbouring text joined, since text is also cut where the chunks are.
    private func pieces(of chunks: [String]) -> [HandsPiece] {
        var splitter = HandsSplitter()
        let all = chunks.flatMap { splitter.feed($0) } + splitter.finish()
        XCTAssertFalse(all.contains(.text("")))
        return all.reduce(into: []) { joined, piece in
            if case let .text(more) = piece, case let .text(text)? = joined.last {
                joined[joined.count - 1] = .text(text + more)
            } else {
                joined.append(piece)
            }
        }
    }

    private func string(_ scalars: ArraySlice<Unicode.Scalar>) -> String {
        String(String.UnicodeScalarView(scalars))
    }

    private func spokenBytes(_ pieces: [HandsPiece]) -> [UInt8] {
        pieces.flatMap { piece in
            guard case let .text(text) = piece else { return [UInt8]() }
            return Array(text.utf8)
        }
    }

    /// The same rule written the slow and simple way: whole lines that start with "@do" and a blank go.
    private func bytesWithoutSteps(_ text: String) -> [UInt8] {
        let lines = text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map(Array.init)
        let blanks = Array(" \t\r".utf8)
        return lines.enumerated().flatMap { index, line -> [UInt8] in
            let start = Array(line.drop(while: blanks.contains))
            let isStep = start.starts(with: "@do".utf8) && (start.count == 3 || blanks.contains(start[3]))
            return isStep ? [] : line + (index == lines.count - 1 ? [] : [UInt8(ascii: "\n")])
        }
    }
}

/// The same numbers in every run, so that a failure can be repeated.
private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}
