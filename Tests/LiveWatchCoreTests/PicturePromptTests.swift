import LiveWatchCore
import XCTest

final class PicturePromptTests: XCTestCase {
    func testAWholeScreenIsNamedAsWispNamesItToday() {
        XCTAssertEqual(
            PicturePrompt.label(number: 1, of: 1, hasPointer: true), "The only screen, with the mouse pointer on it"
        )
        XCTAssertEqual(PicturePrompt.label(number: 1, of: 1, hasPointer: false), "The only screen")
        XCTAssertEqual(
            PicturePrompt.label(number: 1, of: 2, hasPointer: true), "Screen 1 of 2, with the mouse pointer on it"
        )
        XCTAssertEqual(PicturePrompt.label(number: 2, of: 2, hasPointer: false), "Screen 2 of 2")
    }

    func testAScreenThatCameLaterIsNotTheFifthOfTwo() {
        XCTAssertEqual(PicturePrompt.label(number: 5, of: 2, hasPointer: false), "Screen 5")
    }

    func testAPartSaysWhoseItIsAndHowItsPixelsAreWritten() {
        XCTAssertEqual(
            PicturePrompt.label(part: 3, of: 1), "Screen 3 (s3), only the part of screen 1 that changed"
        )
    }

    func testTheInstructionsAreShortAndSayWhatIsNew() {
        let text = PicturePrompt.instructions
        XCTAssertLessThanOrEqual(text.count, 400)
        for words in ["without a picture", "part of a screen", "number of its own", "s3"] {
            XCTAssertTrue(text.contains(words), words)
        }
        XCTAssertFalse(text.contains("@do"), "Wisp also answers without doing anything")
    }
}
