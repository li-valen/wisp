import WispCanvas
import WispMath
import XCTest

final class InlineMathTests: XCTestCase {
    func testFindsFormulasBetweenDollarSigns() {
        let expected: [(String, [LabelRun])] = [
            ("", []),
            ("Plain", [.text("Plain")]),
            ("$V$", [.math("V")]),
            ("Is $x \\in V$?", [.text("Is "), .math("x \\in V"), .text("?")]),
            ("$a$$b$", [.math("a"), .math("b")]),
            ("$a$ to $b$", [.math("a"), .text(" to "), .math("b")]),
            (#"$a \\$"#, [.math(#"a \\"#)]),
            (#"$\text{5\$}$"#, [.math(#"\text{5\$}"#)]),
        ]
        for (label, runs) in expected { XCTAssertEqual(InlineMath.runs(in: label), runs, label) }
    }

    func testMoneyIsNotMath() {
        let labels = [
            "$5", "$5 and $10", "$5-$10", "Costs $20 or $30 a month", "US$5 vs CA$7", "$", "$$", "$ x $", "a $ b",
        ]
        for label in labels {
            XCTAssertEqual(InlineMath.runs(in: label), [.text(label)], label)
        }
        XCTAssertEqual(InlineMath.runs(in: "$5 for $x$"), [.text("$5 for "), .math("x")])
    }

    func testAnEscapedDollarSignIsText() {
        XCTAssertEqual(InlineMath.runs(in: #"\$5 and \$6"#), [.text("$5 and $6")])
        XCTAssertEqual(InlineMath.runs(in: #"50\% \d"#), [.text(#"50\% \d"#)])
    }

    func testEndlessNestingIsText() {
        let bomb = "$" + String(repeating: #"\sqrt"#, count: 60) + "$"
        XCTAssertEqual(InlineMath.runs(in: bomb), [.text(bomb)])
    }

    func testRunsHoldTheWholeLabel() {
        let alphabet = ["$", "$", "\\", " ", "5", "x", "{", "é", "\u{301}"]
        var random = ParserTestRandom(state: 3)
        for _ in 0..<4_000 {
            let count = Int.random(in: 0...12, using: &random)
            let label = (0..<count).map { _ in alphabet.randomElement(using: &random)! }.joined()
            let source = InlineMath.runs(in: label).map { run -> String in
                switch run {
                case let .text(text): return text
                case let .math(latex): return "$" + latex + "$"
                }
            }
            let bare = { (text: String) in text.unicodeScalars.filter { $0 != "\\" } }
            XCTAssertEqual(Array(bare(source.joined())), Array(bare(label)), label.debugDescription)
        }
    }

    // MARK: Cutting labels

    func testKeepsANoteWhoseFormulasMakeItLong() {
        let note = "Is $" + String(repeating: "x", count: CanvasLimits.labelLength) + "$ zero?"
        XCTAssertEqual(math("@math \"y\" \"\(note)\""), .math(latex: "y", note: note))
    }

    /// The engine cuts its labels wherever they get too long, so a long one with math is cut before it gets there.
    func testNeverCutsAFormulaInHalf() {
        let limits: [(Int, (String) -> String?)] = [
            (MathLimits.symbolLength, { label in
                guard case let .math(_, note)? = self.math("@math \"y\" \"\(label)\"") else { return nil }
                return note
            }),
            (CanvasLimits.labelLength, { label in
                guard case let .item(text)? = self.draw("@item \"\(label)\"") else { return nil }
                return text
            }),
        ]
        for (limit, read) in limits {
            let words = String(repeating: "a", count: limit - 10)
            let formula = #"$\alpha"# + String(repeating: "x", count: 30) + "$"
            XCTAssertEqual(read(words + formula), words + "…")
            let tail = String(repeating: "b", count: limit)
            XCTAssertEqual(read(formula + tail), formula + tail.prefix(limit - 1 - formula.count) + "…")
        }
    }
}
