import XCTest
@testable import WispHandsCore

/// While the person still talks: nothing may go to Claude early for what is, or can become, a command that Wisp does itself. The other features have
/// theirs in WispCoreTests/HalfSentenceTests.
final class InstantHalfSentenceTests: XCTestCase {
    /// Every beginning of a sentence, and the sentence itself.
    private func beginnings(of sentence: String) -> [String] {
        let words = sentence.split(separator: " ")
        return (0 ... words.count).map { words.prefix($0).joined(separator: " ") }
    }

    func testEveryBeginningOfACommandIsNoticed() {
        for sentence in [
            "scroll down", "Can you scroll down a little bit, please?", "scroll down by eight", "Scroll up three full pages", "Half a page up", "go down a page",
            "scroll all the way down to the bottom", "Go back to the very top of this page", "Scroll a bit further down", "page down",
            "go to the previous tab", "zoom in a little more", "Could you go back a page", "Open the find bar", "search on this page", "open a new tab",
            "buscar en esta página", "undo that please", "press command shift T", "Press the down arrow", "press the control T keys please",
            "press command and T", "press the page down key", "Right click here", "click on that", "keep going", "a tiny bit more", "one more page",
            "And do that again please", "okay stop please", "never mind", "undo that for me", "scroll down thank you", "stop stop stop", "arrête toi", "hör auf",
        ] {
            XCTAssertNotNil(InstantWords.wish(in: sentence), sentence)
            for soFar in beginnings(of: sentence) { XCTAssertTrue(InstantWords.mayBecomeWish(soFar), soFar) }
        }
    }

    func testOrdinaryQuestionsAreNotHeldUp() {
        for sentence in [
            "What does this button do", "How do I export this as a PDF", "Why is the kernel a subspace", "Open notes and write a shopping list",
            "Open Safari and go to the news", "Show me where the save button is", "Can you explain the second line again", "Delete the draft in Mail",
            "Bring back the tab I closed", "Click the first search result", "Scroll to the comments and read them", "Find the refund policy on this site",
            "Go back to the inbox", "Press the blue button", "Stop the music", "Zoom in on the chart", "Another hint please", "Type a reply to Anna",
            "Do it for me", "Do that for me please", "Undo the last three edits", "Again but with an example", "Move the window to the left",
        ] {
            XCTAssertFalse(InstantWords.mayBecomeWish(sentence), sentence)
        }
    }

    /// A question goes out early once it has four words, and by then nearly every one is clear.
    func testAQuestionThatBeginsLikeACommandIsClearSoon() {
        for soFar in ["Go back to the inbox", "Scroll down to the comments", "Find the refund", "Press the blue", "Can you go to the next page of", "Click the"] {
            XCTAssertFalse(InstantWords.mayBecomeWish(soFar), soFar)
        }
    }
}
