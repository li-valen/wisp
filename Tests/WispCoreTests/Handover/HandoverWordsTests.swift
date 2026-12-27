import WispCore
import XCTest

final class HandoverWordsTests: XCTestCase {
    func testAllOfIt() {
        for words in [
            "do it for me", "Do it for me.", "You do it", "Do that for me", "Go ahead and do it", "Can you do it", "Can you do it for me?",
            "Okay, do it for me please.", "Yes please, do it for me", "Could you do that for me?", "Would you please just do it for me",
            "Can you go ahead and do it for me?", "Hey Wisp, you do it for me", "Do it", "Just do it", "No, you do it.",
            "  DO IT   FOR ME!  ", "Do all of it for me", "Do the whole thing", "Um, can you do it for me now, please?", "Thanks, do it for me",
        ] { XCTAssertEqual(HandoverWords.scope(of: words), .all, words) }
    }

    func testOnlyOneStep() {
        for words in [
            "Do the next step", "do the first step", "Just do the next one", "Okay, do the first one for me", "Can you do the next step for me?",
            "Now do the next step, please", "Do only the next step", "Do just the first step", "You do the next one",
        ] { XCTAssertEqual(HandoverWords.scope(of: words), .nextStep, words) }
    }

    /// It has to be the whole sentence. Anything more is a question of its own.
    func testEverythingElseIsAQuestion() {
        for words in [
            "", "...", "How do I do it?", "Don't do it", "Do not do it for me", "Do it for me tomorrow", "Can you do this?", "Who did it for me?",
            "Do you do it?", "Do it for me but with the blue one", "What does the button do it for me say?", "for me", "you", "please",
            "Did you do it", "Can it do it", "Open Notes and do it for me", "The page says do it for me", "What is the next step?",
            "Do the last step", "Let's do it", "Explain the next step",
        ] { XCTAssertNil(HandoverWords.scope(of: words), words) }
    }

    func testWhatTheSlipSaysIsAHandover() {
        XCTAssertEqual(HandoverWords.scope(of: HandoverWords.onTheSlip), .all)
        XCTAssertEqual(HandoverWords.onTheSlip, "Do it for me")
    }
}
