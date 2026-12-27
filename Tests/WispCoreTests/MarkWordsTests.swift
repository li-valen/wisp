import XCTest
@testable import WispCore

/// "Keep that there" and "clear that". Whole sentences only.
final class MarkWordsTests: XCTestCase {
    func testKeeping() {
        for sentence in [
            "Keep that there", "Keep that there, please.", "Okay, keep it there.", "Can you keep that there?", "Leave that up", "Leave them there", "Keep this",
            "Keep the marks", "Keep those marks there", "Leave the circle there", "Keep that on the screen", "Leave it on the screen, please", "Keep that line there",
            "Keep the highlight", "Pin that", "Don't clear that", "Don’t remove the marks", "Wisp, keep your drawing there", "Keep it up", "Could you leave the arrow there?",
        ] { XCTAssertEqual(MarkWords.wish(in: sentence), .keep, sentence) }
    }

    func testClearing() {
        for sentence in ["Clear that", "Clear that, please.", "Okay clear it", "Clear this now", "Wipe that", "Take that away", "Take them away", "Can you clear those?"] {
            XCTAssertEqual(MarkWords.wish(in: sentence), .clear(.that), sentence)
        }
        for sentence in ["Clear the marks", "Remove the marks", "Remove your marks please", "Clear your drawing", "Clear the circles", "Delete your marks", "Clear all the marks", "Take the marks away", "Hide the marks"] {
            XCTAssertEqual(MarkWords.wish(in: sentence), .clear(.marks), sentence)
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
        ] { XCTAssertNil(MarkWords.wish(in: sentence), sentence) }
    }
}
