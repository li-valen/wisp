import XCTest
@testable import WispPlots

final class AxisTicksTests: XCTestCase {
    /// As they are written, without math marks.
    private func texts(_ range: ClosedRange<Double>, _ length: CGFloat = 584, isUpright: Bool = false) -> [String] {
        AxisTicks(range, length: length, isUpright: isUpright).ticks.map(\.text)
    }

    func testUsesRoundNumbers() {
        XCTAssertEqual(texts(-3 ... 3), ["−3", "−2", "−1", "0", "1", "2", "3"])
        XCTAssertEqual(texts(-1 ... 9, 333, isUpright: true), ["0", "2", "4", "6", "8"])
        XCTAssertEqual(texts(0.13 ... 0.47), ["0.15", "0.2", "0.25", "0.3", "0.35", "0.4", "0.45"])
        XCTAssertEqual(texts(90 ... 113), ["90", "95", "100", "105", "110"])
    }

    func testWritesLargeAndSmallNumbersShort() {
        XCTAssertEqual(texts(0 ... 40000).last, "40,000")
        XCTAssertEqual(texts(1990 ... 2030)[2], "2000")
        XCTAssertTrue(texts(-1e6 ... 1e6).contains("$5\\cdot 10^{5}$"))
        XCTAssertTrue(texts(-1e6 ... 1e6).contains("$-10^{6}$"))
        XCTAssertTrue(texts(0 ... 1e-4).contains("$2\\cdot 10^{-5}$"))
        XCTAssertTrue(texts(0 ... 0.01).contains("0.002"))
        // Far from zero, all digits count.
        XCTAssertTrue(texts(1 ... 1.0004).contains("1.0002"))
        XCTAssertTrue(texts(999_990 ... 1_000_010).contains("1,000,005"))
    }

    func testCountsInPiWhereTheRangeDoes() {
        XCTAssertEqual(texts(-2 * .pi ... 2 * .pi), ["$-2\\pi$", "$-3\\pi/2$", "$-\\pi$", "$-\\pi/2$", "0", "$\\pi/2$", "$\\pi$", "$3\\pi/2$", "$2\\pi$"])
        XCTAssertEqual(texts(0 ... 6.28).last, "$3\\pi/2$")
        XCTAssertEqual(texts(-.pi / 2 ... .pi / 2), ["$-\\pi/2$", "$-\\pi/4$", "0", "$\\pi/4$", "$\\pi/2$"])
        XCTAssertEqual(texts(-20 * .pi ... 20 * .pi).last, "$20\\pi$")
        for range in [-7.0 ... 7, 0 ... 11, 0 ... 22, -3 ... 3, 0 ... 355] { XCTAssertFalse(texts(range).contains { $0.contains("pi") }, "\(range)") }
    }

    func testNeverHasTooManyOrNone() {
        for size in stride(from: -5.0, through: 6, by: 0.37) {
            for start in [0, -0.5, 3.3] {
                for (length, isUpright) in [(584.0, false), (333, true), (150, true), (260, false)] {
                    let span = pow(10, size)
                    let ticks = AxisTicks(start * span ... (start + 1) * span, length: length, isUpright: isUpright)
                    XCTAssertTrue((1 ... 14).contains(ticks.ticks.count), "\(ticks.ticks.count) from \(start * span) over \(span)")
                    XCTAssertEqual(Set(ticks.ticks.map(\.text)).count, ticks.ticks.count, "\(ticks.ticks.map(\.text))")
                }
            }
        }
    }

    /// Far out, every number is close to a quarter of pi. Taken for one, an axis had millions of numbers and Wisp stood still.
    func testLargeRangesNeverCountInPi() {
        for range in [2.07e9 + 0.3 ... 8.25e9 + 0.7, -2.79e10 - 0.4 ... 3.77e11 + 0.5, 0 ... 1e30, -4e8 - 0.1 ... 4e8 + 0.1] {
            let ticks = AxisTicks(range, length: 333, isUpright: true)
            XCTAssertTrue((1 ... 14).contains(ticks.ticks.count), "\(ticks.ticks.count) in \(range)")
            XCTAssertFalse(ticks.ticks.contains { $0.text.contains("pi") })
        }
    }

    func testNumbersNeverTouchEachOther() {
        for size in stride(from: -5.0, through: 6, by: 0.21) {
            let ticks = AxisTicks(-pow(10, size) ... pow(10, size) * 1.7, length: 584, isUpright: false)
            let frames = ticks.ticks.map { tick in (tick.value - ticks.range.lowerBound) / (ticks.range.upperBound - ticks.range.lowerBound) * 584 - tick.words.size.width / 2 ... (tick.value - ticks.range.lowerBound) / (ticks.range.upperBound - ticks.range.lowerBound) * 584 + tick.words.size.width / 2 }
            for (first, second) in zip(frames, frames.dropFirst()) { XCTAssertGreaterThan(second.lowerBound - first.upperBound, 8) }
        }
    }
}
