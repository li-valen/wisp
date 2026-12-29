import XCTest
@testable import WispCore

final class GuideSplitterTests: XCTestCase {
    private func split(_ text: String, by length: Int = 1000) -> [GuidePiece] {
        let scalars = Array(text.unicodeScalars)
        let (last, found) = stride(from: 0, to: scalars.count, by: length).reduce((GuideSplitter(), [GuidePiece]())) { result, start in
            let (next, new) = result.0.appending(String(String.UnicodeScalarView(scalars[start ..< min(start + length, scalars.count)])))
            return (next, result.1 + new)
        }
        return (found + last.finish()).reduce(into: []) { joined, piece in
            if case let .text(new) = piece, case let .text(old)? = joined.last { joined[joined.count - 1] = .text(old + new) } else { joined += [piece] }
        }
    }

    func testTheLinesAreTakenOutWhereverTheStreamWasCut() {
        let text = """
        @guide "Export as PDF"
        @circle 212 4 40 22 "File"
        Open the File menu.
          @until click or see "Export To"\r
        @next click item "Export To" "Now Export To, further down."
        @next click item "PDF" "And PDF."
        """
        let whole: [GuidePiece] = [
            .line(.goal("Export as PDF")), .text("@circle 212 4 40 22 \"File\"\nOpen the File menu.\n  "), .line(.until([.click, .see("Export To")])),
            .line(.next(ForeseenStep(ends: [.click], kind: "item", name: "Export To", words: "Now Export To, further down."))),
            .line(.next(ForeseenStep(ends: [.click], kind: "item", name: "PDF", words: "And PDF."))),
        ]
        for length in 1 ... text.unicodeScalars.count { XCTAssertEqual(split(text, by: length), whole, "pieces of \(length)") }
    }

    func testALineBehindASentenceCountsAndTheSentenceEnds() {
        for length in [1, 4, 100] {
            XCTAssertEqual(split("Open the File menu. @until click\nThen wait.", by: length), [.text("Open the File menu. "), .line(.until([.click])), .text("\nThen wait.")])
        }
        XCTAssertEqual(
            split("@until click @next click item \"PDF\" \"And @until PDF.\"\n"),
            [.line(.until([.click])), .line(.next(ForeseenStep(ends: [.click], kind: "item", name: "PDF", words: "And @until PDF.")))]
        )
    }

    /// Nobody may ever hear one, also when it makes no sense.
    func testALineThatMakesNoSenseIsNeverRead() {
        for line in ["@until somehow", "@next", "@guide", "@next click 12 14", "@until see \"Exp"] {
            for length in [1, 5, 100] {
                XCTAssertEqual(split("Hi.\n\(line)\nBye.", by: length), [.text("Hi.\nBye.")], line)
                XCTAssertEqual(split("Hi.\n\(line)", by: length), [.text("Hi.\n")], line)
            }
        }
    }

    func testEverythingElsePassesUnchanged() {
        for text in [
            "Write to me@next\nnow", "@nextdoor\n", "@node a \"use @next here\"\nHi", "@untilted", "@gui", "@", "a @u", "Install the @next tag.\nThen run it.", "@board flow \"One\"\n@node a \"x\"\n", "",
            "@code \"npm i react @next\"\n",
        ] {
            for length in [1, 3, 100] { XCTAssertEqual(split(text, by: length), text.isEmpty ? [] : [.text(text)], "\(text) in \(length)") }
        }
    }

    /// Only what may still become one waits, or every mark and every sentence would come later.
    func testNothingElseIsHeldBack() {
        XCTAssertEqual(GuideSplitter().appending("Open the File menu. ").1, [.text("Open the File menu. ")])
        XCTAssertEqual(GuideSplitter().appending("Look.\n@circ").1, [.text("Look.\n@circ")])
        XCTAssertEqual(GuideSplitter().appending("Look.\n@unt").1, [.text("Look.\n")])
        XCTAssertEqual(GuideSplitter().appending("@until click\nN").1, [.line(.until([.click])), .text("N")])
    }

    func testALineWithoutAnEndFillsNoMemory() {
        let long = "@next " + String(repeating: "a", count: 10_000)
        let (_, pieces) = GuideSplitter().appending(long)
        XCTAssertEqual(pieces, [.text(long)], "It begins with an @, so the drawing holds it and nobody hears it")
    }
}
