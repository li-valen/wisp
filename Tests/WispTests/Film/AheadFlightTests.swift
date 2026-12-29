import WispCore
import XCTest
@testable import Wisp
@testable import WispCanvas

/// The flight itself: it goes on from where it is, and nothing jumps when the aim changes on the way.
final class AheadFlightTests: XCTestCase {
    private static let frame = 1.0 / 60
    private let home = CGPoint(x: 900, y: 200)

    private func job(at place: CGPoint, limit: Double = 0.5) -> PenJob {
        PenJob(pen: MarkPen(legs: [.init(points: [place, CGPoint(x: place.x + 160, y: place.y)], window: 0 ... 1)]), rest: CGPoint(x: place.x + 180, y: place.y), lean: 0, limit: limit)
    }

    /// Flies until the pen of `job` begins, and returns what it did in each frame.
    private func way(after early: Double, from first: PenJob, to job: PenJob, line: UInt = #line) -> (places: [CGPoint], wait: Double) {
        var motion = CompanionMotion.resting(at: home).settingOut(for: Perch(awaiting: first), within: 0.5, isMotionReduced: false), places = [home], time = 0.0
        func go(_ seconds: Double) {
            for _ in 0 ..< Int((seconds / Self.frame).rounded()) {
                motion = motion.advanced(by: Self.frame, home: home, isMotionReduced: false)
                places += [motion.position]
                time += Self.frame
            }
        }
        go(early)
        XCTAssertTrue(motion.isDrawing, "No slip comes up meanwhile", line: line)
        let next = motion.departing(toDraw: job, isMotionReduced: false)
        XCTAssertEqual(next.motion.position, motion.position, line: line)
        motion = next.motion
        go(next.wait + 2 * Self.frame)
        guard case .drawing = motion.mode else { XCTFail("\(motion.mode)", line: line); return (places, next.wait) }
        XCTAssertLessThan(motion.position.gap(to: PenHold.center(for: job.pen.nib(at: 2 * Self.frame / job.pen.length))), 16, line: line)
        return (places, next.wait)
    }

    func testTheWayThereCostsNothingAnyMore() {
        let job = job(at: CGPoint(x: 300, y: 700))
        let without = CompanionMotion.resting(at: home).departing(toDraw: job, isMotionReduced: false).wait
        XCTAssertEqual(way(after: 0.2, from: job, to: job).wait, without - 0.2, accuracy: 0.001)
        XCTAssertLessThan(way(after: 1, from: job, to: job).wait, 0.02, "It is there")
    }

    func testAnAimThatMovesALittleOnlyBendsTheEnd() {
        let early = job(at: CGPoint(x: 300, y: 700)), near = job(at: CGPoint(x: 312, y: 684)), far = job(at: CGPoint(x: 700, y: 400))
        let same = way(after: 0.2, from: early, to: early), bent = way(after: 0.2, from: early, to: near)
        XCTAssertEqual(bent.wait, same.wait, accuracy: 0.001)
        XCTAssertLessThan(way(after: 1, from: early, to: near).wait, 0.12)
        for start in [0.05, 0.1, 0.2, 0.3, 0.36, 1] {
            for target in [early, near, far] {
                let places = way(after: start, from: early, to: target).places
                let steps = zip(places, places.dropFirst()).map { $0.gap(to: $1) }
                // The fastest moment of the usual flight is about 32 points for one frame. What stands still begins slowly, and what flies stops slowly.
                XCTAssertLessThan(zip(steps, steps.dropFirst()).map { abs($0 - $1) }.max() ?? 0, 16, "after \(start)")
                XCTAssertLessThan(steps.max() ?? 0, 60, "after \(start)")
            }
        }
    }

    func testItWaitsStillAndWithoutAName() {
        let job = job(at: CGPoint(x: 300, y: 700))
        var motion = CompanionMotion.resting(at: home).settingOut(for: Perch(awaiting: job), within: 0.5, isMotionReduced: false)
        for _ in 0 ..< 60 { motion = motion.advanced(by: Self.frame, home: home, isMotionReduced: false) }
        guard case let .perched(perch) = motion.mode else { return XCTFail("\(motion.mode)") }
        XCTAssertEqual([perch.label, "\(perch.isEarly)"], ["", "true"])
        XCTAssertEqual(motion.position, PenHold.center(for: job.pen.nib(at: 0)))
        XCTAssertEqual(motion.rotation, PenHold.rotation, accuracy: 0.01, "with its tip where the line begins")
        XCTAssertFalse(motion.isMoving(home: home))
        XCTAssertEqual(motion.headingHome().mode, .returning)
    }

    func testAPointGoesOnInTheSameWay() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), target = CGPoint(x: 400, y: 960)
        var motion = CompanionMotion.resting(at: home).settingOut(for: Perch(awaiting: target, on: screen), within: 0.6, isMotionReduced: false)
        for _ in 0 ..< 60 { motion = motion.advanced(by: Self.frame, home: home, isMotionReduced: false) }
        let next = motion.departing(toPoint: Perch(target: target, label: "File", screen: screen), within: 0.6)
        XCTAssertLessThan(next.wait, 0.02)
        motion = next.motion.advanced(by: 2 * Self.frame, home: home, isMotionReduced: false)
        guard case let .perched(perch) = motion.mode else { return XCTFail("\(motion.mode)") }
        XCTAssertEqual(perch.label, "File")
    }

    /// The marks fade in, and there is no way to go ahead on.
    func testWithReducedMotionNothingSetsOut() {
        let rest = CompanionMotion.resting(at: home)
        XCTAssertEqual(rest.settingOut(for: Perch(awaiting: job(at: .zero)), within: 0.5, isMotionReduced: true), rest)
    }
}
