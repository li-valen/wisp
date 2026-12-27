import WispVisuals
import XCTest
@testable import WispSketch

final class SketchPainterTests: XCTestCase {
    func testLeavesWhatItDoesNotKnowToThePlainPainter() {
        let stage = Stage(kind: .sketch).applying(.board(kind: .sketch, title: "Empty"))
        XCTAssertTrue(StageScene(Reel(stage), theme: .light, painters: [SketchPainter()]).marks(at: 0).isEmpty)
    }
}
