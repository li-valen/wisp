import CoreGraphics
import XCTest
@testable import WispCore

// MARK: - ImageSizing

final class ImageSizingTests: XCTestCase {
    private let standardEdge = 1568
    private let standardTokens = 1568

    private func size(_ width: Int, _ height: Int) -> PixelSize {
        PixelSize(width: width, height: height)
    }

    func testReturnsImagesWithinTheLimitsUnchanged() {
        for image in [size(1, 1), size(1600, 1035), size(2560, 1440), size(2576, 1449), size(1449, 2576)] {
            XCTAssertEqual(ImageSizing.claudeSize(for: image), image)
        }
    }

    // Expected values come from running the documented Python reference.
    func testMatchesTheReferenceForCommonDisplays() {
        let cases: [(native: PixelSize, expected: PixelSize)] = [
            (size(2880, 1800), size(2420, 1512)),
            (size(3024, 1964), size(2380, 1546)),
            (size(3456, 2234), size(2383, 1540)),
            (size(3840, 2160), size(2576, 1449)),
            (size(5120, 2880), size(2576, 1449)),
            (size(6016, 3384), size(2576, 1449)),
            (size(5120, 1440), size(2576, 724)),
            (size(4000, 4000), size(1932, 1932)),
        ]
        for (native, expected) in cases {
            XCTAssertEqual(ImageSizing.claudeSize(for: native), expected, "\(native)")
        }
    }

    func testMatchesTheReferenceForTheStandardTier() {
        XCTAssertEqual(
            ImageSizing.claudeSize(for: size(1920, 1080), maxEdge: standardEdge, maxTokens: standardTokens),
            size(1456, 819)
        )
        XCTAssertEqual(
            ImageSizing.claudeSize(for: size(1075, 1520), maxEdge: standardEdge, maxTokens: standardTokens),
            size(924, 1307)
        )
    }

    func testRoundsExactHalvesToTheEvenNeighbor() {
        // Short edges here land on 1512.5, 952.5 and 892.5; rounding away from zero would be one pixel taller.
        XCTAssertEqual(ImageSizing.claudeSize(for: size(3552, 2200)), size(2442, 1512))
        XCTAssertEqual(
            ImageSizing.claudeSize(for: size(1520, 1140), maxEdge: standardEdge, maxTokens: standardTokens),
            size(1270, 952)
        )
        XCTAssertEqual(
            ImageSizing.claudeSize(for: size(1568, 1020), maxEdge: standardEdge, maxTokens: standardTokens),
            size(1372, 892)
        )
    }

    func testPortraitIsTheTransposeOfLandscape() {
        for landscape in [size(3840, 2160), size(3024, 1964), size(3552, 2200)] {
            let resized = ImageSizing.claudeSize(for: landscape)
            let portrait = ImageSizing.claudeSize(for: size(landscape.height, landscape.width))
            XCTAssertEqual(portrait, size(resized.height, resized.width))
        }
    }

    func testExtremeAspectRatiosKeepAtLeastOnePixel() {
        XCTAssertEqual(ImageSizing.claudeSize(for: size(20000, 10)), size(2576, 1))
        XCTAssertEqual(ImageSizing.claudeSize(for: size(10, 20000)), size(1, 2576))
    }

    func testHonorsACustomEdgeInWholePatches() {
        // 1600 is not a multiple of 28, so the longest edge that fits is 57 patches, or 1596 px.
        let resized = ImageSizing.claudeSize(for: size(3024, 1964), maxEdge: 1600)
        XCTAssertEqual(resized, size(1596, 1037))
    }

    func testResizingIsIdempotent() {
        for native in [size(3024, 1964), size(3456, 2234), size(5120, 2880), size(2160, 3840), size(3552, 2200)] {
            let once = ImageSizing.claudeSize(for: native)
            XCTAssertEqual(ImageSizing.claudeSize(for: once), once)
        }
    }

    func testReturnsEmptyOrHugeSizesWithoutTrapping() {
        XCTAssertEqual(ImageSizing.claudeSize(for: size(0, 0)), size(0, 0))
        XCTAssertEqual(ImageSizing.claudeSize(for: size(5000, 0)), size(5000, 0))
        XCTAssertEqual(ImageSizing.claudeSize(for: size(-4, 9000)), size(-4, 9000))
        XCTAssertEqual(ImageSizing.claudeSize(for: size(Int.max, Int.max)), size(1932, 1932))
    }
}

// MARK: - CoordinateMapper

final class CoordinateMapperTests: XCTestCase {
    private let image = PixelSize(width: 1000, height: 500)
    private let primary = CGRect(x: 0, y: 0, width: 2000, height: 1000)

    /// Arrangements around a 1512 x 982 primary display, in AppKit global coordinates.
    private let displays: [CGRect] = [
        CGRect(x: 0, y: 0, width: 1512, height: 982),
        CGRect(x: -1920, y: 0, width: 1920, height: 1080),
        CGRect(x: 0, y: -1080, width: 1920, height: 1080),
        CGRect(x: -2560, y: -1440, width: 2560, height: 1440),
        CGRect(x: -1080, y: -469, width: 1080, height: 1920),
        CGRect(x: 1512, y: 982, width: 1920, height: 1080),
    ]

    private func assertPoint(
        _ actual: CGPoint, _ x: Double, _ y: Double,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(actual.x, x, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(actual.y, y, accuracy: 1e-6, file: file, line: line)
    }

    private func map(_ x: Double, _ y: Double, on display: CGRect) -> CGPoint {
        CoordinateMapper.globalPoint(x: x, y: y, image: image, displayFrame: display)
    }

    func testFlipsTheVerticalAxisOnThePrimaryDisplay() {
        assertPoint(map(250, 100, on: primary), 500, 800)
        assertPoint(map(500, 250, on: primary), 1000, 500)
    }

    func testMapsOntoADisplayLeftOfThePrimary() {
        assertPoint(map(250, 100, on: CGRect(x: -1920, y: 0, width: 1920, height: 1080)), -1440, 864)
    }

    func testMapsOntoADisplayBelowThePrimary() {
        assertPoint(map(250, 100, on: CGRect(x: 0, y: -1080, width: 1920, height: 1080)), 480, -216)
    }

    func testMapsOntoADisplayBelowAndLeftOfThePrimary() {
        assertPoint(map(750, 400, on: CGRect(x: -2560, y: -1440, width: 2560, height: 1440)), -640, -1152)
    }

    func testMapsOntoAPortraitDisplayStraddlingTheOrigin() {
        let point = CoordinateMapper.globalPoint(
            x: 540, y: 1440,
            image: PixelSize(width: 1080, height: 1920),
            displayFrame: CGRect(x: -1080, y: -469, width: 1080, height: 1920)
        )
        assertPoint(point, -540, 11)
    }

    func testScalesEachAxisIndependently() {
        // Resizing rounds the short edge, so the two scale factors differ slightly.
        let point = CoordinateMapper.globalPoint(
            x: 1596, y: 1037,
            image: PixelSize(width: 1596, height: 1037),
            displayFrame: CGRect(x: 0, y: 0, width: 1512, height: 982)
        )
        assertPoint(point, 1512, 0)
    }

    func testMapsImageCornersToDisplayCorners() {
        for display in displays {
            assertPoint(map(0, 0, on: display), display.minX, display.maxY)
            assertPoint(map(1000, 0, on: display), display.maxX, display.maxY)
            assertPoint(map(0, 500, on: display), display.minX, display.minY)
            assertPoint(map(1000, 500, on: display), display.maxX, display.minY)
        }
    }

    func testClampsPointsOutsideTheImage() {
        for display in displays {
            XCTAssertEqual(map(-50, -50, on: display), map(0, 0, on: display))
            XCTAssertEqual(map(9999, 9999, on: display), map(1000, 500, on: display))
            XCTAssertEqual(map(.infinity, -.infinity, on: display), map(1000, 0, on: display))
        }
    }

    func testResultIsAlwaysContainedInItsOwnDisplay() {
        // CGRect.contains excludes maxX and maxY, which may belong to a neighboring display.
        for display in displays {
            for x in [-10.0, 0, 333.3, 1000, 5000] {
                for y in [-10.0, 0, 77.7, 500, 5000] {
                    XCTAssertTrue(display.contains(map(x, y, on: display)), "(\(x), \(y)) on \(display)")
                }
            }
        }
    }

    func testFallsBackToFiniteValuesForUnusableInput() {
        assertPoint(map(.nan, .nan, on: primary), 1000, 500)
        assertPoint(
            CoordinateMapper.globalPoint(x: 5, y: 5, image: PixelSize(width: 0, height: 0), displayFrame: primary),
            1000, 500
        )
    }
}

// MARK: - FlightPath

final class FlightPathTests: XCTestCase {
    private let samples = Array(stride(from: 0.0, through: 1.0, by: 0.01))

    /// Flights in every direction, including vertical ones and ones that cross onto negative-origin displays.
    private let flights: [(from: CGPoint, to: CGPoint)] = [
        (CGPoint(x: 100, y: 100), CGPoint(x: 900, y: 100)),
        (CGPoint(x: 900, y: 100), CGPoint(x: 100, y: 100)),
        (CGPoint(x: 400, y: 100), CGPoint(x: 400, y: 800)),
        (CGPoint(x: 400, y: 800), CGPoint(x: 400, y: 100)),
        (CGPoint(x: 700, y: 500), CGPoint(x: -1440.3, y: -864.7)),
        (CGPoint(x: -2000, y: -900), CGPoint(x: 1200, y: 700)),
    ]

    func testStartsAndLandsExactlyOnTheEndpoints() {
        for flight in flights {
            let path = FlightPath(from: flight.from, to: flight.to)
            XCTAssertEqual(path.point(at: 0), flight.from)
            XCTAssertEqual(path.point(at: 1), flight.to)
        }
    }

    func testClampsProgressOutsideZeroToOne() {
        let path = FlightPath(from: flights[4].from, to: flights[4].to)
        XCTAssertEqual(path.point(at: -3), path.point(at: 0))
        XCTAssertEqual(path.point(at: 7), path.point(at: 1))
        XCTAssertEqual(path.angle(at: -3), path.angle(at: 0))
        XCTAssertEqual(path.angle(at: 7), path.angle(at: 1))
        XCTAssertEqual(path.point(at: .nan), flights[4].from)
    }

    func testDurationGrowsWithDistanceWithinBounds() {
        let origin = CGPoint.zero
        let durations = [1.0, 300, 700, 1000, 3000, 20000].map {
            FlightPath(from: origin, to: CGPoint(x: $0, y: 0)).duration
        }
        XCTAssertEqual(durations, durations.sorted())
        XCTAssertLessThan(durations[2], durations[3])
        XCTAssertGreaterThan(durations[0], 0)
        XCTAssertEqual(durations[4], durations[5], "very long flights share the maximum duration")
    }

    func testAFlightThatSomethingWaitsForIsNeverLonger() {
        for flight in flights {
            let path = FlightPath(from: flight.from, to: flight.to, within: 0.16)
            XCTAssertEqual(path.duration, 0.16)
            XCTAssertEqual(path.point(at: 1), flight.to)
        }
    }

    func testDurationDoesNotDependOnDirection() {
        for flight in flights {
            XCTAssertEqual(
                FlightPath(from: flight.from, to: flight.to).duration,
                FlightPath(from: flight.to, to: flight.from).duration,
                accuracy: 1e-12
            )
        }
    }

    func testArcBowsUpwardOnHorizontalFlights() {
        for flight in flights.prefix(2) {
            let middle = FlightPath(from: flight.from, to: flight.to).point(at: 0.5)
            XCTAssertEqual(middle.x, 500, accuracy: 1e-9)
            XCTAssertGreaterThan(middle.y, 100)
        }
    }

    func testVerticalFlightsStillCurve() {
        for flight in flights[2...3] {
            let middle = FlightPath(from: flight.from, to: flight.to).point(at: 0.5)
            XCTAssertNotEqual(middle.x, 400, accuracy: 1)
        }
    }

    func testAlwaysMovesTowardTheTarget() {
        for flight in flights {
            let path = FlightPath(from: flight.from, to: flight.to)
            let heading = CGVector(dx: flight.to.x - flight.from.x, dy: flight.to.y - flight.from.y)
            let progress = samples.map { t -> Double in
                let point = path.point(at: t)
                return (point.x - flight.from.x) * heading.dx + (point.y - flight.from.y) * heading.dy
            }
            for (earlier, later) in zip(progress, progress.dropFirst()) {
                XCTAssertGreaterThan(later, earlier)
            }
        }
    }

    func testEasesInAndOut() {
        let path = FlightPath(from: .zero, to: CGPoint(x: 1000, y: 0))
        let firstStep = path.point(at: 0.05).x
        let middleStep = path.point(at: 0.525).x - path.point(at: 0.475).x
        let lastStep = 1000 - path.point(at: 0.95).x
        XCTAssertLessThan(firstStep, middleStep)
        XCTAssertLessThan(lastStep, middleStep)
    }

    func testAngleFollowsTheDirectionOfTravel() {
        for flight in flights {
            let path = FlightPath(from: flight.from, to: flight.to)
            for t in stride(from: 0.1, through: 0.9, by: 0.1) {
                let before = path.point(at: t - 0.0005)
                let after = path.point(at: t + 0.0005)
                let measured = atan2(after.y - before.y, after.x - before.x)
                // Compare as directions, because angle(at:) may run past half a turn.
                XCTAssertEqual(cos(path.angle(at: t) - measured), 1, accuracy: 1e-5)
            }
        }
    }

    func testAngleNeverJumps() {
        // A leftward arc passes through half a turn, where a bare atan2 would flip sign mid-flight.
        for flight in flights {
            let path = FlightPath(from: flight.from, to: flight.to)
            let angles = samples.map(path.angle(at:))
            for (earlier, later) in zip(angles, angles.dropFirst()) {
                XCTAssertLessThan(abs(later - earlier), 0.05)
            }
        }
    }

    func testZeroLengthFlightStaysPutWithFiniteValues() {
        let here = CGPoint(x: -300, y: -200)
        let path = FlightPath(from: here, to: here)
        XCTAssertGreaterThan(path.duration, 0)
        for t in samples {
            XCTAssertEqual(path.point(at: t).x, here.x, accuracy: 1e-9)
            XCTAssertEqual(path.point(at: t).y, here.y, accuracy: 1e-9)
            XCTAssertEqual(path.angle(at: t), 0)
        }
    }
}
