import WispVisuals
import XCTest
@testable import WispPlots

final class PlotPainterTests: XCTestCase {
    func testLeavesWhatItDoesNotKnowToThePlainPainter() {
        let stage = Stage(kind: .sketch).applying(.board(kind: .sketch, title: "Empty"))
        XCTAssertTrue(StageScene(Reel(stage), theme: .light, painters: [PlotPainter()]).marks(at: 0).isEmpty)
    }
}
