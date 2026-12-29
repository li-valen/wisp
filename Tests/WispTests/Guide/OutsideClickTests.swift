import AppKit
import XCTest
@testable import Wisp

/// What is taken from a click in another app. The events are made here, and none is ever posted.
@MainActor
final class OutsideClickTests: XCTestCase {
    private func click(_ type: NSEvent.EventType, count: Int = 1) throws -> OutsideClick? {
        OutsideClick(try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: 40, y: 950), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: count, pressure: 1
        )))
    }

    func testAClickSaysWhereItWas() throws {
        XCTAssertEqual(try click(.leftMouseDown), OutsideClick(isDown: true, place: CGPoint(x: 40, y: 950), count: 1, isRight: false))
        XCTAssertEqual(try click(.leftMouseUp, count: 2), OutsideClick(isDown: false, place: CGPoint(x: 40, y: 950), count: 2, isRight: false))
        XCTAssertEqual(try click(.rightMouseDown)?.isRight, true)
    }

    func testAMoveIsNoClick() throws { XCTAssertNil(try click(.mouseMoved)) }

    // MARK: Whose window it was in

    private func window(_ app: pid_t, _ frame: CGRect, opacity: Double = 1) -> [String: Any] {
        [kCGWindowOwnerPID as String: app, kCGWindowBounds as String: frame.dictionaryRepresentation, kCGWindowAlpha as String: opacity]
    }

    /// The window of the guide is that of 100. 200 is another app, 300 is a part of macOS, and Wisp's marks lie over all of it.
    func testTheWindowOnTopSaysWhoseClickItWas() {
        let all = CGRect(x: 0, y: 0, width: 1000, height: 800), menu = CGRect(x: 100, y: 20, width: 200, height: 200), place = CGPoint(x: 150, y: 100)
        func isOfAnother(_ windows: [String: Any]..., at place: CGPoint = place) -> Bool { FrontWindow.isOfAnother(place, than: 100, in: windows) { $0 != 300 } }
        XCTAssertFalse(isOfAnother(window(100, all), window(200, all)))
        XCTAssertTrue(isOfAnother(window(200, all), window(100, all)))
        XCTAssertFalse(isOfAnother(window(100, menu), window(200, all)), "A menu can hang over the window of another app")
        XCTAssertTrue(isOfAnother(window(100, menu), window(200, all), at: CGPoint(x: 600, y: 600)))
        XCTAssertFalse(isOfAnother(window(300, menu), window(100, all)), "An Open panel has a process of its own")
        XCTAssertFalse(isOfAnother(window(getpid(), all), window(100, all)))
        XCTAssertFalse(isOfAnother(window(200, all, opacity: 0), window(100, all)))
        XCTAssertFalse(isOfAnother(), "When in doubt it counts")
    }
}
