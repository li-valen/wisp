import XCTest
@testable import WispCore

final class TranscriptTests: XCTestCase {
    private func text(_ heard: [String]) -> String {
        heard.reduce(Transcript()) { $0.hearing($1) }.text
    }

    func testRevisionsReplaceEachOther() {
        XCTAssertEqual(text(["Where", "Where is", "Wear is the", "Where is the save button?"]), "Where is the save button?")
    }

    func testRestartWithAnotherFirstLetterKeepsTheEarlierWords() {
        XCTAssertEqual(text(["What does this button do", "and", "And how do I hide it"]), "What does this button do And how do I hide it")
    }

    func testRestartWithTheSameFirstLetterKeepsTheEarlierWords() {
        XCTAssertEqual(
            text(["What is", "What is this window?", "What", "What does", "What does it do?"]),
            "What is this window? What does it do?"
        )
        XCTAssertEqual(text(["The blue button here", "the", "the red one too"]), "The blue button here the red one too")
    }

    func testRepeatOfTheWholeTextIsNotAddedTwice() {
        XCTAssertEqual(text(["What is this window?", "What", "What is this window?"]), "What is this window?")
        XCTAssertEqual(
            text(["What is this window?", "What does it do?", "What is this window? What does it do?"]),
            "What is this window? What does it do?"
        )
    }

    func testShortTextsAreStillRevised() {
        XCTAssertEqual(text(["Its a", "I"]), "I")
    }

    func testSettledStretchesStayAndAreNotRepeated() {
        let first = Transcript().hearing("Open the settings.").settling()
        XCTAssertEqual(first.hearing("Open the settings.").text, "Open the settings.")
        XCTAssertEqual(first.hearing("Open").hearing("Open the second tab").text, "Open the settings. Open the second tab")
        XCTAssertEqual(first.hearing("   ").text, "Open the settings.")
    }
}
