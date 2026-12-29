import AppKit
import XCTest
@testable import Wisp

/// Who gets a click on the slip, and that it never takes the keyboard. Its windows are made and never shown.
@MainActor
final class WorkSlipWindowTests: XCTestCase {
    private var pointer = CGPoint(x: 700, y: 400)
    private var pressed: [String] = []
    private lazy var drawings = Drawings(displays: { TwoDisplays.all }, pointer: { [unowned self] in pointer })
    private lazy var window = WorkSlipWindow(drawings) { _ in }

    private func slip(_ words: String = "Typing into Calendar", _ buttons: [String] = ["Stop"], steps: Int = 0) -> WorkSlip {
        WorkSlip(
            words, buttons: buttons.map { name in .init(name: name) { [weak self] in self?.pressed += [name] } },
            steps: (0..<steps).map { .init(words: "Clicking \($0)", state: .done) }, onClick: { [weak self] in self?.pressed += ["paper"] }
        )
    }

    /// Up, and there for long enough to take clicks.
    private func up(_ slip: WorkSlip) async throws -> NSPanel {
        _ = window
        drawings.workSlips.show(slip, for: .task)
        let panel = try XCTUnwrap(window.panel)
        try await eventually("it takes clicks") { !panel.ignoresMouseEvents }
        return panel
    }

    private func eventually(_ what: String, _ isSo: () -> Bool) async throws {
        for _ in 0..<300 where !isSo() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isSo(), what)
    }

    private func event(_ type: NSEvent.EventType, x: CGFloat) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: x, y: 22), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    private func stage(_ panel: NSPanel) throws -> WorkSlipStage { try XCTUnwrap(panel.contentView as? WorkSlipStage) }
    private func settle() async throws { try await Task.sleep(for: .milliseconds(20)) }
    private static let onStop: CGFloat = 300, onPaper: CGFloat = 60

    // MARK: - The keyboard

    func testItNeverTakesTheKeyboardAndLiesOverWhatIsInFront() async throws {
        let panel = try await up(slip(steps: 2))
        for one in [panel, window.list].compactMap({ $0 }) {
            XCTAssertFalse(one.canBecomeKey)
            XCTAssertFalse(one.canBecomeMain)
            XCTAssertTrue(one.styleMask.contains(.nonactivatingPanel))
            XCTAssertFalse(one.hidesOnDeactivate)
        }
        XCTAssertLessThan(panel.level, .popUpMenu, "an open menu lies over it")
        XCTAssertTrue(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
    }

    func testItKeepsOffWhatCanBeUsedInTheWindowInFront() async throws {
        let usual = try await up(slip()).frame
        drawings.workSlips.show(nil, for: .task)
        drawings.workSlips.controls = [usual]
        let panel = try await up(slip())
        XCTAssertFalse(panel.frame.intersects(usual), "\(panel.frame)")
        XCTAssertEqual(panel.frame.maxY, usual.maxY)
    }

    // MARK: - Stop

    func testOneClickOnStopIsEnoughAlsoIfTheLineChangesMeanwhile() async throws {
        let panel = try await up(slip()), stage = try stage(panel)
        XCTAssertTrue(stage.acceptsFirstMouse(for: nil), "another app is in front")
        XCTAssertIdentical(stage.hitTest(CGPoint(x: Self.onStop, y: 20)), stage)
        stage.mouseDown(with: try event(.leftMouseDown, x: Self.onStop))
        drawings.workSlips.show(slip("Clicking Add"), for: .task)
        stage.mouseUp(with: try event(.leftMouseUp, x: Self.onStop))
        try await settle()
        XCTAssertEqual(pressed, ["Stop"])
        stage.mouseDown(with: try event(.leftMouseDown, x: Self.onStop))
        stage.mouseUp(with: try event(.leftMouseUp, x: Self.onPaper))
        stage.mouseDown(with: try event(.leftMouseDown, x: Self.onPaper))
        stage.mouseUp(with: try event(.leftMouseUp, x: Self.onPaper))
        try await settle()
        XCTAssertEqual(pressed, ["Stop"], "let go beside it, and a click on the paper")
    }

    /// Wisp may type a long text into the window in front, and that is when somebody wants to stop it.
    func testStopTakesClicksWhileAStepUsesTheKeyboardOrTheMouseSomewhereElse() async throws {
        let panel = try await up(slip())
        for aims in [[], [CGPoint(x: 300, y: 300)], [CGPoint(x: 300, y: 300), CGPoint(x: 900, y: 500)]] {
            drawings.workSlips.aims = aims
            drawings.isLending = true
            XCTAssertFalse(panel.ignoresMouseEvents)
            drawings.isLending = false
        }
    }

    func testAStepThatUsesTheMouseUnderItGetsItsClick() async throws {
        let panel = try await up(slip()), middle = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        for aims in [[middle], [CGPoint(x: panel.frame.minX - 200, y: middle.y), CGPoint(x: panel.frame.maxX + 200, y: middle.y)]] {
            drawings.workSlips.aims = aims
            drawings.isLending = true
            XCTAssertTrue(panel.ignoresMouseEvents)
            drawings.isLending = false
            XCTAssertFalse(panel.ignoresMouseEvents)
        }
    }

    /// Whoever clicks in this very moment means what is under it.
    func testANewSlipLetsClicksThroughForAMoment() throws {
        _ = window
        drawings.workSlips.show(slip(), for: .guide)
        XCTAssertEqual(window.panel?.ignoresMouseEvents, true)
    }

    /// The paper has been there for a while, so nothing goes to the app behind it. But "Next" may be "Stop" now.
    func testOtherButtonsDoNothingForAMomentAndLetNothingThrough() async throws {
        let panel = try await up(slip("Export, step 1", ["Next"])), stage = try stage(panel)
        drawings.workSlips.show(slip(), for: .task)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertIdentical(window.panel, panel)
        stage.mouseDown(with: try event(.leftMouseDown, x: Self.onStop))
        stage.mouseUp(with: try event(.leftMouseUp, x: Self.onStop))
        try await settle()
        XCTAssertEqual(pressed, [])
        try await Task.sleep(for: .milliseconds(420))
        stage.mouseDown(with: try event(.leftMouseDown, x: Self.onStop))
        stage.mouseUp(with: try event(.leftMouseUp, x: Self.onStop))
        try await settle()
        XCTAssertEqual(pressed, ["Stop"])
    }

    /// The task was over a moment sooner than the click. That must not hit the address field below.
    func testALateClickOnStopIsNoClickForTheAppBehind() async throws {
        let panel = try await up(slip()), stage = try stage(panel)
        drawings.workSlips.show(nil, for: .task)
        XCTAssertNil(window.panel)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertNotNil(panel.contentView)
        stage.mouseDown(with: try event(.leftMouseDown, x: Self.onStop))
        stage.mouseUp(with: try event(.leftMouseUp, x: Self.onStop))
        try await settle()
        XCTAssertEqual(pressed, [])
        XCTAssertNil(drawings.ownWindows[.work])
    }

    func testTheLastWordsGoWithAClickAnywhere() async throws {
        let panel = try await up(slip("Done in Calendar", [])), stage = try stage(panel)
        stage.mouseDown(with: try event(.leftMouseDown, x: Self.onPaper))
        stage.mouseUp(with: try event(.leftMouseUp, x: Self.onPaper))
        try await settle()
        XCTAssertEqual(pressed, ["paper"])
    }

    // MARK: - Out of the way

    /// The panel has a Stop at its top, and its field is right under the menu bar.
    func testItMakesWayForThePanel() async throws {
        let panel = try await up(slip())
        drawings.workSlips.panel = CGRect(x: 0, y: 200, width: 300, height: 700)
        XCTAssertFalse(panel.ignoresMouseEvents, "that is beside it")
        drawings.workSlips.panel = CGRect(x: panel.frame.midX, y: 200, width: 340, height: 740)
        XCTAssertTrue(panel.ignoresMouseEvents)
        try await eventually("it cannot be seen") { panel.alphaValue < 0.01 }
        drawings.workSlips.panel = nil
        XCTAssertFalse(panel.ignoresMouseEvents)
        try await eventually("it is back") { panel.alphaValue > 0.99 }
    }

    func testItComesUpOnTheDisplayWithThePointerAndStaysThere() async throws {
        pointer = CGPoint(x: 2600, y: 300)
        let panel = try await up(slip()), frame = panel.frame
        XCTAssertTrue(TwoDisplays.monitor.visibleFrame.contains(frame))
        XCTAssertEqual(drawings.ownWindows[.work], frame, "boards keep clear of it")
        pointer = CGPoint(x: 700, y: 400)
        drawings.workSlips.show(slip("Clicking Add"), for: .task)
        XCTAssertEqual(window.panel?.frame, frame)
    }

    func testItCanBeDraggedAsideAndTheNextOneComesThere() async throws {
        let panel = try await up(slip()), stage = try stage(panel), start = panel.frame
        var hand = CGPoint(x: start.minX + Self.onPaper, y: start.midY)
        stage.pointer = { hand }
        stage.mouseDown(with: try event(.leftMouseDown, x: Self.onPaper))
        hand.x += 2
        stage.mouseDragged(with: try event(.leftMouseDragged, x: Self.onPaper))
        XCTAssertEqual(panel.frame, start, "a hand is never quite still")
        hand.x += 298
        stage.mouseDragged(with: try event(.leftMouseDragged, x: Self.onPaper))
        stage.mouseUp(with: try event(.leftMouseUp, x: Self.onPaper))
        XCTAssertEqual(panel.frame, start.offsetBy(dx: 300, dy: 0))
        drawings.workSlips.show(nil, for: .task)
        drawings.workSlips.show(slip(), for: .task)
        XCTAssertEqual(window.panel?.frame, start.offsetBy(dx: 300, dy: 0))
        try await settle()
        XCTAssertEqual(pressed, [])
    }

    // MARK: - The steps

    func testPointingAtItShowsTheLastStepsBelow() async throws {
        let panel = try await up(slip(steps: 3)), stage = try stage(panel)
        stage.onHover(true)
        XCTAssertNil(window.list, "the pointer may only pass")
        XCTAssertTrue(drawings.workSlips.isPointedAt)
        try await eventually("the steps are there") { self.window.list != nil }
        let list = try XCTUnwrap(window.list)
        XCTAssertTrue(list.ignoresMouseEvents, "it is only there to be read")
        XCTAssertFalse(list.canBecomeKey)
        XCTAssertEqual(list.frame.size, WorkStepsView.size(for: 3))
        XCTAssertLessThanOrEqual(list.frame.maxY, panel.frame.minY + 2)
        drawings.workSlips.show(slip(steps: 4), for: .task)
        XCTAssertEqual(list.frame.size, WorkStepsView.size(for: 4))
        stage.onHover(false)
        XCTAssertNil(window.list)
        stage.onHover(true)
        drawings.workSlips.show(nil, for: .task)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(window.list)
        XCTAssertFalse(drawings.workSlips.isPointedAt)
    }

    func testEveryButtonIsFoundWhereItIsDrawn() {
        let guide = slip("Export as PDF, step 1", ["Back", "Next"]).buttons + [WorkSlip.Button(name: "Close", sign: .cross) {}]
        let found = stride(from: 0, through: WorkSlipView.size.width, by: 1).map { WorkSlipView.button(at: CGPoint(x: $0, y: 20), of: guide) }
        XCTAssertEqual(found.first, .some(nil))
        for index in 0..<3 { XCTAssertGreaterThan(found.filter { $0 == index }.count, 28, "wide enough to hit") }
        XCTAssertEqual(found.compactMap { $0 }, found.compactMap { $0 }.sorted())
        XCTAssertNil(WorkSlipView.button(at: CGPoint(x: 300, y: 60), of: guide))
    }
}
