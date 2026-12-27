import simd
import XCTest
@testable import WispCanvas

/// Every number under a plane is worked out here, so it has to be right to the last sign.
final class Matrix2Tests: XCTestCase {
    private struct Case {
        let entries: String
        let determinant: String
        let trace: String
        let eigenvalues: String
        /// Direction and factor of each line that stays where it is. Nil when every direction does.
        var lines: [(SIMD2<Double>, String)]? = []
        var rank = 2
    }

    private static let cases: [Case] = [
        Case(entries: "1 0 0 1", determinant: "= 1", trace: "= 2", eigenvalues: #"= 1\text{, twice}"#, lines: nil),
        Case(entries: "1 1 0 1", determinant: "= 1", trace: "= 2", eigenvalues: #"= 1\text{, twice}"#, lines: [([1, 0], "1")]),
        Case(entries: "0 -1 1 0", determinant: "= 1", trace: "= 0", eigenvalues: #"= \pm i"#),
        Case(entries: "0 1 1 0", determinant: "= -1", trace: "= 0", eigenvalues: #"= -1, 1"#, lines: [([1, -1], "-1"), ([1, 1], "1")]),
        Case(entries: "1 0 0 0", determinant: "= 0", trace: "= 1", eigenvalues: #"= 0, 1"#, lines: [([0, 1], "0"), ([1, 0], "1")], rank: 1),
        Case(entries: "0 1 0 0", determinant: "= 0", trace: "= 0", eigenvalues: #"= 0\text{, twice}"#, lines: [([1, 0], "0")], rank: 1),
        Case(entries: "0 0 0 0", determinant: "= 0", trace: "= 0", eigenvalues: #"= 0\text{, twice}"#, lines: nil, rank: 0),
        Case(entries: "2 0 0 3", determinant: "= 6", trace: "= 5", eigenvalues: #"= 2, 3"#, lines: [([1, 0], "2"), ([0, 1], "3")]),
        Case(
            entries: "2 1 1 3", determinant: "= 5", trace: "= 5", eigenvalues: #"= \frac{5 \pm \sqrt{5}}{2}"#,
            lines: [([2, 1 - sqrt(5)], #"\frac{5 - \sqrt{5}}{2}"#), ([2, 1 + sqrt(5)], #"\frac{5 + \sqrt{5}}{2}"#)]
        ),
        Case(
            entries: "1/2 1/3 1/4 1/5", determinant: #"= \frac{1}{60}"#, trace: #"= \frac{7}{10}"#, eigenvalues: #"= \frac{21 \pm \sqrt{381}}{60}"#,
            lines: [([20, -9 - sqrt(381)], #"\frac{21 - \sqrt{381}}{60}"#), ([20, -9 + sqrt(381)], #"\frac{21 + \sqrt{381}}{60}"#)]
        ),
        Case(
            entries: "20 20 20 -20", determinant: "= -800", trace: "= 0", eigenvalues: #"= \pm 20\sqrt{2}"#,
            lines: [([1, -1 - sqrt(2)], #"-20\sqrt{2}"#), ([1, sqrt(2) - 1], #"20\sqrt{2}"#)]
        ),
        Case(entries: "20 20 20 20", determinant: "= 0", trace: "= 40", eigenvalues: #"= 0, 40"#, lines: [([1, -1], "0"), ([1, 1], "40")], rank: 1),
        Case(entries: "1 2 2 4", determinant: "= 0", trace: "= 5", eigenvalues: #"= 0, 5"#, lines: [([2, -1], "0"), ([1, 2], "5")], rank: 1),
        Case(entries: "3 1 0 3", determinant: "= 9", trace: "= 6", eigenvalues: #"= 3\text{, twice}"#, lines: [([1, 0], "3")]),
        Case(entries: "-1 0 0 -1", determinant: "= 1", trace: "= -2", eigenvalues: #"= -1\text{, twice}"#, lines: nil),
        Case(entries: "1 1 -1 1", determinant: "= 2", trace: "= 2", eigenvalues: #"= 1 \pm i"#),
        Case(entries: "1 -1 1 0", determinant: "= 1", trace: "= 1", eigenvalues: #"= \frac{1 \pm i\sqrt{3}}{2}"#),
        Case(entries: "1 -5 1 -1", determinant: "= 4", trace: "= 0", eigenvalues: #"= \pm 2i"#),
        Case(
            entries: "0 1/2 1 0", determinant: #"= -\frac{1}{2}"#, trace: "= 0", eigenvalues: #"= \pm \frac{\sqrt{2}}{2}"#,
            lines: [([1, -sqrt(2)], #"-\frac{\sqrt{2}}{2}"#), ([1, sqrt(2)], #"\frac{\sqrt{2}}{2}"#)]
        ),
        Case(entries: "4 1 2 3", determinant: "= 10", trace: "= 7", eigenvalues: #"= 2, 5"#, lines: [([1, -2], "2"), ([1, 1], "5")]),
        Case(
            entries: "1 2 1 1", determinant: "= -1", trace: "= 2", eigenvalues: #"= 1 \pm \sqrt{2}"#,
            lines: [([sqrt(2), -1], #"1 - \sqrt{2}"#), ([sqrt(2), 1], #"1 + \sqrt{2}"#)]
        ),
        Case(
            entries: "5 2 2 1", determinant: "= 1", trace: "= 6", eigenvalues: #"= 3 \pm 2\sqrt{2}"#,
            lines: [([1, -1 - sqrt(2)], #"3 - 2\sqrt{2}"#), ([1, sqrt(2) - 1], #"3 + 2\sqrt{2}"#)]
        ),
        // Decimals that end are exact, too. Others are rounded, and say so.
        Case(entries: "0.5 0 0 0.25", determinant: "= 0.125", trace: "= 0.75", eigenvalues: #"= 0.25, 0.5"#, lines: [([0, 1], "0.25"), ([1, 0], "0.5")]),
        Case(entries: "0.6 -0.8 0.8 0.6", determinant: "= 1", trace: "= 1.2", eigenvalues: #"= 0.6 \pm 0.8i"#),
        Case(entries: "0.7071 -0.7071 0.7071 0.7071", determinant: #"\approx 1"#, trace: #"\approx 1.41"#, eigenvalues: #"\approx 0.71 \pm 0.71i"#),
        Case(
            entries: "2.5 1 1 3", determinant: "= 6.5", trace: "= 5.5", eigenvalues: #"\approx 1.72, 3.78"#,
            lines: [([1, 0.25 - sqrt(1.0625)], "1.72"), ([1, 0.25 + sqrt(1.0625)], "3.78")]
        ),
    ]

    func testKnownMatricesComeOutExactly() throws {
        for item in Self.cases {
            let facts = try XCTUnwrap(Matrix2(item.entries), item.entries).facts
            XCTAssertEqual(facts.determinant.claim, item.determinant, item.entries)
            XCTAssertEqual(facts.trace.claim, item.trace, item.entries)
            XCTAssertEqual(facts.eigenvalues.claim, item.eigenvalues, item.entries)
            XCTAssertEqual(facts.rank, item.rank, item.entries)
            guard let lines = item.lines else {
                guard case .every = facts.eigen else { return XCTFail("\(item.entries): every direction stays") }
                continue
            }
            XCTAssertEqual(facts.eigenlines.map(\.factor.latex), lines.map(\.1), item.entries)
            for (line, expected) in zip(facts.eigenlines, lines) {
                XCTAssertEqual(simd_length(line.direction), 1, accuracy: 1e-12, item.entries)
                XCTAssertEqual(across(line.direction, expected.0), 0, accuracy: 1e-9, item.entries)
            }
        }
        XCTAssertGreaterThanOrEqual(Self.cases.count, 20)
    }

    /// What stands on the lines themselves. "×3 + 2√2" would say something else.
    func testFactorsReadAsOneThingAndSayWhenTheyAreRounded() throws {
        for (entries, factors) in [
            ("5 2 2 1", [#"×$(3 - 2\sqrt{2})$"#, #"×$(3 + 2\sqrt{2})$"#]), ("1 2 1 1", [#"×$(1 - \sqrt{2})$"#, #"×$(1 + \sqrt{2})$"#]),
            ("2 1 1 3", [#"×$(5 - \sqrt{5})/2$"#, #"×$(5 + \sqrt{5})/2$"#]), ("20 20 20 -20", [#"×$-20\sqrt{2}$"#, #"×$20\sqrt{2}$"#]),
            ("2 0 0 1/2", ["×$1/2$", "×$2$"]), ("1 1 0 1", ["×$1$"]), ("0.5 0 0 0.25", ["×$0.25$", "×$0.5$"]),
            ("0.5 0.3 0.2 0.1", [#"$\approx$ ×$-0.016$"#, #"$\approx$ ×$0.62$"#]),
        ] {
            XCTAssertEqual(Matrix2(entries)?.facts.eigenlines.map(\.factor.factor), factors, entries)
        }
    }

    func testPlacesSayWhenTheyAreRounded() throws {
        func image(_ entries: String, _ x: String, _ y: String) throws -> String {
            let vector = PlaneVector(try XCTUnwrap(PlaneNumber(x)), try XCTUnwrap(PlaneNumber(y)))
            let ends = try XCTUnwrap(Matrix2(entries)).image(of: vector)
            return PlaneValue.point(ends[0], ends[1])
        }
        XCTAssertEqual(try image("2 1 1 3", "1", "2"), "(4, 7)")
        XCTAssertEqual(try image("1/2 1/3 0 1", "1", "1"), "(5/6, 1)")
        XCTAssertEqual(try image("0.5 0.3 0.2 0.1", "1/3", "2"), #"\approx (0.77, 0.27)"#)
        for (word, mark, isShortened) in [("0.70710678", #"\approx 0.707"#, true), ("0.125", "0.125", false), ("-1/3", "-1/3", false), ("20", "20", false)] {
            let entry = try XCTUnwrap(PlaneNumber(word))
            XCTAssertEqual(PlaneValue(entry).mark, mark, word)
            XCTAssertEqual(entry.isShortened, isShortened, word)
        }
    }

    func testKernelAndImageAreThereForRankOneOnly() throws {
        for (entries, image, kernel) in [
            ("1 0 0 0", SIMD2(1.0, 0.0), SIMD2(0.0, 1.0)), ("0 1 0 0", [1, 0], [1, 0]), ("1 2 2 4", [1, 2], [2, -1]), ("0 0 3 -1", [0, 1], [1, 3]),
            ("0.1 0.2 0.3 0.6", [1, 3], [2, -1]), ("1/3 2/3 1/6 1/3", [2, 1], [2, -1]),
        ] {
            let facts = try XCTUnwrap(Matrix2(entries)).facts
            XCTAssertEqual(facts.rank, 1, entries)
            XCTAssertEqual(across(try XCTUnwrap(facts.image), image), 0, accuracy: 1e-12, entries)
            XCTAssertEqual(across(try XCTUnwrap(facts.kernel), kernel), 0, accuracy: 1e-12, entries)
        }
        for entries in ["2 1 1 3", "0 0 0 0", "1 0 0 1"] {
            let facts = try XCTUnwrap(Matrix2(entries)).facts
            XCTAssertNil(facts.image, entries)
            XCTAssertNil(facts.kernel, entries)
        }
    }

    /// The sum and the product of the eigenvalues are the trace and the determinant, and each line really stays.
    func testRandomMatricesAgreeWithThemselves() throws {
        var random = ParserTestRandom(state: 7)
        for _ in 0 ..< 2_000 {
            let entries = (0 ..< 4).map { _ in Self.entry(&random) }.joined(separator: " ")
            let matrix = try XCTUnwrap(Matrix2(entries), entries)
            let (map, facts) = (matrix.map, matrix.facts)
            XCTAssertEqual(facts.determinant.value, map.determinant, accuracy: 1e-9, entries)
            XCTAssertEqual(facts.trace.value, map[0, 0] + map[1, 1], accuracy: 1e-9, entries)
            for line in facts.eigenlines {
                let rest = map * line.direction - line.factor.value * line.direction
                XCTAssertEqual(simd_length(rest), 0, accuracy: 1e-7, entries)
            }
            if facts.eigenlines.count == 2 {
                XCTAssertEqual(facts.eigenlines[0].factor.value + facts.eigenlines[1].factor.value, facts.trace.value, accuracy: 1e-9, entries)
                XCTAssertEqual(facts.eigenlines[0].factor.value * facts.eigenlines[1].factor.value, facts.determinant.value, accuracy: 1e-7, entries)
            }
        }
    }

    /// Whole numbers that no longer fit must not crash. The result is then a rounded one, and says so.
    func testHugeDenominatorsAreRoundedAndNeverWrong() throws {
        let matrix = try XCTUnwrap(Matrix2("9973/9967 9949/9941 9931/9929 9923/9907"))
        XCTAssertEqual(matrix.facts.determinant.value, matrix.map.determinant, accuracy: 1e-9)
        XCTAssertTrue(matrix.facts.determinant.claim.hasPrefix(#"\approx"#), matrix.facts.determinant.claim)
        XCTAssertEqual(matrix.facts.eigenlines.count, 2)
        for entries in ["0.333333 1/9999 1/9998 19.999999", "1/97 1/89 1/83 1/79"] { XCTAssertEqual(Matrix2(entries)?.facts.eigenlines.count, 2, entries) }
        XCTAssertEqual(Matrix2("1/97 1/89 1/83 1/79")?.facts.determinant.claim.hasPrefix("= "), true, "two digits below the line are exact")
    }

    // MARK: Entries

    func testReadsWholeNumbersDecimalsAndFractions() {
        for (word, value, text) in [
            ("3", 3, "3"), ("-20", -20, "-20"), ("+4", 4, "4"), ("0.5", 0.5, "0.5"), ("-.25", -0.25, "-0.25"), ("1/2", 0.5, "1/2"), ("-6/4", -1.5, "-3/2"),
            ("2.0", 2, "2"), ("4/2", 2, "2"), ("0.70710678", 0.707107, "0.707107"), ("-0", 0, "0"), ("19.99", 19.99, "19.99"), ("40/2", 20, "20"),
        ] as [(String, Double, String)] {
            let number = PlaneNumber(word)
            XCTAssertEqual(number?.value, value, word)
            XCTAssertEqual(number?.text, text, word)
            XCTAssertEqual(number.flatMap { PlaneNumber($0.text) }, number, "\(word) as text is the same number")
        }
    }

    func testDropsWhatIsNoEntry() {
        for word in [
            "nan", "inf", "1/0", "21", "-20.5", "41/2", "1e1", "0x3", "", "-", ".", "5.", "1/", "/2", "1/-2", "1.5/2", "1/2/3", "٣", "½", "1,5", "--1",
            "99999999999999999999999", "1/99999999999999999999999", "a", "2+i",
        ] { XCTAssertNil(PlaneNumber(word), word) }
    }

    // MARK: Helpers

    private func across(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        let (a, b) = (simd_normalize(a), simd_normalize(b))
        return a.x * b.y - a.y * b.x
    }

    private static func entry(_ random: inout ParserTestRandom) -> String {
        switch Int.random(in: 0 ... 3, using: &random) {
        case 0: "\(Int.random(in: -40 ... 40, using: &random))/\(Int.random(in: 2 ... 12, using: &random))"
        case 1: "\(Int.random(in: -19 ... 19, using: &random)).\(Int.random(in: 0 ... 99, using: &random))"
        default: "\(Int.random(in: -20 ... 20, using: &random))"
        }
    }
}

extension Matrix2 {
    /// Four entries, row by row, as they stand on a draw line.
    init?(_ entries: String) {
        let numbers = entries.split(separator: " ").compactMap { PlaneNumber(String($0)) }
        guard numbers.count == 4 else { return nil }
        self.init(numbers[0], numbers[1], numbers[2], numbers[3])
    }
}
