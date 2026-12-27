import AppKit
import SwiftUI
import XCTest
@testable import Wisp

/// Where the slip hangs, and what a click on it does. Its window is made but never shown.
@MainActor
final class HandoverSlipTests: XCTestCase {
    private func point(_ x: Double, _ y: Double, _ label: String = "Share") -> ShownMark {
        ShownMark(label: label, area: CGRect(x: x - 36, y: y - 36, width: 72, height: 72), kind: .point)
    }

    private func place(_ marks: [ShownMark], clearOf others: [CGRect] = []) throws -> CGRect {
        try XCTUnwrap(SlipPlacement.frame(for: marks, on: TwoDisplays.all, clearOf: others))
    }

    func testItHangsRightUnderTheLabelOfTheCompanion() throws {
        let slip = try place([point(700, 500)])
        let perch = Perch(target: CGPoint(x: 700, y: 500), label: "Share", screen: TwoDisplays.laptop.frame)
        let label = SlipPlacement.label(of: perch)
        XCTAssertEqual(label.midY, perch.center.y, accuracy: 1)
        XCTAssertEqual(slip.minX, label.minX, accuracy: 1)
        XCTAssertLessThan(slip.maxY, label.minY)
        XCTAssertLessThan(label.minY - slip.maxY, 10)
    }

    func testItIsNeverCutOffAndNeverOnWhatIsShown() throws {
        for display in TwoDisplays.all {
            for x in stride(from: display.frame.minX + 1, to: display.frame.maxX, by: 47) {
                for y in stride(from: display.frame.minY + 1, to: display.frame.maxY, by: 41) {
                    for label in ["OK", "The button that exports the whole document with all its pages as one PDF file"] {
                        let mark = point(x, y, label)
                        let slip = try place([mark])
                        XCTAssertTrue(display.visibleFrame.contains(slip), "\(label) at \(x) \(y): \(slip)")
                        XCTAssertFalse(slip.contains(CGPoint(x: x, y: y)), "\(x) \(y)")
                        let perch = Perch(target: CGPoint(x: x, y: y), label: label, screen: display.frame)
                        XCTAssertFalse(slip.intersects(SlipPlacement.label(of: perch)), "\(label) at \(x) \(y)")
                    }
                    let circle = ShownMark(label: "", area: CGRect(x: x - 60, y: y - 50, width: 120, height: 100), kind: .mark)
                    XCTAssertTrue(display.visibleFrame.contains(try place([circle])))
                }
            }
        }
    }

    func testItStaysOffOtherMarksAndBoardsIfThereIsRoom() throws {
        let free = try place([point(700, 500)])
        let board = free.insetBy(dx: -20, dy: -4)
        XCTAssertFalse(try place([point(700, 500)], clearOf: [board]).intersects(board))
        let other = ShownMark(label: "", area: free, kind: .mark)
        XCTAssertFalse(try place([other, point(700, 500)]).intersects(free))
    }

    func testItHangsAtTheLastPlaceThatWasPointedAtOrElseAtTheLastMark() throws {
        let marks = [300.0, 900].map { ShownMark(label: "", area: CGRect(x: $0, y: 400, width: 100, height: 100), kind: .mark) }
        XCTAssertEqual(try place(marks), try place([marks[1]]))
        XCTAssertEqual(try place([point(500, 700)] + marks), try place([point(500, 700)]))
        XCTAssertNil(SlipPlacement.frame(for: [], on: TwoDisplays.all, clearOf: []))
        XCTAssertNil(SlipPlacement.frame(for: marks, on: [TwoDisplays.monitor], clearOf: []), "Its display is gone")
    }

    // MARK: The window

    func testItsWindowTakesClicksAndNeverTheKeyboard() {
        let frame = CGRect(origin: CGPoint(x: 300, y: 300), size: HandoverSlip.size)
        let panel = SlipWindow.panel(at: frame, onClick: {})
        XCTAssertEqual(panel.frame, frame)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertGreaterThan(panel.level, .marks)
        XCTAssertFalse(panel.isVisible)
        panel.close()
    }

    func testAClickCountsWhenItEndsOnTheSlip() async throws {
        var clicks = 0
        let stage = SlipStage { clicks += 1 }
        stage.setFrameSize(HandoverSlip.size)
        XCTAssertTrue(stage.acceptsFirstMouse(for: nil), "The first click counts, although another app is in front")
        XCTAssertIdentical(stage.hitTest(CGPoint(x: 20, y: 15)), stage)
        let inside = try event(at: CGPoint(x: 20, y: 15)), outside = try event(at: CGPoint(x: 20, y: 200))
        stage.mouseDown(with: inside)
        stage.mouseUp(with: outside)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(clicks, 0)
        stage.mouseDown(with: inside)
        stage.mouseUp(with: inside)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(clicks, 1)
        XCTAssertEqual(stage.accessibilityLabel(), "Do it for me")
        XCTAssertEqual(stage.accessibilityRole(), .button)
        XCTAssertTrue(stage.accessibilityPerformPress())
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(clicks, 2)
    }

    private func event(at place: CGPoint) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: place, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1
        ))
    }
}
