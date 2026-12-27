import AppKit
import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Where the slip hangs, and what a click on it does. Its window is made but never shown.
@MainActor
final class HandoverSlipTests: XCTestCase {
    private func point(_ x: Double, _ y: Double, _ label: String = "Share") -> ShownMark {
        ShownMark(label: label, area: CGRect(x: x - 36, y: y - 36, width: 72, height: 72), kind: .point)
    }

    /// The pointer is out of the way unless a test is about it.
    nonisolated private static let farAway = CGPoint(x: -9000, y: -9000)

    private func place(_ marks: [ShownMark], clearOf others: [CGRect] = [], pointer: CGPoint = farAway) throws -> CGRect {
        try XCTUnwrap(SlipPlacement.frame(for: marks, on: TwoDisplays.all, clearOf: others, pointer: pointer))
    }

    func testItHangsRightUnderTheLabelOfTheCompanion() throws {
        let slip = try place([point(700, 500)])
        let perch = Perch(target: CGPoint(x: 700, y: 500), label: "Share", screen: TwoDisplays.laptop.frame)
        let label = SlipPlacement.label(of: perch)
        XCTAssertEqual(label.midY, perch.center.y, accuracy: 1)
        XCTAssertEqual(slip.minX + HandoverSlip.edges.left, label.minX, accuracy: 1)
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

    /// The next click is meant for the app, wherever the pointer rests. That includes the companion beside it.
    func testItIsNeverUnderThePointerNorUnderTheCompanionBesideIt() throws {
        let display = TwoDisplays.laptop
        var (asked, missing, covering) = (0, 0, 0)
        for x in stride(from: display.frame.minX + 1, to: display.frame.maxX, by: 97) {
            for y in stride(from: display.frame.minY + 1, to: display.frame.maxY, by: 83) {
                let circle = ShownMark(label: "", area: CGRect(x: x - 60, y: y - 50, width: 120, height: 100), kind: .mark)
                for mark in [point(x, y), circle] {
                    let usual = try place([mark])
                    let spots = [CGPoint(x: usual.midX, y: usual.midY), CGPoint(x: usual.minX + 2, y: usual.maxY - 2), CGPoint(x: x, y: y)]
                    for pointer in spots {
                        asked += 1
                        guard let slip = SlipPlacement.frame(for: [mark], on: TwoDisplays.all, clearOf: [], pointer: pointer) else {
                            missing += 1
                            continue
                        }
                        XCTAssertFalse(slip.insetBy(dx: -40, dy: -40).contains(pointer), "\(pointer) is under \(slip)")
                        let ember = CGRect(
                            center: CGRect(origin: CompanionMotion.home(beside: pointer, in: display.frame), size: .zero),
                            size: CompanionMetrics.emberSize
                        )
                        XCTAssertFalse(slip.intersects(ember), "\(pointer)")
                        XCTAssertTrue(display.visibleFrame.contains(slip))
                        guard mark.kind == .point else { continue }
                        let button = CGRect(x: x - 40, y: y - 13, width: 80, height: 26)
                        if slip.intersects(button) { covering += 1 }
                    }
                }
            }
        }
        XCTAssertLessThan(Double(missing), Double(asked) * 0.02, "\(missing) of \(asked) have no slip at all")
        XCTAssertEqual(covering, 0, "The slip covers what it is about")
    }

    func testTheOutermostPixelsBelongToTheirDisplay() throws {
        let laptop = TwoDisplays.laptop
        for corner in [CGPoint(x: 0, y: 0), CGPoint(x: 1600, y: 0), CGPoint(x: 0, y: 1039), CGPoint(x: 1600, y: 1039)] {
            let spot = CoordinateMapper.globalPoint(x: corner.x, y: corner.y, image: TwoDisplays.laptopPicture, displayFrame: laptop.frame)
            XCTAssertTrue(laptop.visibleFrame.contains(try place([point(spot.x, spot.y)])), "\(corner)")
        }
    }

    func testItStaysOffOtherMarksAndBoardsIfThereIsRoom() throws {
        let free = try place([point(700, 500)])
        let board = free.insetBy(dx: -20, dy: -4)
        XCTAssertFalse(try place([point(700, 500)], clearOf: [board]).intersects(board))
        let other = ShownMark(label: "", area: free.insetBy(dx: -36, dy: -36), kind: .mark)
        XCTAssertFalse(try place([other, point(700, 500)]).intersects(free))
    }

    /// The canvas puts a label on any side of its mark, wherever the screen is quiet.
    func testItNeverHidesInk() throws {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.handover.canAct = { true }
        let marks = [
            "@circle 1475 20 90 30 \"Export\" s2", "@circle 800 450 90 30 \"Export as a PDF file with all pages\"",
            "@box 20 900 300 80 \"Tools\"", "@step 1 700 500 \"File\"\n@step 2 720 540 \"Share\"\n@step 3 740 580 \"Export\"",
            "@arrow 300 300 500 500 \"From here to there\"", "@point 640 312 \"Share\"\n@circle 660 330 200 50 \"Or here\"",
            "@circle 800 860 90 30 \"Low\" s2", "@circle 2 2 60 30 \"Menu\"",
        ]
        for mark in marks {
            _ = drawings.begin(question: "How do I export this?", on: TwoDisplays.pictures(), isDrawing: true)
            _ = drawings.words(in: mark + "\nSo.\n") + drawings.finish()
            drawings.handover.answered("So.")
            drawings.voiceEnded()
            let slip = try XCTUnwrap(drawings.handover.slip, mark)
            let ink = drawings.screens.compactMap(MarkInk.init).map { $0.covered(in: slip) }.reduce(0, +)
            XCTAssertEqual(ink, 0, "\(mark): \(slip)")
            XCTAssertTrue(TwoDisplays.all.contains { $0.visibleFrame.contains(slip) }, mark)
        }
    }

    func testItHangsAtTheLastPlaceThatWasPointedAtOrElseAtTheLastMark() throws {
        let marks = [300.0, 900].map { ShownMark(label: "", area: CGRect(x: $0, y: 400, width: 100, height: 100), kind: .mark) }
        XCTAssertEqual(try place(marks), try place([marks[1]]))
        XCTAssertEqual(try place([point(500, 700)] + marks), try place([point(500, 700)]))
        XCTAssertNil(SlipPlacement.frame(for: [], on: TwoDisplays.all, clearOf: [], pointer: Self.farAway))
        XCTAssertNil(SlipPlacement.frame(for: marks, on: [TwoDisplays.monitor], clearOf: [], pointer: Self.farAway), "Its display is gone")
    }

    // MARK: The window

    /// What reaches over the edge of a window is cut off.
    func testTheWholeSlipFitsIntoItsWindow() {
        let window = CGRect(origin: .zero, size: HandoverSlip.size)
        XCTAssertTrue(window.contains(TornPaper.rim.boundingRect), "\(TornPaper.rim.boundingRect)")
        for part in [TornPaper.sheet, TornPaper.line] {
            let shadow = part.boundingRect.offsetBy(dx: HandoverSlip.shadow.width, dy: HandoverSlip.shadow.height)
            XCTAssertTrue(window.contains(shadow), "\(shadow)")
        }
    }

    /// The owner wants cream paper everywhere, also on a Mac in dark mode.
    func testItLooksTheSameInDarkMode() throws {
        let pixels = try [ColorScheme.light, .dark].map { scheme in
            try XCTUnwrap(ImageRenderer(content: HandoverSlip().environment(\.colorScheme, scheme)).cgImage?.dataProvider?.data as Data?)
        }
        XCTAssertEqual(pixels[0], pixels[1])
    }

    func testItsWindowNeverTakesTheKeyboard() {
        let frame = CGRect(origin: CGPoint(x: 300, y: 300), size: HandoverSlip.size)
        let panel = SlipWindow.panel(at: frame, calm: 0, onClick: {})
        XCTAssertEqual(panel.frame, frame)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.isVisible)
        panel.close()
    }

    /// An open menu covers the slip, so a click on a menu item never hits it. The companion and the marks are above it as well, and let
    /// its clicks through.
    func testItIsBelowMenusMarksAndTheCompanion() {
        for level in [NSWindow.Level.popUpMenu, .marks, .companion] { XCTAssertLessThan(NSWindow.Level.slip, level) }
        for level in [NSWindow.Level.board, .mainMenu, .statusBar] { XCTAssertGreaterThan(NSWindow.Level.slip, level) }
    }

    /// Somebody who is about to click in their app gets that click, although the slip has just come there.
    func testAtFirstClicksGoThroughIt() async throws {
        let panel = SlipWindow.panel(at: CGRect(origin: .zero, size: HandoverSlip.size), calm: 0.15, onClick: {})
        XCTAssertTrue(panel.ignoresMouseEvents)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(panel.ignoresMouseEvents)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(panel.ignoresMouseEvents)
        panel.close()
    }

    /// The right button always opens a menu, and that can reach the slip from anywhere near.
    func testEveryMouseButtonCountsAsAClickElsewhere() {
        XCTAssertEqual(SlipWindow.clicks, [.leftMouseDown, .rightMouseDown, .otherMouseDown])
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
