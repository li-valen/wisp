import WispCore
import XCTest
@testable import Wisp

/// The marks of a check wait for the person to think. The clock is the test's own.
@MainActor
final class ProofMarksTests: XCTestCase {
    private let clock = ManualClock()
    private var displays = TwoDisplays.all
    private var frontApp: pid_t? = 100
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { [unowned self] in displays }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.clock = clock
        drawings.frontApp = { [unowned self] in frontApp }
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
        await sleeping(1)
        clock.advance(by: .seconds(60))
        await settle()
        XCTAssertEqual(marks, 2)
        XCTAssertTrue(drawings.hasLastingMarks)
        drawings.stop()
    }

    /// Whoever repairs the proof needs that key in the editor.
    func testEscapeGoesBackAfterTwentySecondsAndTheMarksStay() async {
        answer(marksStay: true)
        XCTAssertTrue(drawings.marksTakeEscape)
        await sleeping(1)
        clock.advance(by: .seconds(19))
        await settle()
        XCTAssertTrue(drawings.marksTakeEscape)
        clock.advance(by: .seconds(1))
        for _ in 0..<200 where drawings.marksTakeEscape { await Task.yield() }
        XCTAssertFalse(drawings.marksTakeEscape)
        XCTAssertEqual(marks, 2)
        answer(marksStay: true)
        XCTAssertTrue(drawings.marksTakeEscape, "New marks")
        answer(marksStay: false)
        XCTAssertFalse(drawings.marksTakeEscape)
        drawings.stop()
    }

    func testEscapeBelongsToThePanelWhileItTakesTheTyping() {
        for isTyping in [true, false] {
            let isTaken = DrawingWindows.takesEscape(for: [], isPointerOnBoard: false, isForMarks: true, isPanelTyping: isTyping)
            XCTAssertEqual(isTaken, !isTyping)
        }
    }

    /// Typing moves text, too, and Wisp does not see it.
    func testTheyDoNotStayForMoreThanFiveMinutes() async {
        answer(marksStay: true)
        await sleeping(1)
        clock.advance(by: .seconds(20))
        for _ in 0..<200 where drawings.marksTakeEscape { await Task.yield() }
        await sleeping(1)
        clock.advance(by: .seconds(279))
        await settle()
        XCTAssertEqual(marks, 2)
        clock.advance(by: .seconds(1))
        for _ in 0..<200 where marks > 0 { await Task.yield() }
        XCTAssertEqual(marks, 0)
    }

    func testScrollingRemovesTheMarksOfThatScreen() {
        answer(marksStay: true)
        drawings.scrolled(at: CGPoint(x: TwoDisplays.laptop.frame.midX, y: TwoDisplays.laptop.frame.maxY))
        XCTAssertEqual(drawings.screens.map(\.marks.count), [0, 1], "The pointer may be at the very top")
        drawings.scrolled(at: CGPoint(x: -90_000, y: 0))
        XCTAssertTrue(drawings.hasLastingMarks)
        drawings.scrolled(at: TwoDisplays.monitor.frame.origin.applying(.init(translationX: 50, y: 50)))
        XCTAssertFalse(drawings.hasLastingMarks)
        answer(marksStay: false)
        drawings.scrolled(at: CGPoint(x: 700, y: 500))
        XCTAssertEqual(drawings.screens.map(\.marks.count), [0, 1], "Those of any other answer sit on something else now as well")
        drawings.stop()
    }

    func testAnotherAppRemovesThem() {
        answer(marksStay: true)
        drawings.appActivated(100)
        XCTAssertEqual(marks, 2, "Back from Wisp's own panel")
        drawings.appActivated(200)
        XCTAssertEqual(marks, 0)
        frontApp = nil
        answer(marksStay: true)
        drawings.appActivated(100)
        XCTAssertEqual(marks, 2, "Nothing was known about the app until now")
        drawings.appActivated(200)
        XCTAssertEqual(marks, 0)
        frontApp = 200
        answer(marksStay: false)
        drawings.appActivated(100)
        XCTAssertEqual(marks, 2)
        drawings.stop()
    }

    /// The answer was still on its way when the person moved on.
    func testMarksThatComeAfterTheAppChangedDoNotStay() async {
        _ = drawings.begin(question: "Check my proof", on: TwoDisplays.pictures(), isDrawing: true, marksStay: true)
        drawings.appActivated(200)
        _ = drawings.words(in: "@underline 400 300 200 \"gap\"\nZero is left out.") + drawings.finish()
        XCTAssertFalse(drawings.hasLastingMarks)
        drawings.voiceEnded()
        await sleeping(1)
        clock.advance(by: .seconds(20))
        for _ in 0..<200 where marks > 0 { await Task.yield() }
        XCTAssertEqual(marks, 0)
    }

    func testFingersThatRestOnTheTrackpadDoNotScroll() {
        let watch = ScrollWatch()
        var places: [CGPoint] = []
        watch.onScroll = { places += [$0] }
        for step in [CGFloat(1), -2, 0, 3, -1] { watch.moved(by: CGVector(dx: 0, dy: step), at: .zero) }
        XCTAssertEqual(places, [])
        for _ in 0..<3 { watch.moved(by: CGVector(dx: 0, dy: -3), at: CGPoint(x: 5, y: 6)) }
        XCTAssertEqual(places, [CGPoint(x: 5, y: 6)])
        watch.moved(by: CGVector(dx: 0, dy: -3), at: .zero)
        XCTAssertEqual(places.count, 1, "It counts from zero again")
        watch.moved(by: CGVector(dx: 10, dy: 0), at: .zero)
        XCTAssertEqual(places.count, 2, "One line of a mouse wheel, sideways")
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
        drawings.removeMarks()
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
