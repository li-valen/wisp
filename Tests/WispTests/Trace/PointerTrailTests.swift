import WispCore
import XCTest
@testable import Wisp

/// What is seen of the pointer's way, and when anybody looks at the pointer. The clock is moved by hand.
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
    private lazy var trail = PointerTrail(pointer: { [unowned self] in place }, isMotionReduced: { false })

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

    // MARK: The tail

    func testATailFollowsAMoveOfMoreThan24Points() {
        begin()
        read(CGPoint(x: 300, y: 300))
        read(CGPoint(x: 312, y: 300))
        read(CGPoint(x: 323, y: 300))
        XCTAssertEqual(trail.scene.tail, [], "The hand on the keys pushed the mouse")
        read(CGPoint(x: 330, y: 300))
        XCTAssertEqual(trail.scene.tail, [300, 312, 323, 330].map { CGPoint(x: $0, y: 300) }, "All of the way so far")
        trail.drop()
    }

    func testTheTailIsGoneAfterFourTenthsOfASecond() {
        begin()
        follow(.to(CGPoint(x: 700, y: 500), from: CGPoint(x: 300, y: 300)))
        XCTAssertFalse(trail.scene.tail.isEmpty)
        for _ in 0 ..< 23 { read(place) }
        XCTAssertFalse(trail.scene.tail.isEmpty)
        for _ in 0 ..< 3 { read(place) }
        XCTAssertEqual(trail.scene.tail, [])
        // The next small push leaves none either.
        read(CGPoint(x: place.x + 9, y: place.y))
        XCTAssertEqual(trail.scene.tail, [])
        trail.drop()
    }

    func testReduceMotionHasNoTailAndStillMarks() {
        trail = PointerTrail(pointer: { [unowned self] in place }, isMotionReduced: { true })
        begin()
        var scenes: [TrailScene] = []
        let changes = trail.$scene.sink { scenes.append($0) }
        follow(.around(Self.icon))
        for _ in 0 ..< 10 { read(place) }
        XCTAssertTrue(scenes.allSatisfy(\.tail.isEmpty))
        XCTAssertEqual(trail.scene.marks.count, 1)
        XCTAssertEqual(scenes.count, 2, "Without the loop and with it: nothing is drawn in between")
        changes.cancel()
        trail.drop()
    }

    // MARK: Marks

    func testMarksStayAfterTheReleaseUntilTheyFade() {
        begin()
        follow(.around(Self.icon))
        let marks = trail.finish()
        XCTAssertEqual(marks.count, 1)
        XCTAssertEqual(trail.scene, TrailScene(marks: marks), "Without the tail")
        trail.drop()
        XCTAssertEqual(trail.scene.marks, marks, "There is no hold to give up any more")
        trail.fade()
        XCTAssertEqual(trail.scene, TrailScene())
        XCTAssertEqual(trail.finish(), [])
    }

    func testTheEndOfAnOldAnswerDoesNotTouchANewHold() {
        begin()
        follow(.around(Self.icon))
        for _ in 0 ..< 10 { read(place) }
        XCTAssertTrue(trail.hasMarks)
        trail.fade()
        XCTAssertEqual(trail.scene.marks.count, 1)
        trail.begin()
        XCTAssertEqual(trail.scene.marks, [], "A new question has marks of its own")
        trail.drop()
    }

    // MARK: Nothing runs otherwise

    func testThePointerIsReadSixtyTimesASecondAndOnlyDuringAHold() async throws {
        var reads = 0
        let trail = PointerTrail(pointer: { reads += 1; return .zero }, isMotionReduced: { false })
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

    func testAWindowExistsOnlyWhereThereIsATrail() {
        let (panes, displays) = (Panes(), TwoDisplays.all.map(\.frame))
        let window = TrailWindow(trail, displays: { displays }, open: panes.open)
        begin()
        for _ in 0 ..< 60 { read(CGPoint(x: 300, y: 300)) }
        XCTAssertEqual(window.count, 0, "The pointer rests")
        follow(.to(CGPoint(x: 700, y: 500), from: CGPoint(x: 300, y: 300)))
        XCTAssertEqual(panes.opened.map(\.frame), [displays[0]], "None for the other display")
        for _ in 0 ..< 60 { read(place) }
        follow(.around(CGRect(x: 1700, y: 200, width: 200, height: 160)))
        XCTAssertEqual(panes.opened.map(\.frame), displays, "Made once")
        XCTAssertEqual(window.count, 2)
        _ = trail.finish()
        XCTAssertEqual(window.count, 2, "The mark waits for the answer")
        XCTAssertEqual(panes.opened.count, 2, "And does not flicker")
        trail.fade()
        panes.finishFading()
        XCTAssertEqual(window.count, 0)
        XCTAssertEqual(panes.closed, 2)
    }

    func testAHoldWithoutATrailOpensNothing() {
        let panes = Panes()
        let window = TrailWindow(trail, displays: { TwoDisplays.all.map(\.frame) }, open: panes.open)
        for end in [{ _ = self.trail.finish() }, { self.trail.drop() }] {
            begin()
            for _ in 0 ..< 30 { read(CGPoint(x: 300, y: 300)) }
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
