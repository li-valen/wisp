import XCTest
@testable import Wisp

/// The companion rests by the pointer, but never on what was circled.
final class CompanionHomeTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    /// The ember with the dabs that go around it while Wisp thinks.
    private let reach: CGFloat = 25

    private func home(_ pointer: CGPoint, _ circled: [CGRect]) -> CGPoint { CompanionMotion.home(beside: pointer, in: screen, clearOf: circled) }

    private func assertFree(_ place: CGPoint, of circled: [CGRect], _ message: String) {
        let ember = CGRect(x: place.x - reach, y: place.y - reach, width: reach * 2, height: reach * 2)
        for area in circled { XCTAssertFalse(ember.intersects(area), "\(message): \(place) in \(area)") }
        XCTAssertTrue(screen.contains(ember), "\(message): \(place)")
    }

    func testWithoutAMarkOrAwayFromItNothingChanges() {
        let far = CGRect(x: 100, y: 100, width: 80, height: 60)
        for pointer in [CGPoint(x: 700, y: 500), CGPoint(x: 1500, y: 10), CGPoint(x: 3, y: 980)] {
            let usual = CompanionMotion.home(beside: pointer, in: screen)
            XCTAssertEqual(home(pointer, []), usual)
            XCTAssertEqual(home(pointer, [far]), usual)
        }
    }

    func testAfterALoopItRestsOutsideAndCloseBy() {
        let circled = [
            CGRect(x: 700, y: 500, width: 74, height: 30), CGRect(x: 600, y: 400, width: 260, height: 220), CGRect(x: 1430, y: 900, width: 70, height: 70),
            CGRect(x: 5, y: 5, width: 90, height: 60), CGRect(x: 300, y: 60, width: 900, height: 800),
        ]
        for area in circled {
            for pointer in [CGPoint(x: area.midX, y: area.maxY), CGPoint(x: area.minX, y: area.midY), CGPoint(x: area.maxX, y: area.midY), CGPoint(x: area.midX, y: area.minY)] {
                let place = home(pointer, [area])
                assertFree(place, of: [area], "\(pointer)")
                XCTAssertLessThan(hypot(place.x - pointer.x, place.y - pointer.y), max(area.width, area.height) / 2 + 90)
            }
        }
    }

    /// On a board of math the line above is the step before.
    func testItRestsBesideASmallMarkAndNotOnTheLineAbove() {
        let line = CGRect(x: 900, y: 500, width: 78, height: 38)
        for pointer in [CGPoint(x: line.midX, y: line.maxY), CGPoint(x: line.minX, y: line.midY), CGPoint(x: line.maxX, y: line.midY)] {
            let place = home(pointer, [line])
            XCTAssertTrue(place.x > line.maxX || place.x < line.minX, "\(place)")
            XCTAssertLessThan(abs(place.y - line.midY), 30, "\(place)")
        }
    }

    func testItStaysOffEveryMark() {
        let circled = [CGRect(x: 600, y: 400, width: 120, height: 60), CGRect(x: 600, y: 470, width: 120, height: 60), CGRect(x: 730, y: 400, width: 100, height: 130)]
        for area in circled { assertFree(home(CGPoint(x: area.midX, y: area.maxY), circled), of: circled, "\(area)") }
    }

    func testWithoutAnyRoomItStaysByThePointer() {
        let pointer = CGPoint(x: 700, y: 500)
        XCTAssertEqual(home(pointer, [screen]), CompanionMotion.home(beside: pointer, in: screen))
    }
}
