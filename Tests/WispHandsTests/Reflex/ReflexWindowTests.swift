import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

final class ReflexWindowTests: XCTestCase {
    private let frame = CGRect(x: 100, y: 50, width: 900, height: 700), area = CGRect(x: 100, y: 150, width: 900, height: 600)
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    private func trouble(_ others: [WindowOrder.Window], now: CGRect? = nil, below: [WindowOrder.Window] = [], clicked: CGPoint? = nil) -> ReflexRefusal? {
        let own = WindowOrder.Window(app: 5, layer: 0, frame: now ?? frame, number: 9)
        return ReflexWindow.trouble(number: 9, frame: frame, area: area, clickedAt: clicked, in: others + [own] + below, screens: [screen], without: 1)
    }

    private func window(_ x: Double, _ y: Double, _ width: Double, _ height: Double, app: pid_t = 7, layer: Int = 0, opacity: Double = 1) -> WindowOrder.Window {
        WindowOrder.Window(app: app, layer: layer, frame: CGRect(x: x, y: y, width: width, height: height), opacity: opacity, number: 3)
    }

    func testGoesOnAsLongAsItIsOnTop() {
        XCTAssertNil(trouble([]))
        XCTAssertNil(trouble([], below: [window(0, 0, 1512, 900)]))
        XCTAssertNil(trouble([window(200, 200, 300, 300, app: 1)]), "Wisp's own")
        XCTAssertNil(trouble([window(200, 200, 300, 300, opacity: 0)]))
        XCTAssertNil(trouble([window(980, 300, 500, 300)]), "it only touches the edge")
        XCTAssertNil(trouble([window(0, 0, 1512, 982, layer: 20)]), "the Dock's own, as large as the screen")
    }

    func testEndsWhenSomethingLiesOverIt() {
        XCTAssertEqual(trouble([window(200, 200, 300, 300)]), .covered)
        XCTAssertEqual(trouble([window(200, 200, 300, 300, app: 5)]), .covered, "another window of the same app")
        let notice = window(700, 160, 290, 80, layer: 25)
        XCTAssertNil(trouble([notice], clicked: CGPoint(x: 300, y: 300)), "a notice in the corner")
        XCTAssertEqual(trouble([notice], clicked: CGPoint(x: 800, y: 200)), .covered)
    }

    func testEndsWhenItMovesOrIsGone() {
        XCTAssertEqual(trouble([], now: frame.offsetBy(dx: 30, dy: 0)), .moved)
        XCTAssertEqual(ReflexWindow.trouble(number: 9, frame: frame, area: area, clickedAt: nil, in: [], screens: [], without: 1), .covered)
    }

    // MARK: - The person's mouse

    func testAMoveTakesTheMouseBackAndANudgeDoesNot() {
        let inside = CGPoint(x: 300, y: 300)
        var rule = MouseRule(area: area)
        XCTAssertFalse(rule.isTaken(at: inside, by: 1, isPress: false, now: 0))
        XCTAssertFalse(rule.isTaken(at: inside, by: 2, isPress: false, now: 0.5), "that was another one")
        XCTAssertFalse(rule.isTaken(at: CGPoint(x: 10, y: 10), by: 90, isPress: false, now: 0.51), "somewhere else")
        XCTAssertTrue(rule.isTaken(at: inside, by: 3, isPress: false, now: 0.52))
        XCTAssertFalse(rule.isTaken(at: inside, by: 30, isPress: false, now: 0.53), "once is enough")
        var other = MouseRule(area: area)
        XCTAssertTrue(other.isTaken(at: inside, by: 0, isPress: true, now: 0))
    }
}
