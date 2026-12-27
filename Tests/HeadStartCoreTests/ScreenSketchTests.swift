import XCTest
@testable import HeadStartCore

final class ScreenSketchTests: XCTestCase {
    private func sketch(width: Int = 20, height: Int = 20, _ change: (inout [UInt8]) -> Void = { _ in }) throws -> ScreenSketch {
        var cells = [UInt8](repeating: 100, count: width * height * 4)
        change(&cells)
        return try XCTUnwrap(ScreenSketch(width: width, cells: cells))
    }

    func testAFewCellsAndSmallDifferencesDoNotCount() throws {
        let plain = try sketch()
        XCTAssertTrue(plain.isLike(plain))
        XCTAssertTrue(try sketch { cells in for cell in 0..<8 { cells[cell * 4] = 255 } }.isLike(plain))
        XCTAssertFalse(try sketch { cells in for cell in 0..<9 { cells[cell * 4] = 255 } }.isLike(plain))
        XCTAssertTrue(try sketch { cells in cells = cells.map { $0 + 16 } }.isLike(plain))
        XCTAssertFalse(try sketch { cells in cells = cells.map { $0 + 17 } }.isLike(plain))
    }

    func testAnyColorCountsAndTheUnusedByteDoesNot() throws {
        let plain = try sketch()
        for color in 0..<4 {
            let other = try sketch { cells in for cell in 0..<50 { cells[cell * 4 + color] = 0 } }
            XCTAssertEqual(other.isLike(plain), color == 3)
        }
    }

    func testOtherSizesAreNeverAlike() throws {
        XCTAssertFalse(try sketch(width: 10, height: 40).isLike(try sketch()))
        XCTAssertFalse(try sketch(height: 21).isLike(try sketch()))
        XCTAssertNil(ScreenSketch(width: 0, cells: [1, 2, 3, 4]))
        XCTAssertNil(ScreenSketch(width: 2, cells: [1, 2, 3, 4]))
        XCTAssertNil(ScreenSketch(width: 1, cells: []))
    }
}
