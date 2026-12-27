import WispCore
import XCTest

final class ShownHowTests: XCTestCase {
    private let shown = ShownHow(question: "How do I export this?", answer: "Click Share.", labels: ["Share", ""], app: "Preview", at: .now)

    func testItLastsThreeMinutes() {
        XCTAssertTrue(shown.isFresh(at: shown.shownAt))
        XCTAssertTrue(shown.isFresh(at: shown.shownAt + .seconds(179)))
        XCTAssertFalse(shown.isFresh(at: shown.shownAt + .seconds(180)))
    }

    func testMarksWithoutALabelAreLeftOutOfTheLabels() {
        XCTAssertEqual(shown.labels, ["Share"])
    }

    func testAQuestionAboutDoingSomethingIsAHowTo() {
        for question in [
            "How do I export this?", "how can i make this bold", "Okay, so how do I turn that off?", "Where do I change the font?",
            "Where is the Share button?", "Where's Save?", "where can I see my drafts", "Show me how to add a column",
            "Help me export this page", "Can you help me to rename these files?", "I want this as a PDF, how do I do that?",
            "How do I show hidden files?", "How would I print two pages on one sheet?", "How do you crop here?", "How’d I end up here, and where’s Undo?",
        ] { XCTAssertTrue(HowTo.isAsked(in: question), question) }
    }

    func testAQuestionThatWantsAnExplanationIsNot() {
        for question in [
            "Why does this line follow?", "What does this button do?", "What is a kernel?", "Is this right?", "", "Do it for me",
            "How does this work?", "How is the kernel defined?", "Help me with this", "Can you help me?", "Help me out here",
            // The words of a how-to, but nothing that a click could do.
            "How do I prove that T is injective?", "How do I know this is a basis?", "How do I show that the sum is direct?",
            "Help me understand this line", "Where is the mistake in this proof?", "Where do I use the hypothesis?",
            "How do I get from this line to the next one?", "How do I solve this?", "How can I tell which one is larger?", "Show me how the proof goes",
        ] { XCTAssertFalse(HowTo.isAsked(in: question), question) }
    }
}
