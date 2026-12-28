import WispCore
import XCTest
@testable import Wisp

/// "Bring back the rank nullity board" finds nothing if the recognizer has written something else.
@MainActor
final class ExpectedWordsTests: XCTestCase {
    func testWhatIsExpectedGetsToTheEars() {
        let ears = ChoosyEars()
        Dictation(ears: ears).expect(RareWords.expected(with: ["Login flow"]))
        XCTAssertTrue(ears.expected.contains("Login flow"))
        XCTAssertTrue(ears.expected.contains("nullity"))
    }
}
