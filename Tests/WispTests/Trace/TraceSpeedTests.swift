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

    /// From the moment the words and pictures are there to the request.
    private func timeAfterTheWords(_ pointer: ScriptedPointer, _ shots: [Shot], closeUps: Int) async throws -> Duration {
        let app = try app(pointer, shots: { shots })
        var reached: [Milestone: ContinuousClock.Instant] = [:]
        app.onMilestone = { reached[$0] = .now }
        try await askAloud(app, pointer)
        XCTAssertEqual(try sent().count, 3 + closeUps * 2)
        await app.shutdown()
        let ready = max(try XCTUnwrap(reached[.transcript]), try XCTUnwrap(reached[.pictures]))
        return ready.duration(to: try XCTUnwrap(reached[.asked]))
    }

    /// From the release to all pictures, close-ups included.
    private func timeForPictures(_ app: AppState, _ marks: [PointerMark]) async throws -> Duration {
        try await ContinuousClock().measure {
            async let screens = app.camera.capture()
            async let traced = app.lookCloser(at: Traced(marks, on: app.drawings.boards), found: nil)
            let (count, closeUps) = (try await screens.count, await traced.closeUps.count)
            XCTAssertEqual([count, closeUps], [1, marks.count])
        }
    }

    private static func median(_ times: [Duration]) -> Duration { times.sorted()[times.count / 2] }

    /// How long the words take is left out. It swings by a tenth of a second with the moment of the release, because sound arrives
    /// in pieces, and a mark has no part in it. All else that happens from the release to the request is in here.
    func testOneMarkAddsLessThan30MillisecondsToTheRelease() async throws {
        let (shots, box) = (Self.camera(), CGRect(x: 300, y: 300, width: 400, height: 250))
        let circle = ScriptedPointer([.around(box), .rest(at: CGPoint(x: 500, y: 550), seconds: 0.3)])
        let still = ScriptedPointer([.rest(at: CGPoint(x: 500, y: 550), seconds: 1)])
        let (camera, mark) = (try app(still, shots: { shots }), PointerMark.loop(ScriptedPointer.Leg.around(box).line))
        var (with, without) = ([Duration](), [Duration]())
        for _ in 0 ..< Self.runs {
            without.append(try await timeForPictures(camera, []) + timeAfterTheWords(still, shots, closeUps: 0))
            with.append(try await timeForPictures(camera, [mark]) + timeAfterTheWords(circle, shots, closeUps: 1))
        }
        await camera.shutdown()
        print("release to request, without the words: \(Self.median(without)) without a mark, \(Self.median(with)) with one")
        XCTAssertLessThan(Self.median(with) - Self.median(without), .milliseconds(30))
    }

    /// With everything that the real window does at each step, but no window.
    func testOneReadOfThePointerIsNothingToAFrame() {
        var place = CGPoint.zero
        let trail = PointerTrail(pointer: { place })
        let window = TrailWindow(trail, displays: { [TwoDisplays.laptop.frame] }) { _, _ in .init(show: {}, fade: { $0() }, close: {}) }
        trail.begin()
        let start = ProcessInfo.processInfo.systemUptime + 1
        let (small, large) = (CGRect(x: 100, y: 100, width: 80, height: 70), CGRect(x: 300, y: 300, width: 500, height: 400))
        let circle = ScriptedPointer([.around(small, seconds: 0.5), .around(large, seconds: 4)])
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
