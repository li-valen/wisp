import WispCore
import XCTest
@testable import Wisp

/// What a mark costs, with pictures as large as real ones.
@MainActor
final class TraceSpeedTests: TraceTestCase {
    private static let runs = 5

    /// The stand-in for a laptop: a drawn screen full of text, and sharp parts of it.
    private static func camera() -> [Shot] {
        let whole = SyntheticScreen.picture()
        let sharp = SyntheticScreen.blank(PixelSize(width: 1000, height: 640))
        let part = whole.cropping(to: CGRect(x: 100, y: 100, width: 1000, height: 640)) ?? sharp
        return [Shot(displayFrame: TwoDisplays.laptop.frame, hidesWisp: true) { whole } takePart: { _ in part }]
    }

    private func timeToRequest(_ pointer: ScriptedPointer, _ shots: [Shot], closeUps: Int) async throws -> Duration {
        let app = try app(pointer, shots: { shots })
        var reached: [Milestone: ContinuousClock.Instant] = [:]
        app.onMilestone = { reached[$0] = .now }
        try await askAloud(app, pointer)
        XCTAssertEqual(try sent().count, 3 + closeUps * 2)
        await app.shutdown()
        return try XCTUnwrap(reached[.released]).duration(to: XCTUnwrap(reached[.asked]))
    }

    func testOneMarkAddsLessThan30MillisecondsToTheRelease() async throws {
        let shots = Self.camera()
        // The words are known long before the keys are let go, so the pictures are what the question waits for.
        let circle = ScriptedPointer([.around(CGRect(x: 300, y: 300, width: 400, height: 250), seconds: 1.2), .rest(at: CGPoint(x: 500, y: 550), seconds: 0.8)])
        let still = ScriptedPointer([.rest(at: CGPoint(x: 500, y: 550), seconds: 2)])
        var (with, without) = ([Duration](), [Duration]())
        for _ in 0 ..< Self.runs {
            without.append(try await timeToRequest(still, shots, closeUps: 0))
            with.append(try await timeToRequest(circle, shots, closeUps: 1))
        }
        let (slow, fast) = (with.sorted()[Self.runs / 2], without.sorted()[Self.runs / 2])
        print("release to request: \(fast) without a mark, \(slow) with one")
        XCTAssertLessThan(slow - fast, .milliseconds(30))
    }

    /// With everything that the real window does at each step, but no window.
    func testOneReadOfThePointerIsNothingToAFrame() {
        var place = CGPoint.zero
        let trail = PointerTrail(pointer: { place }, isMotionReduced: { false })
        let window = TrailWindow(trail, displays: { [TwoDisplays.laptop.frame] }) { _, _ in .init(show: {}, fade: { $0() }, close: {}) }
        trail.begin()
        let start = ProcessInfo.processInfo.systemUptime + 1
        let circle = ScriptedPointer([.around(CGRect(x: 300, y: 300, width: 500, height: 400), seconds: 4.5)])
        let took = ContinuousClock().measure {
            for step in 0 ..< 270 {
                place = circle.place(after: Double(step) / 60)
                trail.read(at: start + Double(step) / 60)
            }
        }
        XCTAssertEqual(window.count, 1)
        trail.drop()
        print("one read of the pointer: \(took / 270)")
        XCTAssertLessThan(took / 270, .milliseconds(5))
    }
}
