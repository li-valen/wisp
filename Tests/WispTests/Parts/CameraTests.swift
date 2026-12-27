import WispCore
import XCTest
@testable import Wisp

/// Which displays are captured, in which order, and when an earlier search may be used.
@MainActor
final class CameraTests: XCTestCase {
    private final class Counter { var searches = 0 }

    private static let frames = [0, 1, 2].map { CGRect(x: $0 * 100, y: 0, width: 100, height: 80) }
    private static let picture = SyntheticScreen.blank(PixelSize(width: 10, height: 8))

    /// The picture of the first display takes longest, so an order by arrival would be noticed.
    private static func shots(_ frames: [CGRect]? = nil, hidesWisp: Bool = true) -> [Shot] {
        let picture = picture
        return (frames ?? Self.frames).enumerated().map { index, frame in
            Shot(displayFrame: frame, hidesWisp: hidesWisp) {
                try await Task.sleep(for: .milliseconds(200 - index * 80))
                return picture
            }
        }
    }

    private func camera(_ counter: Counter = Counter(), pointer: CGPoint = CGPoint(x: 150, y: 80)) -> Camera {
        Camera(
            find: { counter.searches += 1; return Self.shots() }, displayFrames: { Self.frames }, pointer: { pointer }
        )
    }

    func testTheScreenWithThePointerIsNumberOne() async throws {
        let screens = try await camera().capture()
        XCTAssertEqual(screens.map(\.displayFrame), [1, 0, 2].map { Self.frames[$0] })
        XCTAssertEqual(screens.map(\.hasCursor), [true, false, false])
        XCTAssertEqual(
            screens.map(\.image.label),
            ["Screen 1 of 3, with the mouse pointer on it", "Screen 2 of 3", "Screen 3 of 3"]
        )
    }

    /// The pointer is on Wisp's panel, which no picture shows. The screen it is on still comes first.
    func testAPointerThatMeansNothingIsInNoPicture() async throws {
        let shots = Self.shots().map { shot in
            var shot = shot
            shot.withoutPointer = { [frame = shot.displayFrame] in
                Shot(displayFrame: frame, hidesWisp: true) { await SyntheticScreen.blank(PixelSize(width: 20, height: 16)) }
            }
            return shot
        }
        let camera = Camera(find: { shots }, displayFrames: { Self.frames }, pointer: { CGPoint(x: 150, y: 80) })
        let screens = try await camera.capture(isPointing: false)
        XCTAssertEqual(screens.map(\.displayFrame), [1, 0, 2].map { Self.frames[$0] })
        XCTAssertEqual(screens.map(\.hasCursor), [false, false, false])
        XCTAssertEqual(screens.map(\.image.label), ["Screen 1 of 3", "Screen 2 of 3", "Screen 3 of 3"])
        XCTAssertEqual(screens.map(\.image.size.width), [20, 20, 20])
        let usual = try await camera.capture()
        XCTAssertEqual(usual.map(\.image.size.width), [10, 10, 10])
    }

    func testMacOSIsToldToLeaveItOut() {
        for showsPointer in [true, false] {
            let configuration = ScreenCapture.configuration(for: PixelSize(width: 1600, height: 1038), showsPointer: showsPointer)
            XCTAssertEqual(configuration.showsCursor, showsPointer)
            XCTAssertEqual([configuration.width, configuration.height], [1600, 1038])
        }
    }

    func testPicturesAreTakenAtTheSameTime() async throws {
        let started = ContinuousClock.now
        _ = try await camera().capture()
        XCTAssertLessThan(started.duration(to: .now), .milliseconds(320), "One after the other takes 360 ms")
    }

    func testAnEarlierSearchSavesTheSearch() async throws {
        let counter = Counter()
        let screens = try await camera(counter).capture(found: Task { Self.shots() })
        XCTAssertEqual(screens.count, 3)
        XCTAssertEqual(counter.searches, 0)
    }

    func testAnEarlierSearchIsRepeatedWhenItNoLongerFits() async throws {
        let outdated: [Task<[Shot], Error>] = [
            Task { Self.shots(Array(Self.frames.dropLast())) },
            Task { Self.shots(Self.frames.map { $0.offsetBy(dx: 0, dy: 10) }) },
            Task { Self.shots(hidesWisp: false) },
            Task { throw ScreenCaptureError.permissionNeeded },
        ]
        for earlier in outdated {
            let counter = Counter()
            let screens = try await camera(counter).capture(found: earlier)
            XCTAssertEqual(screens.count, 3)
            XCTAssertEqual(counter.searches, 1)
        }
    }

    func testOneFailedDisplayFailsTheCapture() async throws {
        let broken = Shot(displayFrame: Self.frames[0], hidesWisp: true) { throw ScreenCaptureError.captureFailed("x") }
        let camera = Camera(find: { [broken] + Self.shots().dropFirst() }, displayFrames: { Self.frames })
        do {
            _ = try await camera.capture()
            XCTFail("The numbers of the other screens would be wrong")
        } catch {
            XCTAssertEqual(error as? ScreenCaptureError, .captureFailed("x"))
        }
    }

    func testNoDisplayIsAnError() async throws {
        do {
            _ = try await Camera(find: { [] }).capture()
            XCTFail("There is nothing to send")
        } catch {
            XCTAssertEqual(error as? ScreenCaptureError, .noDisplay)
        }
    }
}
