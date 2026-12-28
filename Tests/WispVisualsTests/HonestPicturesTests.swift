import CoreGraphics
import WispCanvas
import XCTest
@testable import WispVisuals

/// What is on the paper is true, and whatever is missing is said.
final class HonestPicturesTests: XCTestCase {
    /// A sketch without ranges stands in the middle of its paper, and one drawing alone does not fill all of it.
    func testASketchIsComposed() throws {
        let one = StageScene(try reel("@board sketch \"One\"\n@put p stamp person 3,3 2 \"You\""), painters: [])
        XCTAssertLessThan(2 * one.room.scale.height, 160)
        let many = StageScene(try reel("@board sketch \"Many\"\n@put a stamp box 1,1 2 \"A\"\n@put b stamp box 9,1 2 \"B\"\n@put c stamp box 5,5 2 \"C\""), painters: [])
        let box = ["a", "b", "c"].compactMap { many.reel.still.figure($0) }.flatMap(many.inked).map(\.bounds).reduce(CGRect.null) { $0.union($1) }
        XCTAssertEqual(box.midX, many.room.area.midX, accuracy: 12)
        XCTAssertEqual(box.midY, many.room.area.midY, accuracy: 26, "with room for the names below")
    }
}
