import WispVisuals
import XCTest
@testable import WispVideo

final class InkFilmTests: XCTestCase {
    func testAlwaysComesToAnEnd() async {
        var last: VideoProgress?
        for await progress in InkFilm().progress(of: VideoOrder(StageScene(Reel(Stage(kind: .plot)), painters: []), title: "Empty")) { last = progress }
        XCTAssertNotNil(last)
    }
}
