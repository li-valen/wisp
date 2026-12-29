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

    func testWhatNeedsAThoughtOrAPlaceInAPictureDoesNot() {
        for question in [
            "Find the word climate on this page", "Look up when the library closes and tell me", "Sort these by price and tell me the cheapest one", "Fix the total for me",
            "Where do I click to answer?", "How do I open the sound settings?", "What does True Tone do? And turn it on", "Write a letter to my landlord about the heating",
            "Open the page and show me the prices", "Tell me what's on my calendar", "Can you tell me about this?", "Let me know if she wrote", "Order status?", "Do it for me", "Please do the next step", "What's on this page?", "Solve this", "Who painted the Mona Lisa?", "",
        ] { XCTAssertNil(HasteNote.text(for: question, model: .sonnet), question) }
        XCTAssertNil(HasteNote.text(for: "Fill in this form: " + String(repeating: "a word ", count: 100), model: .sonnet))
    }

    func testOnlyTheModelThatItWasWrittenFor() {
        for model in ClaudeModel.allCases where model != .sonnet { XCTAssertNil(HasteNote.text(for: "Put milk on my list", model: model)) }
    }
}
