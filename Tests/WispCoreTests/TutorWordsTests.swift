import XCTest
@testable import WispCore

final class TutorWordsTests: XCTestCase {
    private func check(_ sentences: [String], _ wish: TutorWish?, line: UInt = #line) {
        for sentence in sentences { XCTAssertEqual(TutorWords.wish(in: sentence), wish, sentence, line: line) }
    }

    func testAskingForMore() {
        check(["another hint", "Next hint.", "hint", "I'm stuck", "I\u{2019}m stuck!", "Im stuck", "Another hint, please.", "Okay, another hint"], .next)
        check(["Can I have another hint?", "Could you give me another hint, please?", "Give me a hint", "I'm still stuck"], .next)
        check(["show me", "Show me the answer.", "Just tell me!", "I give up", "Um, I give up.", "Wisp, show me please"], .rest)
        check(["Just give me the answer.", "Give me the solution", "Tell me the solution", "Show me the rest", "Can you show me the answer?"], .rest)
    }

    func testChoosingTheMode() {
        check(["tutor mode on", "Tutor mode on.", "hints first", "Hints first, please", "Turn on tutor mode"], .mode(isOn: true))
        check(["Turn on hints first", "Hints first on", "Turn hints first on", "Start tutor mode"], .mode(isOn: true))
        check(["tutor mode off", "Turn tutor mode off", "Turn off hints first.", "Hints first off", "Stop tutor mode"], .mode(isOn: false))
        check(["Tudor mode on"], .mode(isOn: true))
        check(["Just give me answers.", "Just give me the answers!"], .answers)
    }

    /// The others can be about the next problem.
    func testSomeSentencesSayThatTheyAreAboutTheLastHint() {
        for sentence in ["Another hint", "One more hint, please", "Can I have the next hint?", "I'm still stuck", "Show me the rest", "Okay, show me."] {
            XCTAssertTrue(TutorWords.goesOn(sentence), sentence)
        }
        for sentence in ["I'm stuck", "Give me a hint", "hint", "Show me the answer", "I give up", "Just give me the answers"] {
            XCTAssertNotNil(TutorWords.wish(in: sentence), sentence)
            XCTAssertFalse(TutorWords.goesOn(sentence), sentence)
        }
    }

    /// While the person still talks. A wish, and whatever else Wisp answers by itself, must never be taken for a question.
    func testABeginningThatCanOnlyBecomeAQuestion() {
        let questions = [
            "what does ker mean here", "Why is that a subspace", "How do I do exercise eight", "Is it because the kernel is zero",
            "I think it is because the sum stays in the kernel",
        ]
        for sentence in questions {
            XCTAssertTrue(TutorWords.isSomethingElse(sentence), sentence)
            XCTAssertFalse(TutorWords.isSomethingElse(sentence.split(separator: " ").prefix(3).joined(separator: " ")), sentence)
        }
        for sentence in [
            "another hint", "could you give me one more hint", "okay wisp could you please give me one more hint please", "just tell me the solution",
            "turn on hints first", "what is the exact", "what's the correct LaTeX for the board", "where are all my boards",
            "bring back the board about the first isomorphism theorem", "copy that as LaTeX without the reasons for my homework", "",
        ] {
            let words = sentence.split(separator: " ")
            for count in 0 ... words.count {
                let soFar = words.prefix(count).joined(separator: " ")
                XCTAssertFalse(TutorWords.isSomethingElse(soFar), soFar)
            }
        }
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
