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
        for source in ["sqrt(-1)", "ln(0)", "ln(-1)", "0/0", "(-1)!", "1.5!", "asin(2)", "sum(k,1,1000,k)"] { XCTAssertTrue(try value(source).isNaN, source) }
        XCTAssertFalse(try value("1/x").isFinite)
    }

    func testRefusesWhatWouldTakeTooLong() {
        let deep = String(repeating: "(", count: 70) + "1" + String(repeating: ")", count: 70)
        let costly = "sum(i,1,99,sum(j,1,99,sum(k,1,99,i*j*k)))"
        for source in [deep, costly, String(repeating: "1+", count: 100) + "1"] { XCTAssertThrowsError(try value(source), source) }
    }

    func testDerivativesAgreeWithTheSlope() throws {
        let sources = [
            "x^3-2x", "sin(2x)", "cos(x)^2", "tan(x)", "exp(-x^2)", "ln(x)", "x^x", "2^x", "sqrt(x)", "1/x", "x/(1+x^2)", "atan(x)", "asin(x/3)", "acos(x/3)", "abs(x-3)",
            "sinh(x)*cosh(x)", "tanh(x)", "sum(k,0,5,x^k/k!)", "max(x,x^2)", "min(x,x^2)", "sec(x)+csc(x)+cot(x)", "cbrt(x)", "log2(x)*log10(x)", "atan2(x,2)", "x^0.5", "mod(x,5)",
        ]
        for source in sources {
            let slope = try FormulaCompiler.number(Formula(source).node.derivative(by: "x"), over: ["x"], in: FormulaScope())
            for x in [0.4, 1.3, 2.2] {
                let step = 1e-5
                let measured = try (value(source, x: x + step) - value(source, x: x - step)) / (2 * step)
                XCTAssertEqual(slope.value(at: x, slots: []), measured, accuracy: 1e-5 * max(1, abs(measured)), "\(source) at \(x)")
            }
        }
    }

    func testReadsBarsAsAnAbsoluteValue() throws {
        for (source, result) in [("|x|", 3.0), ("|x-1|/2", 2), ("2|x|", 6), ("||x|-5|", 2), ("|x|+|x+1|", 5), ("|x|^2", 9), ("x|x|", -9), ("|x||x|", 9), ("sqrt(|x|+1)", 2), ("-|x|", -3), ("|2x|", 6)] {
            XCTAssertEqual(try value(source, x: -3), result, accuracy: 1e-12, source)
        }
        for source in ["|x", "x|", "||", "|)x(|"] { XCTAssertThrowsError(try value(source), source) }
    }

    /// A line that is cut, doubled or mixed up must never bring Wisp down.
    func testSurvivesAnything() {
        var random = SeededRandom(seed: 7)
        let pieces = ["x", "y", "2", ".5", "e", "pi", "(", ")", "+", "-", "*", "/", "^", "!", ",", "'", "sin", "sum", "k", "f", " ", "=", "é", "√", "1e9", "²", "dot(", "atan2("]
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
