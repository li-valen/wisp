import SwiftMath
import XCTest
@testable import WispMath

final class MathRendererTests: XCTestCase {
    private let ink = MathTint(0x2A1A2E)

    /// `FUZZ=50 swift test --filter MathRendererTests` tries fifty times as many random formulas.
    private let rounds = Int(ProcessInfo.processInfo.environment["FUZZ"] ?? "") ?? 1

    override func setUp() async throws { await MathRenderer.warmUp() }

    // MARK: Coverage

    func testEveryLineOfTheCourseIsSetAsMath() {
        for line in Course.lines {
            let drawing = MathRenderer.drawing(line, size: 30, color: ink)
            XCTAssertFalse(drawing.isPlain, "\(line)\n\(MathRenderer.reason(for: line) ?? "")")
            XCTAssertGreaterThan(drawing.size.width, 5, line)
        }
    }

    func testTheFontHasEverySymbol() {
        let font = MathInk.font.ctFont(withSize: 100)
        let own = MathSymbols.table.values.map(\.character) + MathSymbols.negated.values
        let known = MTMathAtomFactory.textToLatexSymbolName.keys.filter { $0.count == 1 && $0.unicodeScalars.first!.value > 0x250 }
        let missing = (own + known).filter { text in
            var units = Array(text.utf16)
            var glyphs = [CGGlyph](repeating: 0, count: units.count)
            return !CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count)
        }
        // Core Text takes these few from a system font, which they get ink from too.
        XCTAssertEqual(Set(missing).subtracting(["ϝ", "⤖", "⥰", "″", "≟"]), [])
        for latex in [#"\digamma"#, #"a \questeq b"#] where !MathRenderer.drawing(latex, size: 40, color: ink).isPlain {
            XCTAssertNotNil(Pixels.ink(of: MathRenderer.drawing(latex, size: 40, color: ink)), latex)
        }
    }

    /// SwiftMath asks the font for these by glyph names it does not have, and then draws a box with a question mark.
    func testCommandsThatDrawBoxesAreWrittenInAnotherWay() throws {
        let boxes = ["vec", "widehat", "widetilde", "overrightarrow", "overleftarrow", "overleftrightarrow"]
        for command in boxes {
            let written = LaTeXWriter().write(try LaTeXParser.parse("\\\(command){AB}"))
            XCTAssertFalse(boxes.contains { written.contains("\\" + $0) }, written)
        }
    }

    /// What the course writes all the time and SwiftMath does not know. Each has to be a glyph of our font or built from some.
    func testTheCommandsOfTheCourseThatSwiftMathLacks() throws {
        let commands = [
            #"N \trianglelefteq G"#, #"N \triangleleft G"#, #"H \ntrianglelefteq G"#, #"H \not\trianglelefteq G"#, #"f \coloneqq g"#,
            #"\Hom(V, W)"#, #"\End(V)"#, #"\Aut(G)"#, #"\rank A"#, #"\coker f"#, #"\im f"#, #"G \twoheadrightarrow G/N"#,
            #"N \hookrightarrow G"#, #"\left[\begin{array}{cc|c} 1 & 2 & 3 \\ 0 & 1 & 4 \end{array}\right]"#,
        ]
        for command in commands {
            for isDisplay in [true, false] {
                let drawing = MathRenderer.drawing(command, size: 40, color: ink, isDisplay: isDisplay)
                XCTAssertFalse(drawing.isPlain, "\(command)\n\(MathRenderer.reason(for: command) ?? "")")
                XCTAssertNotNil(Pixels.ink(of: drawing), command)
            }
        }
        for symbol in ["⊴", "⊲", "⋬", "≔", "↠", "↪"] {
            XCTAssertTrue(MathSymbols.table.values.contains { $0.character == symbol } || ["↠", "↪"].contains(symbol), symbol)
        }
    }

    // MARK: Size and baseline

    func testSizeIsExactAndGrowsInProportion() {
        for line in [#"T v = \lambda v"#, #"\frac{a}{b}"#, #"\left[\begin{array}{c|c} 1 & 2 \\ \hline 3 & 4 \end{array}\right]"#] {
            let (small, large) = (MathRenderer.drawing(line, size: 20, color: ink), MathRenderer.drawing(line, size: 60, color: ink))
            XCTAssertEqual(large.size.width, small.size.width * 3, accuracy: 0.01)
            XCTAssertEqual(large.size.height, small.size.height * 3, accuracy: 0.01)
            XCTAssertEqual(large.baseline, small.baseline * 3, accuracy: 0.01)
        }
    }

    func testLettersStandOnTheBaseline() throws {
        let drawing = MathRenderer.drawing("H", size: 200, color: ink)
        let ink = try XCTUnwrap(Pixels.ink(of: drawing))
        XCTAssertEqual(ink.maxY, drawing.baseline, accuracy: 6, "the weight adds a little below")
        XCTAssertEqual(ink.minY, 0, accuracy: 3)
    }

    /// Whatever lays out around a formula can trust its box.
    func testNoInkLeavesTheBox() throws {
        for line in Course.lines {
            let drawing = MathRenderer.drawing(line, size: 40, color: ink)
            let ink = try XCTUnwrap(Pixels.ink(of: drawing), line)
            let box = CGRect(origin: .zero, size: drawing.size).insetBy(dx: -2, dy: -2)
            XCTAssertTrue(box.contains(ink), "\(line): \(ink) is not in \(box)")
        }
    }

    /// Labels are set in text style, where SwiftMath gets the height of sums wrong.
    func testNoInkLeavesTheBoxAmongWords() throws {
        for line in Course.lines {
            let drawing = MathRenderer.drawing(line, size: 40, color: ink, isDisplay: false)
            let ink = try XCTUnwrap(Pixels.ink(of: drawing), line)
            let box = CGRect(origin: .zero, size: drawing.size).insetBy(dx: -2, dy: -2)
            XCTAssertTrue(box.contains(ink), "\(line): \(ink) is not in \(box)")
        }
    }

    /// A box that is much too large would leave holes between lines.
    func testBoxesFitTheirInk() throws {
        for line in Course.lines where !line.contains("phantom") {
            for isDisplay in [true, false] {
                let drawing = MathRenderer.drawing(line, size: 100, color: ink, isDisplay: isDisplay)
                let ink = try XCTUnwrap(Pixels.ink(of: drawing), line)
                XCTAssertLessThan(drawing.size.height - ink.maxY, 25, "\(line) has air below")
                XCTAssertLessThan(ink.minY, 25, "\(line) has air above")
            }
        }
    }

    func testASumStaysClearOfItsFractionBar() throws {
        for line in [#"\frac{x}{\sum_i y_i}"#, #"\frac{x}{\prod_{i}^{n} y_i}"#] {
            let drawing = MathRenderer.drawing(line, size: 100, color: ink)
            let pixels = Pixels(Int(drawing.size.width), Int(drawing.size.height)) { drawing.draw(in: $0, at: .zero) }
            func count(_ y: Int) -> Int { (0..<pixels.width).filter { pixels[$0, y].alpha > 127 }.count }
            // The bar is the first row that is inked from side to side. Some rows below it must be empty.
            let bar = try XCTUnwrap((0..<pixels.height).first { Double(count($0)) > Double(pixels.width) * 0.85 }, line)
            XCTAssertTrue((bar..<bar + 25).contains { count($0) == 0 }, line)
        }
    }

    func testTheAxisGoesThroughAMinusSign() throws {
        let minus = MathRenderer.drawing("-", size: 200, color: ink)
        XCTAssertEqual(try XCTUnwrap(Pixels.ink(of: minus)).midY, minus.axis, accuracy: 3)
    }

    func testTheRelationIsWhereLinesCanMeet() throws {
        let drawing = MathRenderer.drawing("Tv = 0", size: 40, color: ink)
        let lead = MathRenderer.drawing("Tv", size: 40, color: ink)
        XCTAssertGreaterThan(try XCTUnwrap(drawing.relation), lead.size.width)
        XCTAssertNil(MathRenderer.drawing("Tv", size: 40, color: ink).relation)
    }

    /// A line that is split at its relation must look like one that is not.
    func testSplittingAtTheRelationKeepsTheSpacing() {
        for line in ["Tv = 0", #"a + b \cong c"#, #"V^* \in X"#, #"f(x) = -1"#] {
            let nodes = try? LaTeXParser.parse(line)
            let whole = try? MathInk(LaTeXWriter().write(nodes ?? []), isDisplay: true)
            let width = MathRenderer.drawing(line, size: 1000, color: ink, weight: 0).size.width
            XCTAssertEqual(width, (whole?.width ?? 0) * 1000, accuracy: 65, "SwiftMath leaves 0.06 em after a script, which a split line does without")
        }
    }

    // MARK: Color

    func testColorIsTheOneAskedFor() {
        let drawing = MathRenderer.drawing(#"\frac{\blacksquare\blacksquare}{\blacksquare}"#, size: 100, color: MathTint(0xFF6B4A))
        let pixels = Pixels(Int(drawing.size.width), Int(drawing.size.height)) { drawing.draw(in: $0, at: .zero) }
        let solid = (0..<pixels.height).flatMap { y in (0..<pixels.width).map { pixels[$0, y] } }.filter { $0.alpha == 255 }
        XCTAssertGreaterThan(solid.count, 500)
        XCTAssertTrue(solid.allSatisfy { abs($0.red - 0xFF) < 3 && abs($0.green - 0x6B) < 3 && abs($0.blue - 0x4A) < 3 })
    }

    func testDrawingLeavesTheContextAsItWas() {
        let drawing = MathRenderer.drawing(#"\sqrt{\frac{a}{b}}"#, size: 40, color: ink)
        _ = Pixels(200, 200) { context in
            let before = context.ctm
            drawing.draw(in: context, at: .zero)
            XCTAssertEqual(context.ctm, before)
        }
    }

    func testTintsComeFromAnyColor() {
        XCTAssertEqual(MathTint(MathTint(0xFF6B4A).cgColor), MathTint(0xFF6B4A))
        XCTAssertEqual(MathTint(CGColor(gray: 1, alpha: 1)).red, 1, accuracy: 0.01)
    }

    // MARK: Broken input

    func testBrokenLaTeXIsReadableText() throws {
        for line in Course.broken {
            let drawing = MathRenderer.drawing(line, size: 30, color: ink)
            XCTAssertTrue(drawing.isPlain, line)
            if !PlainMath.text(line).isEmpty { XCTAssertNotNil(Pixels.ink(of: drawing), line) }
        }
        XCTAssertEqual(MathRenderer.drawing("", size: 30, color: ink).size.width, 0, accuracy: 3)
    }

    /// Seeded, so a failure can be repeated. Runs with the typesetter's assertions on.
    func testNothingCrashes() {
        let words = [
            "x", "2", "+", "=", "-", ",", "(", ")", "[", "]", "|", "'", " ", "{", "}", "{", "}", "^", "_", "&", #"\\"#, #"\frac"#, #"\sqrt"#, #"\left("#, #"\right)"#, #"\left\{"#,
            #"\middle|"#, #"\right."#, #"\begin{pmatrix}"#, #"\end{pmatrix}"#, #"\begin{array}{c|c}"#, #"\end{array}"#, #"\begin{cases}"#, #"\end{cases}"#, #"\hline"#, #"\sum"#, #"\limits"#,
            #"\hat"#, #"\text{a b}"#, #"\operatorname"#, #"\mathbb"#, #"\underbrace"#, #"\overset"#, #"\xrightarrow"#, #"\not"#, #"\in"#, #"\big("#, "é", "中", "👋", "\u{301}", "$", "~", "%", "#",
            #"\,"#, #"\quad"#, #"\displaystyle"#, #"\mathrel"#, #"\phantom"#, #"\substack"#, #"\over"#, #"\bf"#, #"\prime"#, #"\cancel"#, #"\boxed"#, #"\pmod"#, #"\ker"#, #"\lim"#, #"\"#,
        ]
        var random = SplitMix(state: 55)
        var set = 0
        for index in 0..<4_000 * rounds {
            let line = (0..<Int.random(in: 1...14, using: &random)).map { _ in words.randomElement(using: &random)! }.joined()
            if !MathRenderer.drawing(line, size: 20, color: ink, isDisplay: index % 2 == 0).isPlain { set += 1 }
        }
        XCTAssertGreaterThan(set, 400, "too few lines got as far as the typesetter to mean anything")
    }

    /// Balanced nesting gets much further than random words.
    func testNestedConstructionsDoNotCrash() {
        var random = SplitMix(state: 7)
        func make(_ depth: Int) -> String {
            guard depth > 0 else { return ["x", "", "a+b", #"\lambda"#, "=", ",", #"\text{ok}"#, "1", "'", "V"].randomElement(using: &random)! }
            func part() -> String { make(Int.random(in: 0..<depth, using: &random)) }
            switch Int.random(in: 0..<14, using: &random) {
            case 0: return #"\frac{\#(part())}{\#(part())}"#
            case 1: return #"\left(\#(part())\right]"#
            case 2: return #"\left\{\#(part())\middle|\#(part())\right."#
            case 3: return #"\begin{pmatrix}\#(part())&\#(part())\\\#(part())\end{pmatrix}"#
            case 4: return #"\begin{array}{r|c}\#(part())&\#(part())\\\hline\#(part())\end{array}"#
            case 5: return #"{\#(part())}_{\#(part())}^{\#(part())}"#
            case 6: return #"\sum_{\#(part())}^{\#(part())}\#(part())"#
            case 7: return #"\underbrace{\#(part())}_{\#(part())}"#
            case 8: return #"\sqrt[\#(part())]{\#(part())}"#
            case 9: return #"\overset{\#(part())}{\#(part())}"#
            case 10: return #"\begin{cases}\#(part())&\#(part())\\\#(part())\end{cases}"#
            case 11: return #"\operatorname{\#(part())}\#(part())"#
            case 12: return #"\hat{\#(part())}\widehat{\#(part())}"#
            default: return part() + part()
            }
        }
        for index in 0..<1_500 * rounds {
            let line = make(5)
            let drawing = MathRenderer.drawing(line, size: 20, color: ink, isDisplay: index % 2 == 0)
            XCTAssertTrue(drawing.size.width.isFinite && drawing.size.height.isFinite && drawing.size.height < 20_000, line)
            _ = Pixels(60, 60) { drawing.draw(in: $0, at: .zero) }
        }
    }

    // MARK: Fonts

    /// The main thread may ask first. It then waits for the font once, which must stay short enough to go unnoticed.
    @MainActor
    func testTheFirstFormulaOnTheMainThreadIsMathToo() {
        XCTAssertFalse(MathEngine().formula(#"\ker T = 0"#, isDisplay: true).isPlain)
    }

    /// SwiftMath would stop the app.
    func testMissingFontsAreNoticed() {
        XCTAssertTrue(MathResources.isAvailable)
        XCTAssertFalse(MathResources.isAvailable(in: [nil, URL(fileURLWithPath: "/nowhere"), FileManager.default.temporaryDirectory]))
    }

    // MARK: Speed and threads

    func testANormalLineIsFast() {
        let clock = ContinuousClock()
        let slowest = (0..<40).map { index in
            clock.measure { _ = MathRenderer.drawing(#"(T - \lambda_{\#(index)} I)^{k} v = \sum_{j=0}^{k} \binom{k}{j} T^{j} v"#, size: 30, color: ink) }
        }.sorted()[36]
        #if DEBUG
        XCTAssertLessThan(slowest, .milliseconds(25))
        #else
        XCTAssertLessThan(slowest, .milliseconds(5))
        #endif
        let cached = clock.measure { for _ in 0..<1_000 { _ = MathRenderer.drawing("T v = 0", size: 30, color: ink) } }
        XCTAssertLessThan(cached, .milliseconds(100))
    }

    /// Lines at the limits of the parser. Nothing may take long, since others wait for the typesetter meanwhile.
    func testTheWorstLineIsBounded() {
        func nested(_ open: String, _ close: String, _ depth: Int) -> String {
            String(repeating: open, count: depth) + "x" + String(repeating: close, count: depth)
        }
        let matrix = #"\begin{pmatrix}"# + Array(repeating: Array(repeating: "a", count: 20).joined(separator: "&"), count: 20).joined(separator: #"\\"#) + #"\end{pmatrix}"#
        let pairs = [
            (#"\hat{"#, "}"), (#"\left("#, #"\right)"#), (#"\left\langle"#, #"\right\rangle"#), (#"\frac{1}{"#, "}"), (#"\sqrt["#, "]{y}"), (#"\underbrace{"#, "}"), ("x^{", "}"),
            (#"\begin{array}{c|c}a&"#, #"\end{array}"#), (#"\phantom{"#, "}"), (#"\overset{a}{"#, "}"), (#"\begin{cases}a\\"#, #"\end{cases}"#),
        ]
        let lines = [matrix, String(repeating: #"\sum_{i}^{n} "#, count: 300), String(repeating: "x^{y_z}", count: 500)]
            + pairs.flatMap { pair in [8, 14, 19, 29, 58].map { nested(pair.0, pair.1, $0) } }
        for line in lines {
            let time = ContinuousClock().measure { _ = MathRenderer.drawing(line, size: 20, color: ink) }
            XCTAssertLessThan(time, .milliseconds(400), "\(line.prefix(60)) of \(line.count)")
        }
    }

    func testAnyThreadMayAskAndDraw() async {
        await withTaskGroup(of: Bool.self) { group in
            for index in 0..<64 {
                group.addTask {
                    let drawing = MathRenderer.drawing(Course.lines[index % Course.lines.count] + (index % 3 == 0 ? "" : #"\;"#), size: 24, color: MathTint(0x2A1A2E))
                    return Pixels.ink(of: drawing) != nil
                }
            }
            for await isDrawn in group { XCTAssertTrue(isDrawn) }
        }
    }
}

/// A small random number generator that starts where it is told to.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
