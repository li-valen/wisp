import WispCore
import XCTest
@testable import Wisp

/// What is shown of the pointer's way, and when anybody looks at the pointer. The clock is moved by hand.
@MainActor
final class PointerTrailTests: XCTestCase {
    /// Stands in for the windows of `TrailWindow`.
    private final class Panes {
        private(set) var opened: [(frame: CGRect, stage: TrailStage)] = []
        private(set) var closed = 0
        private var fading: [@MainActor () -> Void] = []

        @MainActor
        func open(_ stage: TrailStage, on frame: CGRect) -> TrailWindow.Pane {
            opened.append((frame, stage))
            return TrailWindow.Pane(show: {}, fade: { self.fading.append($0) }, close: { self.closed += 1 })
        }

        @MainActor
        func finishFading() {
            let all = fading
            fading = []
            all.forEach { $0() }
        }
    }

    private static let icon = CGRect(x: 600, y: 400, width: 80, height: 70)

    private var place = CGPoint(x: 300, y: 300)
    private var time = 0.0
    private lazy var trail = PointerTrail(pointer: { [unowned self] in place })

    private func read(_ point: CGPoint) {
        place = point
        time += 1.0 / 60
        trail.read(at: time)
    }

    private func follow(_ leg: ScriptedPointer.Leg) {
        let script = ScriptedPointer([leg])
        for step in 0 ... Int(leg.seconds * 60) { read(script.place(after: Double(step) / 60)) }
    }

    /// Begins with the clock of the test, which the timer of the trail does not know.
    private func begin() {
        trail.begin()
        time = ProcessInfo.processInfo.systemUptime + 1
    }

    /// Goes around something and rests, so that it counts.
    private func circle(_ box: CGRect) {
        follow(.around(box))
        for _ in 0 ..< 10 { read(place) }
    }

    // MARK: What is shown

    /// The owner's second rule: nothing trails.
    func testNothingHangsOnThePointerWhileItMoves() {
        begin()
        var shown: [[PointerMark]] = []
        let changes = trail.$marks.sink { shown.append($0) }
        follow(.to(CGPoint(x: 1300, y: 800), from: CGPoint(x: 300, y: 300)))
        follow(.to(CGPoint(x: 640, y: 470), from: place))
        XCTAssertEqual(shown, [[]], "Not even for a quick move across the screen")
        circle(Self.icon)
        XCTAssertEqual(shown.map(\.count), [0, 1], "The loop appears when it is complete, and nothing is drawn before")
        changes.cancel()
        trail.drop()
    }

    func testMarksStayAfterTheReleaseUntilTheyFade() {
        begin()
        follow(.around(Self.icon))
        let marks = trail.finish()
        XCTAssertEqual(marks.count, 1)
        XCTAssertEqual(trail.marks, marks)
        trail.drop()
        XCTAssertEqual(trail.marks, marks, "There is no hold to give up any more")
        trail.fade()
        XCTAssertEqual(trail.marks, [])
        XCTAssertEqual(trail.finish(), [])
    }

    func testTheEndOfAnOldAnswerDoesNotTouchANewHold() {
        begin()
        circle(Self.icon)
        XCTAssertTrue(trail.hasMarks)
        trail.fade()
        XCTAssertEqual(trail.marks.count, 1)
        trail.begin()
        XCTAssertEqual(trail.marks, [], "A new question has marks of its own")
        trail.drop()
    }

    // MARK: A hold during an answer

    /// Circles something for a question, and holds the keys again before the answer began.
    private func holdAgain() -> [PointerMark] {
        begin()
        circle(Self.icon)
        let marks = trail.finish()
        begin()
        return marks
    }

    func testAQuickTapLeavesTheMarksOfTheQuestionThatGoesOn() {
        var shown: [[PointerMark]] = []
        let marks = holdAgain()
        let changes = trail.$marks.sink { shown.append($0) }
        read(place)
        XCTAssertFalse(trail.hasMarks, "They are not marks of the new hold")
        trail.drop()
        XCTAssertEqual(shown, [marks], "They do not even flicker")
        changes.cancel()
    }

    func testTheOldMarksGoOnceTheHoldTakesOver() {
        let marks = holdAgain()
        circle(CGRect(x: 900, y: 300, width: 120, height: 90))
        XCTAssertEqual(trail.marks.count, 2)
        trail.fade()  // the old answer is stopped
        XCTAssertEqual(trail.marks.count, 1)
        XCTAssertNotEqual(trail.marks, marks)
        XCTAssertEqual(trail.finish(), trail.marks, "Only the new one is asked about")
    }

    func testAnAnswerThatBeganMeanwhileDoesNotGetItsMarksBack() {
        _ = holdAgain()
        trail.fade()
        trail.drop()
        XCTAssertEqual(trail.marks, [])
    }

    // MARK: Nothing runs otherwise

    func testThePointerIsReadSixtyTimesASecondAndOnlyDuringAHold() async throws {
        var reads = 0
        let trail = PointerTrail(pointer: { reads += 1; return .zero })
        XCTAssertFalse(trail.isFollowing)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(reads, 0)
        for end in [{ _ = trail.finish() }, { trail.drop() }] {
            reads = 0
            trail.begin()
            XCTAssertTrue(trail.isFollowing)
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertGreaterThan(reads, 20)
            XCTAssertLessThanOrEqual(reads, 33)
            end()
            XCTAssertFalse(trail.isFollowing)
            let last = reads
            try await Task.sleep(for: .milliseconds(150))
            XCTAssertEqual(reads, last)
        }
    }

    func testAWindowExistsOnlyWhereThereIsAMark() {
        let (panes, displays) = (Panes(), TwoDisplays.all.map(\.frame))
        let window = TrailWindow(trail, displays: { displays }, open: panes.open)
        begin()
        follow(.to(CGPoint(x: 700, y: 500), from: CGPoint(x: 300, y: 300)))
        XCTAssertEqual(window.count, 0, "Moving alone shows nothing")
        for _ in 0 ..< 60 { read(place) }
        circle(Self.icon)
        XCTAssertEqual(panes.opened.map(\.frame), [displays[0]], "None for the other display")
        circle(CGRect(x: 1700, y: 200, width: 200, height: 160))
        XCTAssertEqual(panes.opened.map(\.frame), displays, "Made once")
        XCTAssertEqual(window.count, 2)
        _ = trail.finish()
        XCTAssertEqual(window.count, 2, "The marks wait for the answer")
        XCTAssertEqual(panes.opened.count, 2, "And do not flicker")
        trail.fade()
        panes.finishFading()
        XCTAssertEqual(window.count, 0)
        XCTAssertEqual(panes.closed, 2)
    }

    func testAHoldWithoutAMarkOpensNothing() {
        let panes = Panes()
        let window = TrailWindow(trail, displays: { TwoDisplays.all.map(\.frame) }, open: panes.open)
        for end in [{ _ = self.trail.finish() }, { self.trail.drop() }] {
            begin()
            follow(.to(CGPoint(x: 1200, y: 700), from: CGPoint(x: 300, y: 300)))
            end()
        }
        XCTAssertEqual(window.count, 0)
        XCTAssertEqual(panes.opened.count, 0)
    }

    /// What the real window would be, made but never shown.
    func testTheWindowNeverTakesAClickAndLiesUnderTheCompanion() {
        let frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        let stage = TrailStage(display: frame)
        let pane = TrailWindow.panel(for: stage, on: frame)
        XCTAssertEqual(stage.window?.ignoresMouseEvents, true)
        XCTAssertEqual(stage.window?.level, .marks)
        XCTAssertEqual(stage.window?.frame, frame)
        XCTAssertEqual(stage.window?.canBecomeKey, false)
        XCTAssertEqual(stage.window?.isVisible, false)
        XCTAssertEqual(stage.layer?.contentsAreFlipped(), false, "Or everything would be upside down in the window")
        pane.close()
    }
}
