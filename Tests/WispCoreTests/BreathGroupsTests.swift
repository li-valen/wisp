import WispCore
import XCTest

final class BreathGroupsTests: XCTestCase {
    func testAShortSentenceStaysWhole() {
        let sentence = "Select the cells you want, then choose Chart in the toolbar."
        XCTAssertEqual(BreathGroups.split(sentence), [sentence])
    }

    func testAMarkIsTheBestPlace() {
        XCTAssertEqual(
            BreathGroups.split("Although the storm had passed by midnight, the river kept rising for two more days and nobody slept."),
            ["Although the storm had passed by midnight,", "the river kept rising for two more days and nobody slept."])
    }

    func testWithoutAMarkItCutsBeforeANewThoughtAndSoundsUnfinished() {
        let pieces = BreathGroups.split(
            "You can change how large the text looks in the window by opening the settings and dragging the slider there.")
        XCTAssertEqual(pieces.count, 2)
        XCTAssertTrue(pieces[0].hasSuffix(","))
        XCTAssertFalse(pieces[1].hasSuffix(","))
    }

    func testNoWordIsLostAndNoPieceIsTooLong() {
        let words = (1...60).map { "word\($0)" }
        let pieces = BreathGroups.split(words.joined(separator: " ") + ".")
        XCTAssertEqual(pieces.joined(separator: " ").filter { $0 != "," }, words.joined(separator: " ") + ".")
        XCTAssertGreaterThan(pieces.count, 3)
        XCTAssertTrue(pieces.allSatisfy { $0.count <= BreathGroups.longest + 1 })
    }

    func testNumbersCountForWhatTheySoundLike() {
        XCTAssertGreaterThan(BreathGroups.split("The totals are 1234567, 7654321, 2345671 and 1726354 for the four quarters.").count, 1)
        XCTAssertGreaterThan(BreathGroups.split("P(A|B) = P(B|A) P(A) / P(B), which is what Bayes said.").count, 1)
    }

    func testAWordThatIsTooLongIsLeftAlone() {
        let word = String(repeating: "a", count: 200)
        XCTAssertEqual(BreathGroups.split(word), [word])
        XCTAssertEqual(BreathGroups.split(""), [""])
    }
}
