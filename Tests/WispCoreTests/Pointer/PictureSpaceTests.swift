import CoreGraphics
import XCTest
@testable import WispCore

final class PictureSpaceTests: XCTestCase {
    private let monitor = CGRect(x: 1512, y: -300, width: 2560, height: 1440)
    private let picture = PixelSize(width: 1600, height: 900)

    func testAnAreaIsWhereTheMapperPutsItBack() throws {
        for area in [CGRect(x: 1600, y: 200, width: 300, height: 80), CGRect(x: 3900, y: -290, width: 60, height: 44)] {
            let pixels = try XCTUnwrap(PictureSpace.pixels(of: area, image: picture, displayFrame: monitor))
            let corner = CoordinateMapper.globalPoint(x: pixels.minX, y: pixels.minY, image: picture, displayFrame: monitor)
            let opposite = CoordinateMapper.globalPoint(x: pixels.maxX, y: pixels.maxY, image: picture, displayFrame: monitor)
            XCTAssertEqual(corner.x, area.minX, accuracy: 0.001)
            XCTAssertEqual(corner.y, area.maxY, accuracy: 0.001, "The top of the picture is the top of the display")
            XCTAssertEqual(opposite.x, area.maxX, accuracy: 0.001)
            XCTAssertEqual(opposite.y, area.minY, accuracy: 0.001)
        }
    }

    func testOnlyThePartOnTheDisplayIsMeant() {
        XCTAssertEqual(
            PictureSpace.part(of: CGRect(x: 1462, y: 1100, width: 100, height: 100), on: monitor), CGRect(x: 0, y: 0, width: 50, height: 40)
        )
        XCTAssertNil(PictureSpace.part(of: CGRect(x: 0, y: 0, width: 100, height: 100), on: monitor))
        XCTAssertNil(PictureSpace.pixels(of: CGRect(x: 1412, y: 0, width: 100, height: 100), image: picture, displayFrame: monitor), "Its edge")
    }
}
