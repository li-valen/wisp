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
}
