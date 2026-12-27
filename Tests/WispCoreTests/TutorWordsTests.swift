import XCTest
@testable import WispCore

final class TutorWordsTests: XCTestCase {
    private func check(_ sentences: [String], _ wish: TutorWish?, line: UInt = #line) {
        for sentence in sentences { XCTAssertEqual(TutorWords.wish(in: sentence), wish, sentence, line: line) }
    }

    func testAskingForMore() {
        check(["another hint", "Next hint.", "hint", "I'm stuck", "I\u{2019}m stuck!", "Im stuck", "Another hint, please.", "Okay, another hint"], .next)
        check(["show me", "Show me the answer.", "Just tell me!", "I give up", "Um, I give up.", "Wisp, show me please"], .rest)
    }

    func testChoosingTheMode() {
        check(["tutor mode on", "Tutor mode on.", "hints first", "Hints first, please", "Turn on tutor mode"], .mode(isOn: true))
        check(["tutor mode off", "Just give me answers.", "Turn tutor mode off"], .mode(isOn: false))
        check(["Tudor mode on"], .mode(isOn: true))
    }

    /// Only the whole sentence counts. Everything else is a question for Claude.
    func testAnythingLongerIsAQuestion() {
        check([
            "is it because the kernel is zero?", "show me where the save button is", "another hint about the second line",
            "what is a hint", "I'm stuck on part b", "just tell me what a kernel is", "how do I turn tutor mode on in Anki", "", "please", "...",
            "don't show me", "show me the answer to question four", "no hints first", "Montre-moi",
        ], nil)
    }
}
