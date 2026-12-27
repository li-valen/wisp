import WispCore
import XCTest

final class HowToTests: XCTestCase {
    func testAQuestionAboutDoingSomethingOnTheMacIsAHowTo() {
        for question in [
            "How do I export this?", "how can i make this bold", "Okay, so how do I turn that off?", "Where do I change the font?",
            "Where is the Share button?", "Where's Save?", "where can I see my drafts", "Show me how to add a column",
            "Help me export this page", "Can you help me to rename these files?", "I want this as a PDF, how do I do that?",
            "How do I show hidden files?", "How would I print two pages on one sheet?", "How do you crop here?", "How’d I end up here, and where’s Undo?",
            "How do I submit this?", "Where do I click?", "How do I turn on dark mode?", "How do I get to the next page?", "Where is the search field?",
            "How do I find my downloads?", "How do I turn this in?", "How do I actually log out?", "Where do I sign this?", "How do I start a new document?", "How do I use this menu?", "Where is Share?", "How do I add another page?",
        ] { XCTAssertTrue(HowTo.isAsked(in: question), question) }
    }

    func testAQuestionThatWantsAnExplanationIsNot() {
        for question in [
            "Why does this line follow?", "What does this button do?", "What is a kernel?", "Is this right?", "", "Do it for me",
            "How does this work?", "How is the kernel defined?", "Help me with this", "Can you help me?", "Help me out here",
            "Help me with this page", "How do I know which file is newer?", "Help me see why this button is grey",
            // The words of a how-to, but nothing that a click could do.
            "How do I prove that T is injective?", "How do I know this is a basis?", "How do I show that the sum is direct?",
            "Help me understand this line", "Where is the mistake in this proof?", "Where do I use the hypothesis?",
            "How do I get from this line to the next one?", "How do I solve this?", "How can I tell which one is larger?", "Show me how the proof goes",
        ] { XCTAssertFalse(HowTo.isAsked(in: question), question) }
    }

    /// Problem sets are often read in Preview, and a slip beside a proof would send Claude off to operate Preview.
    func testMathematicsIsNever() {
        for question in [
            "How do I show T is injective?", "Where is linearity used here?", "How do we get the second equality?", "Help me see why this is surjective",
            "How do I find the eigenvalues?", "How do I diagonalize this?", "How do I check that this is well defined?", "How can I see why this holds?",
            "Where do we use that V is finite dimensional?", "Where is the error?", "How do I write this as a direct sum?", "How do I simplify this?",
            "How do I factor this polynomial?", "How do I start?", "How do I start this proof?", "How do I extend this to a basis?", "How do I do this one?",
            "How do I row reduce this matrix?", "How do I add a column to this matrix?", "How do I add this row to that one?", "How do I expand this?",
            "How do I split this sum?", "How do I move this term to the other side?", "How do I find the kernel of the map on this page?",
            "How do we get the equality at the top of the page?", "Where on this page is linearity used?", "How do I find the image of T?",
            "How do I complete the square?", "How do I set this up?", "Where is the contradiction?", "Where are the hypotheses used?",
            "How do I do the problem on this page?", "Where is this defined?", "How do I use the lemma in this file?", "How do I turn this into an integral?",
            "How do I normalize this?", "How do I integrate this by parts?", "How can I bound this?", "How do I open the brackets?", "Where is open used?",
            "How do I send this vector to the other one?", "How do I rotate the vector?", "How do I account for the minus sign?", "How do I log both sides?",
            "How do I switch the order on line three?", "How do I do the second half of this page?", "Where do we use T on this page?",
        ] { XCTAssertFalse(HowTo.isAsked(in: question), question) }
    }

    /// What is done to it is plainly a matter of the Mac, whatever is written on it.
    func testAMathematicalThingCanStillBeExported() {
        for question in [
            "How do I export this proof as a PDF?", "How do I print the theorem on this page?", "How do I copy this equation?", "How do I highlight the lemma?",
        ] { XCTAssertTrue(HowTo.isAsked(in: question), question) }
    }
}
