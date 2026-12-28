import CoreGraphics
import WispCanvas
import XCTest
@testable import WispPlots
@testable import WispVisuals

/// What only holds with the changes to the shared types.
final class PlotRoomTests: XCTestCase {
    func testCirclesOnAPlotAreRoundWhereTheViewAllowsIt() {
        for (x, y, isRound) in [(-5.0 ... 5, -5.0 ... 5, true), (-3 ... 3, -2 ... 2, true), (-2.6 ... 6.8, -1.6 ... 1.6, true), (-2 ... 4, -1 ... 5, true), (0 ... 8.5, -1 ... 7, false), (-1 ... 3, -1 ... 7, false), (0 ... 50, 0 ... 40000, false)] {
            let room = brush(x: x, y: y).room
            XCTAssertEqual(abs(room.scale.width - room.scale.height) < 1e-9, isRound, "\(x) \(y)")
            XCTAssertTrue(room.x.lowerBound <= x.lowerBound + 1e-9 && room.x.upperBound >= x.upperBound - 1e-9 && room.y.lowerBound <= y.lowerBound + 1e-9 && room.y.upperBound >= y.upperBound - 1e-9)
        }
    }

    func testAnAxisAlongTheEdgeHasRoomForItsNumbers() {
        for (x, y) in [(0.0 ... 50, 0.0 ... 40000), (90 ... 110, 5 ... 6), (0 ... 4 * .pi, -9 ... 1), (-10 ... -5, -8 ... -2)] {
            let brush = brush(x: x, y: y)
            let room = brush.room, zero = room.point(Spot(max(x.lowerBound, 0), y.contains(0) ? 0 : y.lowerBound))
            for frame in PlotGround(brush).marks.filter(\.isWords).map({ $0.bounds.insetBy(dx: 3, dy: 3) }) {
                XCTAssertTrue(frame.maxX < zero.x || frame.minY > zero.y || x.lowerBound < 0, "\(x) \(y) \(frame)")
            }
        }
    }
}
