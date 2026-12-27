import WispVisuals
import XCTest
@testable import WispLinear

final class LinearPainterTests: XCTestCase {
    func testLeavesWhatItDoesNotKnowToThePlainPainter() {
        let stage = Stage(kind: .sketch).applying(.board(kind: .sketch, title: "Empty"))
        XCTAssertTrue(StageScene(Reel(stage), theme: .light, painters: [LinearPainter()]).marks(at: 0).isEmpty)
    }
}
