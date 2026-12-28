import XCTest
@testable import WispVisuals

final class FormulaTests: XCTestCase {
    private func value(_ source: String, x: Double = 0) throws -> Double {
        try FormulaCompiler.number(Formula(source).node, over: ["x"], in: FormulaScope()).value(at: x, slots: [])
    }

    func testReadsFormulasTheWayTheyAreMeant() throws {
        let expected: [(String, Double)] = [
            ("1+2*3", 7), ("2^3^2", 512), ("-2^2", -4), ("(-2)^2", 4), ("2^-1", 0.5), ("2*-3", -6), ("1/2*4", 2), ("8/2/2", 2), ("--3", 3),
            ("2pi", 2 * .pi), ("e^0", 1), ("3!", 6), ("2^3!", 64), ("-3!", -6), ("2e3", 2000), ("2e", 2 * M_E), ("1.5e-2", 0.015), (".5", 0.5),
            ("sum(k,1,4,k)", 10), ("sum(k,1,4,k^2)", 30), ("sum(k,3,1,k)", 0), ("sum(i,1,3,sum(j,1,i,j))", 10), ("mod(-1,5)", 4), ("min(2,3)", 2),
            ("atan2(1,1)", .pi / 4), ("sin^2(1)", pow(sin(1), 2)), ("log(e)", 1), ("log10(1000)", 3), ("cbrt(-8)", -2), ("sqrt(16)", 4), ("0^0", 1),
            ("7−2·3", 1), ("π/π", 1), ("2**3", 8), ("5!", 120), ("sign(-3)", -1), ("abs(-3)", 3),
        ]
        for (source, result) in expected { XCTAssertEqual(try value(source), result, accuracy: 1e-12, source) }
    }

    func testMultipliesNeighbours() throws {
        for (source, result) in [("2x", 6.0), ("2x^2", 18), ("(x+1)(x-1)", 8), ("x(x+1)", 12), ("2sin(x)", 2 * sin(3)), ("1/2x", 1.5), ("3(x)", 9), ("xx", 9), ("-x^2", -9)] {
            XCTAssertEqual(try value(source, x: 3), result, accuracy: 1e-12, source)
        }
    }

    func testRefusesWhatIsNoFormula() {
        for source in ["", "1+", "(1", "1)", "sin", "sin()", "sin(1,2)", "atan2(1)", "2 3 4", "x=1", "1..2", "sin^-1(x)", "sum(k,1,2)", "sum(x,1,2,x)", "a;b", "\"a\"", "$x", "f'", "f''''(1)", "1,2", "(1,2)", "(1,2,3)", "system(1)", "x.y", "@put"] {
            XCTAssertThrowsError(try value(source), source)
        }
    }

    func testHasNoValueWhereThereIsNone() throws {
        for source in ["sqrt(-1)", "ln(0)", "ln(-1)", "0/0", "(-1)!", "1.5!", "asin(2)"] { XCTAssertTrue(try value(source).isNaN, source) }
        XCTAssertFalse(try value("1/x").isFinite)
    }

    func testRefusesWhatWouldTakeTooLong() {
        let deep = String(repeating: "(", count: 70) + "1" + String(repeating: ")", count: 70)
        let costly = "sum(i,1,99,sum(j,1,99,sum(k,1,99,i*j*k)))"
        for source in [deep, costly, "sum(k,1,1001,k)", String(repeating: "1+", count: 100) + "1"] { XCTAssertThrowsError(try value(source), source) }
    }

    func testDerivativesAgreeWithTheSlope() throws {
        let sources = [
            "x^3-2x", "sin(2x)", "cos(x)^2", "tan(x)", "exp(-x^2)", "ln(x)", "x^x", "2^x", "sqrt(x)", "1/x", "x/(1+x^2)", "atan(x)", "asin(x/3)", "acos(x/3)", "abs(x-3)",
            "sinh(x)*cosh(x)", "tanh(x)", "sum(k,0,5,x^k/k!)", "max(x,x^2)", "min(x,x^2)", "sec(x)+csc(x)+cot(x)", "cbrt(x)", "log2(x)*log10(x)", "atan2(x,2)", "x^0.5", "mod(x,5)", "x^(1/3)", "x^(-2/3)", "|x-3|*x",
        ]
        for source in sources {
            let slope = try slope(source)
            for x in [0.4, 1.3, 2.2] {
                let step = 1e-5
                let measured = try (value(source, x: x + step) - value(source, x: x - step)) / (2 * step)
                XCTAssertEqual(slope.value(at: x, slots: []), measured, accuracy: 1e-5 * max(1, abs(measured)), "\(source) at \(x)")
            }
        }
    }

    private func slope(_ source: String, order: Int = 1) throws -> Program {
        let scope = FormulaScope(meanings: ["f": .curve(try Formula(source).node, over: "x")])
        return try FormulaCompiler.number(.derivative("f", order: order, .name("x")), over: ["x"], in: scope)
    }

    // MARK: - Corners, roots and long sums

    func testThereIsNoSlopeAtACornerOrAJump() throws {
        let sources = [
            "abs(x)", "|x|+x", "max(x,0)", "min(x,0)", "max(x,-x)", "abs(sin(x))", "abs(x)+abs(-x)", "sqrt(x^2)", "floor(x)", "ceil(x)", "sign(x)", "round(x+0.5)", "mod(x,2)", "x^(2/3)", "cbrt(x)",
        ]
        for source in sources { XCTAssertFalse(try slope(source).value(at: 0, slots: []).isFinite, source) }
        for (source, left, right) in [("abs(x)", -1.0, 1.0), ("max(x,0)", 0, 1), ("floor(x)", 0, 0), ("abs(x^2-1)", 0, 0)] {
            XCTAssertEqual(try slope(source).value(at: -1e-9, slots: []), left, accuracy: 1e-6, source)
            XCTAssertEqual(try slope(source).value(at: 1e-9, slots: []), right, accuracy: 1e-6, source)
        }
    }

    /// A corner that is smoothed away by what stands around it is none.
    func testKnowsASlopeThatIsThereAllTheSame() throws {
        for (source, value) in [("x*abs(x)", 0.0), ("abs(x)^2", 0), ("max(x^2,0)", 0), ("abs(x)*x+3x", 3), ("abs(x+1)", 1), ("floor(x+0.5)", 0)] {
            XCTAssertEqual(try slope(source).value(at: 0, slots: []), value, accuracy: 1e-6, source)
        }
        XCTAssertTrue(try slope("x*abs(x)", order: 2).value(at: 0, slots: []).isNaN)
        XCTAssertEqual(try slope("x^2*abs(x)", order: 2).value(at: 0, slots: []), 0, accuracy: 1e-6)
    }

    func testOddRootsReachBelowZero() throws {
        for (source, x, result) in [("x^(1/3)", -8.0, -2.0), ("x^(2/3)", -8, 4), ("x^(-1/3)", -8, -0.5), ("x^(4/6)", -8, 4), ("x^(5/3)", -8, -32), ("(-8)^(1/3)", 0, -2), ("x^(2/3)", 8, 4)] {
            XCTAssertEqual(try value(source, x: x), result, accuracy: 1e-12, source)
        }
        for source in ["x^(1/2)", "x^(3/4)", "x^0.333", "x^(2/4)"] { XCTAssertTrue(try value(source, x: -8).isNaN, source) }
        XCTAssertEqual(try slope("x^(2/3)").value(at: -8, slots: []), -1.0 / 3, accuracy: 1e-9)
    }

    func testReadsBarsAsAnAbsoluteValue() throws {
        for (source, result) in [("|x|", 3.0), ("|x-1|/2", 2), ("2|x|", 6), ("||x|-5|", 2), ("|x|+|x+1|", 5), ("|x|^2", 9), ("x|x|", -9), ("|x||x|", 9), ("sqrt(|x|+1)", 2), ("-|x|", -3), ("|2x|", 6)] {
            XCTAssertEqual(try value(source, x: -3), result, accuracy: 1e-12, source)
        }
        for source in ["|x", "x|", "||", "|)x(|"] { XCTAssertThrowsError(try value(source), source) }
    }

    func testAddsUpAThousandTerms() throws {
        XCTAssertEqual(try value("sum(k,1,1000,k)"), 500_500)
        // The factorial of 200 is beyond all numbers, and the terms with it are nothing.
        XCTAssertEqual(try value("sum(k,0,200,x^k/k!)", x: 2), exp(2), accuracy: 1e-12)
        let scope = FormulaScope(meanings: ["n": .number(slot: 0)])
        let sum = try FormulaCompiler.number(Formula("sum(k,1,n,1/k)").node, in: scope)
        XCTAssertFalse(sum.isTooLong(slots: [1000]))
        XCTAssertTrue(sum.isTooLong(slots: [1001]) && sum.value(slots: [1001]).isNaN)
        let nested = try FormulaCompiler.number(Formula("sum(i,1,n,sum(j,1,n,sum(k,1,n,i*j*k)))").node, in: scope)
        XCTAssertTrue(nested.isTooLong(slots: [500]))
    }

    /// Partial sums go on from the one before, and that must not change them.
    func testPartialSumsAreTheSameOneByOneAndTogether() throws {
        for source in ["sum(k,1,x,1/k^2)", "sum(k,1,x,1/k)-ln(x)", "sum(k,0,x,sum(j,0,k,1/(j+1)))", "sum(k,1,x,x/k)"] {
            let program = try FormulaCompiler.number(Formula(source).node, over: ["x"], in: FormulaScope(), budget: .number)
            for places in [(1 ... 60).map(Double.init), [40, 3, 41, 7.5, 80, 1]] as [[Double]] {
                XCTAssertEqual(program.values(at: places, slots: []), places.map { program.value(at: $0, slots: []) }, source)
            }
        }
    }

    /// The third derivative of forty factors is refused, and quickly.
    func testALongDerivativeIsRefusedAtOnce() throws {
        let source = (1 ... 40).map { "(x-\($0))" }.joined()
        let start = ContinuousClock.now
        XCTAssertThrowsError(try slope(source, order: 3))
        XCTAssertLessThan(start.duration(to: .now), .milliseconds(150))
        XCTAssertNoThrow(try slope((1 ... 15).map { "(x-\($0))" }.joined()))
    }

    /// A line that is cut, doubled or mixed up must never bring Wisp down.
    func testSurvivesAnything() {
        var random = SeededRandom(seed: 7)
        let pieces = ["x", "y", "2", ".5", "e", "pi", "(", ")", "+", "-", "*", "/", "^", "!", ",", "'", "sin", "sum", "k", "f", " ", "=", "é", "√", "1e9", "²", "dot(", "atan2(", "|", "/3)"]
        for _ in 0 ..< 20_000 {
            let source = (0 ..< Int.random(in: 1 ... 14, using: &random)).map { _ in pieces.randomElement(using: &random) ?? "" }.joined()
            // Most of these are nonsense, and the only wrong answer is a crash.
            if let result = try? value(source, x: 0.5), result == 123_456_789 { XCTFail(source) }
        }
    }
}

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        let mixed = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
        return (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    }
}
