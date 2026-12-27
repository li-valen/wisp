@testable import LiveWatchCore
import XCTest

final class ChangeAreasTests: XCTestCase {
    func testAreasWithinTheGapBecomeOnePlace() {
        let (left, right, far) = (area(0, 0, 10, 10), area(40, 0, 10, 10), area(200, 0, 10, 10))
        XCTAssertEqual(ChangeAreas.grouped([left, right, far], gap: 31).map(\.width), [50, 10])
        XCTAssertEqual(ChangeAreas.grouped([left, right, far], gap: 30).count, 3)
        XCTAssertEqual(ChangeAreas.grouped([], gap: 30), [])
    }

    func testAPlaceThatHasGrownReachesFurther() {
        // The last one touches only the tall one. Together they are next to the first.
        let (first, tall, last) = (area(0, 90, 10, 10), area(60, 0, 10, 100), area(30, 0, 25, 10))
        XCTAssertEqual(ChangeAreas.grouped([first, tall, last], gap: 21), [area(0, 0, 70, 100)])
    }

    func testJoiningTakesInAsLittleAsPossible() {
        let areas = [area(0, 0, 10, 10), area(12, 0, 10, 10), area(300, 300, 50, 50), area(2, 2, 3, 3)]
        XCTAssertEqual(ChangeAreas.joined(areas, to: 2), [area(300, 300, 50, 50), area(0, 0, 22, 10)])
        XCTAssertEqual(ChangeAreas.joined(areas).count, 3, "only the one inside another is left out")
    }
}

private func area(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> PixelRect {
    PixelRect(x: x, y: y, width: width, height: height)
}
