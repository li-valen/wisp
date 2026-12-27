import WispCore
import XCTest

final class HandoverWordsTests: XCTestCase {
    private func assert(
        _ scope: HandoverScope?, after cues: [HandoverCue], _ sentences: [String], file: StaticString = #filePath, line: UInt = #line
    ) {
        for words in sentences {
            for cue in cues { XCTAssertEqual(HandoverWords.scope(of: words, after: cue), scope, "\(words) after \(cue)", file: file, line: line) }
        }
    }

    func testAllOfItWhateverWasAsked() {
        assert(.all, after: [.marked, .howTo, .offered], [
            "do it for me", "Do it for me.", "You do it", "Do that for me", "Go ahead and do it", "Can you do it", "Can you do it for me?",
            "Okay, do it for me please.", "Yes please, do it for me", "Could you do that for me?", "Would you please just do it for me",
            "Can you go ahead and do it for me?", "Hey Wisp, you do it for me", "Do it", "Just do it", "No, you do it.",
            "  DO IT   FOR ME!  ", "Do all of it for me", "Do the whole thing for me", "Um, can you do it for me now, please?",
            "Thanks, do it for me", "Do this for me", "Can you do this for me?", "Do the steps for me", "Do all the steps for me, please",
        ])
    }

    /// After "Why does this line follow?", these are about the mathematics: whether it is allowed, or the next problem.
    func testShortWordsOnlyCountAfterAHowTo() {
        let all = ["Can you do that?", "Would you do that?", "Could you do that", "Okay, do that", "Do the rest", "Do everything", "Do the whole thing", "Do the steps"]
        let next = ["Do the next one", "Okay, do the next one", "Do the first one", "Just do the next one", "You do the next one", "Do the next one for me"]
        assert(nil, after: [.marked], all + next)
        assert(.all, after: [.howTo, .offered], all)
        assert(.nextStep, after: [.howTo, .offered], next)
    }

    func testOnlyOneStep() {
        assert(.nextStep, after: [.marked, .howTo, .offered], [
            "Do the next step", "do the first step", "Can you do the next step for me?", "Now do the next step, please", "Do only the next step",
            "Do just the first step",
        ])
    }

    func testAStepByItsNumber() {
        assert(.step(2), after: [.marked, .howTo], ["Do step two", "Do step 2", "Okay, can you do step two for me?", "Just do step 2, please"])
        assert(.step(1), after: [.marked], ["Do step one"])
        assert(nil, after: [.offered], ["Do step zero", "Do step 0", "Do step ten million", "Do step", "Do step two and three", "What is step two?"])
    }

    func testGoAheadOnlyAnswersTheSlip() {
        let words = ["Go ahead", "Yes, go ahead", "Yeah go ahead, please"]
        assert(.all, after: [.offered], words)
        assert(nil, after: [.marked, .howTo], words)
    }

    /// The natural answer to an offer. Without one these are what somebody says to themselves.
    func testAYesAnswersTheSlip() {
        let words = ["Yes please", "Yes", "Yes, please.", "Sure", "Okay", "OK, sure", "Yeah", "Please do", "Yes, please do"]
        assert(.all, after: [.offered], words)
        assert(nil, after: [.marked, .howTo], words)
        assert(nil, after: [.offered], ["No", "No, thanks", "Okay, thanks", "Thanks", "Great", "Please", "Yes and no", "Yes, but how?", "Sure about that?"])
    }

    /// It has to be the whole sentence. Anything more is a question of its own.
    func testEverythingElseIsAQuestion() {
        assert(nil, after: [.marked, .howTo, .offered], [
            "", "...", "How do I do it?", "Don't do it", "Do not do it for me", "Do it for me tomorrow", "Can you do this?", "Do this", "Who did it for me?",
            "Do you do it?", "Do it for me but with the blue one", "What does the button do it for me say?", "for me", "you", "please",
            "Did you do it", "Can it do it", "Open Notes and do it for me", "The page says do it for me", "What is the next step?",
            "Do the last step", "Let's do it", "Explain the next step", "Go ahead and explain", "Go on",
            // Astonished, and no order.
            "So you can do that?", "Oh, you can do that?", "You can do it?",
        ])
    }

    func testWhatTheSlipSaysIsAHandover() {
        assert(.all, after: [.marked, .howTo, .offered], [HandoverWords.onTheSlip])
        XCTAssertEqual(HandoverWords.onTheSlip, "Do it for me")
    }
}
