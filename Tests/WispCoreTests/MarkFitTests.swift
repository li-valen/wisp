import CoreGraphics
import XCTest
@testable import WispCore

/// Whether a ring or frame finds the control that Claude meant, and leaves everything else alone.
final class MarkFitTests: XCTestCase {
    private let window = CGRect(x: 0, y: 0, width: 1200, height: 800)
    private let share = CGRect(x: 1000, y: 40, width: 84, height: 28)

    private func fit(_ controls: CGRect...) -> MarkFit { MarkFit(controls: controls, window: window) }

    func testAGuessTwelvePointsOffFindsItsButton() {
        for (dx, dy) in [(12.0, 0.0), (0, 12), (-12, 0), (0, -12), (8, -8)] {
            XCTAssertEqual(fit(share).control(for: share.offsetBy(dx: dx, dy: dy)), share, "\(dx) \(dy)")
        }
        let icon = CGRect(x: 300, y: 40, width: 24, height: 24)
        XCTAssertEqual(fit(icon).control(for: icon.offsetBy(dx: 12, dy: 0)), icon)
        XCTAssertEqual(fit(icon).control(for: icon.insetBy(dx: -10, dy: -10).offsetBy(dx: 6, dy: 4)), icon, "Claude likes to ring with some air")
    }

    func testAGuessSixtyPointsOffStaysWhereItIs() {
        for (dx, dy) in [(60.0, 0.0), (0, 60), (-60, 0), (84, 28)] { XCTAssertNil(fit(share).control(for: share.offsetBy(dx: dx, dy: dy))) }
    }

    func testBetweenTwoThatAreEquallyNearNeitherCounts() {
        let (left, right) = (CGRect(x: 300, y: 40, width: 24, height: 24), CGRect(x: 328, y: 40, width: 24, height: 24))
        XCTAssertNil(fit(left, right).control(for: left.offsetBy(dx: 14, dy: 0)))
        XCTAssertEqual(fit(left, right).control(for: left.offsetBy(dx: 9, dy: 0)), left)
        XCTAssertEqual(fit(right, left).control(for: right.offsetBy(dx: -9, dy: 0)), right)
        XCTAssertEqual(fit(left, left).control(for: left.offsetBy(dx: 5, dy: 0)), left, "The same place twice is one place")
    }

    func testAFrameAroundSeveralControlsIsNoneOfThem() {
        let bar = (0 ..< 5).map { CGRect(x: 300 + CGFloat($0) * 28, y: 40, width: 24, height: 24) }
        for count in 2 ... 5 {
            XCTAssertNil(MarkFit(controls: bar, window: window).control(for: CGRect(x: 300, y: 40, width: CGFloat(count) * 28 - 4, height: 24)), "\(count)")
        }
        let rows = (0 ..< 3).map { CGRect(x: 20, y: 100 + CGFloat($0) * 24, width: 200, height: 24) }
        XCTAssertNil(MarkFit(controls: rows, window: window).control(for: CGRect(x: 20, y: 100, width: 200, height: 72)))
    }

    /// Plain text is in no list, so a ring around it must not jump to the control that holds it or stands beside it.
    func testTextInAControlOrBesideItIsLeftAlone() {
        let page = CGRect(x: 300, y: 100, width: 500, height: 400), field = CGRect(x: 100, y: 118, width: 200, height: 24)
        XCTAssertNil(fit(page).control(for: CGRect(x: 420, y: 240, width: 60, height: 18)), "a word on a page")
        XCTAssertNil(fit(field).control(for: CGRect(x: 100, y: 100, width: 80, height: 15)), "the name above a field")
        XCTAssertNil(fit(share).control(for: CGRect(x: 950, y: 44, width: 46, height: 18)), "the word before a button")
    }

    func testTheOneOfItsSizeIsMeant() {
        let row = CGRect(x: 100, y: 200, width: 300, height: 30), link = CGRect(x: 120, y: 205, width: 90, height: 20)
        XCTAssertEqual(fit(row, link).control(for: link.offsetBy(dx: 4, dy: 3)), link)
        XCTAssertEqual(fit(row, link).control(for: row.offsetBy(dx: 4, dy: -6)), row)
    }

    func testAControlThatFillsAThirdOfTheWindowIsNoTarget() {
        let half = CGRect(x: 0, y: 0, width: 600, height: 800), third = CGRect(x: 0, y: 0, width: 380, height: 800)
        XCTAssertNil(fit(half).control(for: half.offsetBy(dx: 4, dy: 4)))
        XCTAssertEqual(fit(third).control(for: third.offsetBy(dx: 4, dy: 4)), third)
        XCTAssertEqual(MarkFit(controls: [half], window: nil).control(for: half), half, "How large the window is, nobody said")
    }

    func testWithoutAListNothingChanges() {
        XCTAssertNil(MarkFit.nothing.control(for: share))
        XCTAssertEqual(MarkFit.nothing.spot(for: CGPoint(x: 5, y: 6)), CGPoint(x: 5, y: 6))
    }

    // MARK: Pins and points

    func testAPinGoesToTheMiddleOfItsButton() {
        let icon = CGRect(x: 300, y: 40, width: 24, height: 24)
        XCTAssertEqual(fit(icon).spot(for: CGPoint(x: 303, y: 60)), CGPoint(x: 312, y: 52))
        XCTAssertEqual(fit(icon).spot(for: CGPoint(x: 330, y: 60)), CGPoint(x: 330, y: 60), "It may be about the text beside it")
    }

    func testAlongALongControlItStaysWhereItWasPut() {
        let row = CGRect(x: 100, y: 200, width: 300, height: 30), page = CGRect(x: 300, y: 300, width: 400, height: 300)
        XCTAssertEqual(fit(row, page).spot(for: CGPoint(x: 140, y: 206)), CGPoint(x: 140, y: 215))
        XCTAssertEqual(fit(row, page).spot(for: CGPoint(x: 310, y: 306)), CGPoint(x: 310, y: 306), "a word on a page")
    }

    func testItTakesNoTime() {
        let many = MarkFit(controls: (0 ..< 80).map { CGRect(x: 20, y: CGFloat($0) * 9, width: 200, height: 9) }, window: window)
        let time = ContinuousClock().measure { for _ in 0 ..< 200 { _ = many.control(for: CGRect(x: 24, y: 300, width: 190, height: 11)) } }
        XCTAssertLessThan(time / 200, .milliseconds(1))
    }
}
