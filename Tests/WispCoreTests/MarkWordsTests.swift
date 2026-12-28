import XCTest
@testable import WispCore

/// "Keep that there" and "clear that". Whole sentences only.
final class MarkWordsTests: XCTestCase {
    func testKeeping() {
        for sentence in [
            "Keep that there", "Keep that there, please.", "Okay, keep it there.", "Can you keep that there?", "Leave that up", "Leave them there", "Keep this",
            "Keep the marks", "Keep those marks there", "Leave the circle there", "Keep that on the screen", "Leave it on the screen, please", "Keep that line there",
            "Keep the highlight", "Pin that", "Don't clear that", "Don’t remove the marks", "Wisp, keep your drawing there", "Could you leave the arrow there?",
            "Keep that one", "Keep that one there", "Keep that there until I'm done", "Keep that there for a bit", "Keep it on my screen", "Let that stay", "Keep both", "Keep them all",
            "Keep that on", "Keep those up", "Leave that there for now", "Keep both of them there", "Let it stay there", "Keep that for a minute, please", "Leave that one up",
            "Keep the marks on", "No, keep that there", "Don't clear the marks", "Keep all the marks", "Keep that on the screen while I do that", "Don't take that away",
        ] { XCTAssertEqual(MarkWords.wish(in: sentence), .keep, sentence) }
    }

    func testClearing() {
        for sentence in ["Clear that", "Clear that, please.", "Okay clear it", "Clear this now", "Wipe that", "Take that away", "Take them away", "Can you clear those?", "Take that off the screen", "Clear that one", "Take it off my screen", "Clear both"] {
            XCTAssertEqual(MarkWords.wish(in: sentence), .clear(.that), sentence)
        }
        for sentence in ["Clear the marks", "Remove the marks", "Remove your marks please", "Clear your drawing", "Clear the circles", "Delete your marks", "Clear all the marks", "Take the marks away", "Hide the marks",
            "Clear marks", "Clear all marks", "Remove all marks", "Clear them all", "Get rid of the marks", "Get rid of all the marks", "Take the marks off the screen", "Take them all away", "Clear all of them", "Clear drawings"] {
            XCTAssertEqual(MarkWords.wish(in: sentence), .clear(.marks), sentence)
        }
        for sentence in ["Clear that mark", "Remove this drawing", "Clear the ring", "Get rid of that mark", "Clear the mark", "Take that circle off the screen"] {
            XCTAssertEqual(MarkWords.wish(in: sentence), .clear(.mark), sentence)
        }
        for sentence in ["Clear everything", "Clear the screen", "Clear it all", "Clear all", "Wipe everything", "Wipe the screen, please"] {
            XCTAssertEqual(MarkWords.wish(in: sentence), .clear(.everything), sentence)
        }
    }

    /// "Delete that" can be the file with the ring around it, and "leave it" means never mind.
    func testEverythingElseIsForClaude() {
        for sentence in [
            "Delete that", "Remove it", "Remove that", "Erase this", "Leave it", "Leave that", "Keep that in mind", "Keep that paragraph", "Keep going", "Clear the search field",
            "Clear that form", "Clear my downloads", "Clear", "Keep", "Is that clear?", "That's clear", "Keep the marks and explain step two", "Pin that tab", "Hide that",
            "Remove the box", "Remove the line", "What did you mark there?", "You marked the wrong one", "Take that", "", "Hide everything", "Don't",
            "Leave it on", "Keep it on", "Keep it up", "Leave it up", "Keep them on", "No, keep it", "No, keep that", "Don't delete that", "Don't remove it", "Don't hide that", "Don't erase this",
            "Get rid of that", "Remove them all", "Delete all of them", "Leave that for now", "Leave it for a bit", "Let it stay", "Let that go", "Keep one", "Clear one", "Take that off the list",
            "Remove all highlights", "Get rid of the box", "Keep that until Friday", "Let me see that", "Make it stay on top", "Do it for me", "Do that", "Open that", "Explain that there", "Put it there", "Get that",
        ] { XCTAssertNil(MarkWords.wish(in: sentence), sentence) }
    }

    // MARK: One mark by its name

    private let marks = [
        MarkName("Share", .ring), MarkName("Save as", .pin(2)), MarkName("Open", .pin(1)), MarkName("The export button", .frame), MarkName("", .arrow), MarkName("Gap", .line), MarkName("Send", .ring),
    ]

    func testAMarkIsFoundByItsName() {
        for (sentence, index) in [
            ("Clear the Share ring", 0), ("Remove the ring around Share", 0), ("Erase the circle on the Share button, please", 0), ("Take the Share circle away", 0), ("Get rid of the send ring", 6),
            ("Remove number two", 1), ("Clear step 2", 1), ("Remove pin number one", 2), ("Delete the save as pin", 1), ("Clear the export box", 3), ("Can you remove the export button mark?", 3),
            ("Clear the arrow", 4), ("Take that arrow off", 4), ("Clear the gap line", 5), ("Clear the highlight", 5), ("Clear the ring", 0), ("Wipe the mark around Send", 6), ("Clear the Share mark", 0),
        ] { XCTAssertEqual(MarkWords.erased(by: sentence, among: marks), index, sentence) }
    }

    func testNoOtherSentenceTakesAMarkAway() {
        for sentence in [
            "Clear that", "Clear the marks", "Clear the circles", "Remove the Share button", "Remove number three", "Delete number", "Clear the Export ring and mark Send", "Remove the box", "Remove the line",
            "Clear the Download ring", "Don't clear the Share ring", "Where is the Share ring?", "Remove the share", "Share", "", "Delete the gap", "Clear the save as file", "Remove the ring around the file",
            "Take the Share ring", "Clear the highlights",
        ] { XCTAssertNil(MarkWords.erased(by: sentence, among: marks), sentence) }
        XCTAssertNil(MarkWords.erased(by: "Clear the Share ring", among: []))
    }

    func testItsBeginningsAreNoticed() {
        for sentence in ["Okay, clear the Share ring", "Remove number two", "Get rid of the ring around the Send button", "Take the export box away please"] {
            XCTAssertNotNil(MarkWords.erased(by: sentence, among: marks), sentence)
            let words = sentence.split(separator: " ")
            for count in 1 ... words.count {
                let soFar = words.prefix(count).joined(separator: " ")
                XCTAssertTrue(MarkWords.mayBecomeWish(soFar, among: marks), soFar)
                XCTAssertTrue(MarkWords.mayBecomeWish(String(soFar.dropLast()), among: marks), String(soFar.dropLast()))
            }
        }
        for sentence in ["Clear the search field", "Remove the background", "Where is Share?", "Get me the file"] { XCTAssertFalse(MarkWords.mayBecomeWish(sentence, among: marks), sentence) }
    }
}
