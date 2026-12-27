import WispCore
import XCTest
@testable import Wisp

/// The marks of a check wait for the person to think. The clock is the test's own.
@MainActor
final class ProofMarksTests: XCTestCase {
    private let clock = ManualClock()
    private var displays = TwoDisplays.all
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { [unowned self] in displays }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.clock = clock
        return drawings
    }()

    private var marks: Int { drawings.screens.map(\.marks.count).reduce(0, +) }

    private func answer(marksStay: Bool) {
        _ = drawings.begin(question: "Check my proof", on: TwoDisplays.pictures(), isDrawing: true, marksStay: marksStay)
        _ = drawings.words(in: "@underline 400 300 200 \"gap\"\n@box 10 20 60 40 \"gap\" s2\nZero is left out.")
        _ = drawings.finish()
        drawings.voiceEnded()
    }

    /// Lets everything that is due on the main thread happen.
    private func settle() async { for _ in 0..<20 { await Task.yield() } }

    private func sleeping(_ count: Int) async {
        for _ in 0..<200 where clock.sleeping != count { await Task.yield() }
        XCTAssertEqual(clock.sleeping, count)
    }

    func testOrdinaryMarksStillGoAfterTwentySeconds() async {
        answer(marksStay: false)
        await sleeping(1)
        clock.advance(by: .seconds(19))
        await settle()
        XCTAssertEqual(marks, 2)
        clock.advance(by: .seconds(1))
        for _ in 0..<200 where marks > 0 { await Task.yield() }
        XCTAssertEqual(marks, 0)
        XCTAssertFalse(drawings.hasLastingMarks)
    }

    func testMarksOfACheckAreStillThereAfterAMinute() async {
        answer(marksStay: true)
        await settle()
        XCTAssertEqual(clock.sleeping, 0, "Nothing waits to remove them")
        clock.advance(by: .seconds(60))
        await settle()
        XCTAssertEqual(marks, 2)
        XCTAssertTrue(drawings.hasLastingMarks)
    }

    func testTheNextQuestionRemovesThem() async {
        answer(marksStay: true)
        _ = drawings.begin(question: "Where is Save?", on: TwoDisplays.pictures(), isDrawing: true)
        XCTAssertEqual(marks, 0)
        _ = drawings.words(in: "@circle 1 2 30 40\nHere.")
        _ = drawings.finish()
        XCTAssertFalse(drawings.hasLastingMarks, "Only the marks of a check stay")
        drawings.voiceEnded()
        await sleeping(1)
        drawings.stop()
    }

    func testAnotherDesktopAndEscapeRemoveThem() {
        answer(marksStay: true)
        drawings.desktopChanged()
        XCTAssertEqual(marks, 0)
        answer(marksStay: true)
        drawings.dismissMarks()
        XCTAssertEqual(marks, 0)
        XCTAssertFalse(drawings.hasLastingMarks, "Escape goes back to the app in front")
    }

    func testAChangedDisplayRemovesItsMarks() {
        answer(marksStay: true)
        displays = [TwoDisplays.laptop]
        drawings.displaysChanged()
        XCTAssertEqual(drawings.screens.map(\.marks.count), [1, 0])
        displays = [Display(frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), visibleFrame: CGRect(x: 0, y: 0, width: 1728, height: 1080))]
        drawings.displaysChanged()
        XCTAssertEqual(marks, 0)
        XCTAssertFalse(drawings.hasLastingMarks)
    }

    func testAStoppedCheckTakesItsMarksAlong() {
        answer(marksStay: true)
        drawings.stop()
        XCTAssertEqual(marks, 0)
    }
}
