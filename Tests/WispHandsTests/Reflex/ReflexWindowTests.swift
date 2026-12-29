import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

final class ReflexWindowTests: XCTestCase {
    private let frame = CGRect(x: 100, y: 50, width: 900, height: 700), area = CGRect(x: 100, y: 150, width: 900, height: 600)
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    private func trouble(_ others: [WindowOrder.Window], now: CGRect? = nil, below: [WindowOrder.Window] = [], clicked: CGPoint? = nil, getsIt: pid_t? = 7, front: pid_t? = 5) -> ReflexRefusal? {
        let own = WindowOrder.Window(app: 5, layer: 0, frame: now ?? frame, number: 9)
        let around = ReflexWindow.surroundings(number: 9, frame: frame, area: area, in: others + [own] + below, screens: [screen], without: 1, front: front)
        return around.refusal ?? clicked.flatMap { around.floats(over: $0) && getsIt != 5 ? .covered : nil }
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

    /// An app around the camera of the Mac has an invisible window of 640 x 210 points, and clicks go through nearly all of it.
    func testAWindowThatLetsClicksThroughIsNotInTheWay() {
        let notch = window(300, 0, 640, 210, layer: 27), place = CGPoint(x: 500, y: 180)
        XCTAssertNil(trouble([notch], clicked: place, getsIt: 5), "the click reaches the app below")
        XCTAssertEqual(trouble([notch], clicked: place, getsIt: 7), .covered)
        XCTAssertEqual(trouble([notch], clicked: place, getsIt: nil), .covered, "nobody knows")
        XCTAssertEqual(trouble([window(200, 100, 640, 210)], clicked: place, getsIt: 5), .covered, "an ordinary window is always in the way")
    }

    func testEndsWhenItMovesOrIsGone() {
        XCTAssertEqual(trouble([], now: frame.offsetBy(dx: 30, dy: 0)), .moved)
        XCTAssertEqual(ReflexWindow.surroundings(number: 9, frame: frame, area: area, in: [], screens: [], without: 1, front: 5).refusal, .covered)
    }

    /// Command and Tab to a chat that stands beside it: nothing lies over the window, and the next letters would go to the chat.
    func testEndsWhenAnotherAppGetsTheKeys() {
        let chat = window(1010, 50, 400, 700)
        XCTAssertEqual(trouble([chat], front: 7), .notInFront)
        XCTAssertNil(trouble([chat], front: 5))
        XCTAssertNil(trouble([], front: nil), "Wisp itself")
    }

    func testAnotherSiteIsAnotherHost() {
        XCTAssertTrue(ReflexWindow.isOtherSite("https://ads.example/win", than: "https://game.example/aim"))
        XCTAssertFalse(ReflexWindow.isOtherSite("https://game.example/aim/2", than: "https://game.example/aim"))
        XCTAssertFalse(ReflexWindow.isOtherSite("", than: "https://game.example/aim"), "nobody says")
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
