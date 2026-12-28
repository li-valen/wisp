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
            "press command T for me", "press command shift T thank you", "stop it now for me", "No, please stop talking", "okay wait stop", "that's enough thank you",
            "scroll back up again", "scroll the page down just a bit", "scroll down all the way", "scroll down another page", "scroll to the end of the document",
            "go to the end of this page", "Scroll all the way to the right", "page down three times", "next tab twice please", "go back one page", "once again",
            "scroll a little bit more", "scroll one more page", "scroll half a page", "go back to top", "forward again",
        ] {
            XCTAssertNotNil(InstantWords.wish(in: sentence), sentence)
            for soFar in beginnings(of: sentence) { XCTAssertTrue(InstantWords.mayBecomeWish(soFar), soFar) }
        }
    }

    /// Whatever stands around a command, no beginning of it may be taken for a question.
    func testNoBeginningOfAnyCommandIsMissed() {
        let commands = [
            "scroll down", "scroll back up", "go up a tiny bit further", "scroll down two full pages", "scroll the page up just a bit", "scroll all the way down",
            "back to the very top of this page", "jump to the end", "page up twice", "switch to the previous tab three times", "zoom out a little bit more",
            "open the find bar", "go forward a page", "undo that again", "press command shift T", "press the control T keys", "press command and shift and T",
            "hit the page down key", "press command plus", "press the forward delete key", "double click on this", "one more full page", "a wee bit more",
            "one more time", "stop it now", "no stop talking", "never mind",
        ]
        for start in ["", "please", "can you please", "Hey Wisp,", "okay so"] {
            for command in commands {
                for end in ["", "please", "for me", "thank you", "for me please", "now thanks", "for now", "por favor"] {
                    let sentence = [start, command, end].filter { !$0.isEmpty }.joined(separator: " ")
                    XCTAssertNotNil(InstantWords.wish(in: sentence), sentence)
                    for soFar in beginnings(of: sentence) where !InstantWords.mayBecomeWish(soFar) { XCTFail("“\(soFar)” of “\(sentence)”") }
                }
            }
        }
    }

    func testOrdinaryQuestionsAreNotHeldUp() {
        for sentence in [
            "What does this button do", "How do I export this as a PDF", "Why is the kernel a subspace", "Open notes and write a shopping list",
            "Open Safari and go to the news", "Show me where the save button is", "Can you explain the second line again", "Delete the draft in Mail",
            "Bring back the tab I closed", "Click the first search result", "Scroll to the comments and read them", "Find the refund policy on this site",
            "Go back to the inbox", "Press the blue button", "Stop the music", "Zoom in on the chart", "Another hint please", "Type a reply to Anna",
            "Do it for me", "Do that for me please", "Undo the last three edits", "Again but with an example", "Move the window to the left",
            "The right one", "No, the other one", "Wait, what does that mean", "Forward this to Anna", "Stop talking about the kernel", "Press the button for me",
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
