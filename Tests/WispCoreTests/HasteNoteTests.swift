import XCTest
@testable import WispCore

final class HasteNoteTests: XCTestCase {
    func testAPlainWishGetsIt() {
        for wish in [
            "Put milk on my list", "Open the settings for sound", "Reply to Priya that the Mill is fine", "Switch to dark mode", "Add a meeting with Jonas tomorrow at ten to my calendar",
            "Set a timer for ten minutes", "Fill in this form for me, I'm Nora Vale, nora@vale.example, and I live in Norhaven", "Remind me to call the landlord tomorrow morning",
            "Turn the newsletter back on", "Archive this.", "Please delete the mail from Harbor Dental", "Tell Sofia I'm running ten minutes late", "Turn on True Tone", "Quit Slate",
            "Can you ask the landlord if the plumber can come at nine instead?", "Move the call with Kyoto to four", "Take bread off the list", "Play some jazz on Spotify",
            "Commit this with the message round to cents", "Open System Settings and switch to dark mode",
        ] { XCTAssertEqual(HasteNote.text(for: wish, model: .sonnet)?.hasPrefix("<app_note>Use absolutely minimal thinking"), true, wish) }
    }

    /// 75 pairs of real answers: the first words came 0.4 s sooner, and the marks were on the right words as often.
    func testWhatOnlyNeedsALookGetsIt() {
        for question in [
            "How long does it take to Springfield", "What's the weather", "Is it going to rain tonight", "Did Priya write back", "When does the library close", "What's on my calendar tomorrow",
            "Any good Thai places near me", "What did CloudBill want from me", "Is there a pharmacy open", "What's the score", "How do I get to the airport by train", "Which wifi am I on",
            "Anything urgent in here?", "What should I write back?", "Which one is the cheapest", "What's the problem here?", "When is my dentist appointment",
        ] { XCTAssertNotNil(HasteNote.text(for: question, model: .sonnet), question) }
    }

    /// There a quarter of the drawings was poorer, and less of each was told.
    func testWhatIsExplainedOrWorkedOutDoesNot() {
        for question in [
            "Explain this", "Why is it red here?", "How does a request get from my browser to a database?", "Show me how a shear changes this triangle", "What is a prime number?",
            "What does this line mean?", "Is this proof right?", "What does the matrix do to this plane?", "What is 18 percent of 240?", "Summarize this page", "Fix the total for me",
            "What's the difference between these three", "Write a letter to my landlord about the heating", "Solve this", "Do this problem in LaTeX", "Who painted the Mona Lisa?", "How do I open the sound settings?",
            "What does True Tone do? And turn it on", "Do it for me", "Please do the next step", "Do this for me", "Order status?", "Can you tell me about this?", "",
        ] { XCTAssertNil(HasteNote.text(for: question, model: .sonnet), question) }
        XCTAssertNil(HasteNote.text(for: "Fill in this form: " + String(repeating: "a word ", count: 100), model: .sonnet))
        XCTAssertNil(HasteNote.text(for: "What is wrong here, " + String(repeating: "and that ", count: 12), model: .sonnet))
    }

    func testOnlyTheModelThatItWasWrittenFor() {
        for model in ClaudeModel.allCases where model != .sonnet { XCTAssertNil(HasteNote.text(for: "Put milk on my list", model: model)) }
    }
}
