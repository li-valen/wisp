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
        XCTAssertEqual(label.midY, perch.center.y - CompanionMetrics.labelClearance, accuracy: 1, "clear of the words beside the place")
        XCTAssertEqual(slip.minX + TornPaper.edges.left, label.minX, accuracy: 1)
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

    /// The list of the front window knows how large the thing is that is pointed at.
    func testItNeverCoversTheControlThatItIsAbout() throws {
        let sizes = [CGSize(width: 90, height: 30), CGSize(width: 700, height: 34), CGSize(width: 60, height: 110), CGSize(width: 300, height: 120)]
        for size in sizes {
            for x in stride(from: 360.0, through: 1400, by: 130) {
                for y in stride(from: 120.0, through: 900, by: 97) {
                    let button = CGRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height)
                    let circle = ShownMark(label: "", area: button.insetBy(dx: -30, dy: -30), kind: .mark, control: button)
                    // The companion points at the middle, and at an end of a wide one.
                    let spots = [x, button.minX + 10, button.maxX - 10].map { spot in
                        ShownMark(label: "Share", area: CGRect(x: spot - 36, y: y - 36, width: 72, height: 72), kind: .point, control: button)
                    }
                    let step = ShownMark(label: "Share", area: CGRect(x: x - 36, y: y - 36, width: 72, height: 72), kind: .mark, control: button)
                    for mark in spots + [circle, step] {
                        guard let slip = SlipPlacement.frame(for: [mark], on: TwoDisplays.all, clearOf: [], pointer: Self.farAway) else { continue }
                        XCTAssertFalse(slip.intersects(button), "\(mark.kind) at \(button)")
                    }
                }
            }
        }
        let button = CGRect(x: 600, y: 480, width: 200, height: 40)
        XCTAssertNoThrow(try place([ShownMark(label: "Share", area: CGRect(x: 664, y: 464, width: 72, height: 72), kind: .point, control: button)]))
    }

    /// A word in the best place is left alone when there is a free place near, and a page that is full of words changes nothing.
    func testItKeepsOffWhatCanBeRead() throws {
        let mark = point(700, 500), best = try place([mark])
        func found(_ words: @escaping (CGRect) -> CGFloat) throws -> CGRect {
            try XCTUnwrap(SlipPlacement.frame(for: [mark], on: TwoDisplays.all, clearOf: [], pointer: Self.farAway, words: words))
        }
        let word = CGRect(x: best.midX, y: best.midY, width: 40, height: 10)
        let free = try found { $0.intersects(word) ? 150 : 0 }
        XCTAssertFalse(free.intersects(word))
        XCTAssertLessThan(hypot(free.midX - best.midX, free.midY - best.midY), 120)
        XCTAssertEqual(try found { _ in 600 }, best)
        XCTAssertEqual(try found { $0.intersects(word) ? 20 : 0 }, best, "That is only the border of something")
    }

    /// Only one that is on something is ever in the way. A page that is as large as the window has room for a slip.
    func testAPageIsNoControl() throws {
        let page = CGRect(x: 0, y: 0, width: 1728, height: 1000)
        let mark = ShownMark(label: "Share", area: CGRect(x: 664, y: 464, width: 72, height: 72), kind: .point, control: page)
        XCTAssertEqual(try place([mark]), try place([point(700, 500)]))
    }

    func testWithoutARoomThatIsFreeThereIsNoSlip() {
        let everything = ShownMark(label: "", area: TwoDisplays.laptop.frame, kind: .mark)
        XCTAssertNil(SlipPlacement.frame(for: [everything], on: TwoDisplays.all, clearOf: [], pointer: Self.farAway))
        XCTAssertNil(SlipPlacement.frame(for: [point(700, 500)], on: TwoDisplays.all, clearOf: [], pointer: Self.farAway, ink: { _ in 1 }))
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
        drawings.handover.place = { WorkPlace() }
        let marks = [
            "@circle 1475 20 90 30 \"Export\" s2", "@circle 800 450 90 30 \"Export as a PDF file with all pages\"",
            "@box 20 900 300 80 \"Tools\"", "@step 1 700 500 \"File\"\n@step 2 720 540 \"Share\"\n@step 3 740 580 \"Export\"",
            "@arrow 300 300 500 500 \"From here to there\"", "@point 640 312 \"Share\"\n@circle 660 330 200 50 \"Or here\"",
            "@circle 800 860 90 30 \"Low\" s2", "@circle 2 2 60 30 \"Menu\"",
        ]
        for mark in marks {
            _ = drawings.begin(question: "How do I export this?", on: TwoDisplays.pictures(), isDrawing: true)
            drawings.handover.begin("How do I export this?")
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
        for (paper, size) in [(HandoverSlip.paper, HandoverSlip.size), (WorkSlipView.paper, WorkSlipView.size)] {
            let window = CGRect(origin: .zero, size: size)
            XCTAssertTrue(window.contains(paper.rim.boundingRect), "\(paper.rim.boundingRect)")
            for part in [paper.sheet, paper.line] {
                let shadow = part.boundingRect.offsetBy(dx: TornPaper.shadow.width, dy: TornPaper.shadow.height)
                XCTAssertTrue(window.contains(shadow), "\(shadow)")
            }
        }
    }

    /// The owner's second rule: it is torn off once, and neither the pointer nor a press moves or bends anything of it.
    func testItNeverChangesItsShape() throws {
        func outline(_ slip: HandoverSlip) throws -> [Bool] {
            let renderer = ImageRenderer(content: slip)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(CGSize(width: image.width, height: image.height), CGSize(width: HandoverSlip.size.width * 2, height: HandoverSlip.size.height * 2))
            var alpha = [UInt8](repeating: 0, count: image.width * image.height)
            alpha.withUnsafeMutableBytes { buffer in
                CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
                )?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            return alpha.map { $0 > 60 }
        }
        let resting = try outline(HandoverSlip())
        XCTAssertGreaterThan(resting.filter { $0 }.count, resting.count / 2)
        XCTAssertEqual(try outline(HandoverSlip(isHovered: true)), resting)
        XCTAssertEqual(try outline(HandoverSlip(isHovered: true, isPressed: true)), resting)
    }

    /// The owner wants cream paper everywhere, also on a Mac in dark mode.
    func testItLooksTheSameInDarkMode() throws {
        XCTAssertEqual(try HandoverSlip().pixels(in: .light), try HandoverSlip().pixels(in: .dark))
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
