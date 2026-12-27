import WispVisuals
import XCTest
@testable import WispVideo

final class InkFilmTests: XCTestCase {
    func testAlwaysComesToAnEnd() async {
        var last: VideoProgress?
        for await progress in InkFilm().progress(of: VideoOrder(Reel(Stage(kind: .plot)), isDark: false)) { last = progress }
        XCTAssertNotNil(last)
    }
}
