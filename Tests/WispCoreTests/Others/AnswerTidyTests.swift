import XCTest
@testable import WispCore

final class AnswerTidyTests: XCTestCase {
    private static let known: Set = ["circle", "board", "node", "do7abc"]

    /// The same wherever the answer is cut.
    private func tidied(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        func run(_ parts: [String]) -> String {
            var tidy = AnswerTidy { Self.known.contains($0) }
            return parts.reduce("") { $0 + tidy.feed($1) } + tidy.finish()
        }
        let whole = run([text])
        XCTAssertEqual(run(text.map(String.init)), whole, "letter by letter", file: file, line: line)
        for cut in text.indices { XCTAssertEqual(run([String(text[..<cut]), String(text[cut...])]), whole, "cut in two", file: file, line: line) }
        return whole
    }

    func testAGoodAnswerStaysAsItIs() {
        for text in ["", "Hi.", "@circle 1 2 3 4 \"a\"\nHere it is.\n\n@board flow \"x\"\n", "Mail me @home - now", "1. One\n- Two\n", "a\r\nb", "2 * 3 = 6\n*so*", "Hi\n  there"] {
            XCTAssertEqual(tidied(text), text)
        }
    }

    func testAFenceAroundDrawLinesGoes() {
        XCTAssertEqual(tidied("Look:\n```\n@board flow \"x\"\n@node a \"b\"\n```\nThat is it."), "Look:\n@board flow \"x\"\n@node a \"b\"\nThat is it.")
        XCTAssertEqual(tidied("```text\n\n  @circle 1 2 3 4\nHere.\n```"), "@circle 1 2 3 4\nHere.\n")
        XCTAssertEqual(tidied("~~~\n@circle 1\n~~~\n@node a"), "@circle 1\n@node a")
    }

    func testAFenceAroundCodeStays() {
        for text in ["```swift\nlet a = 1\n@circle 1\n```\nDone.", "```css\n@media print\n```\n", "```\n  - a\n```"] { XCTAssertEqual(tidied(text), text) }
    }

    func testWhatStandsBeforeADrawLineGoes() {
        XCTAssertEqual(tidied("   @circle 1 2\n\t@node a\n\u{a0}@node b"), "@circle 1 2\n@node a\n@node b")
        XCTAssertEqual(tidied("- @circle 1 2\n> @node a\n* @node b"), "@circle 1 2\n@node a\n@node b")
        XCTAssertEqual(tidied("`@circle 1 2 \"a `b` c\"`\n**@node a**  \nHi"), "@circle 1 2 \"a `b` c\"\n@node a\nHi")
        XCTAssertEqual(tidied("```@circle 1 2```\nHi"), "@circle 1 2\nHi")
        XCTAssertEqual(tidied("  @do7abc click 1 2\n"), "@do7abc click 1 2\n")
    }

    func testOnlyTheMarkOfThisLaunchIsAStep() {
        for text in ["- @do click 1 2\n", "```\n@do click 1 2\n```", "- @do7abd click"] { XCTAssertEqual(tidied(text), text) }
    }

    func testThoughtsAreNotReadOut() {
        XCTAssertEqual(tidied("<think>\nHm, @circle 1\n</think>\n\nHi."), "Hi.")
        XCTAssertEqual(tidied("\n<think>never done"), "")
        XCTAssertEqual(tidied("<thin line"), "<thin line")
        XCTAssertEqual(tidied("Say <think>"), "Say <think>")
    }
}
