import XCTest
@testable import WispCore

final class GuideWordsTests: XCTestCase {
    /// With them `HowTo` says no, because they have no sign of the Mac. They are the very questions a guide is for.
    static let missedByHowTo = [
        "How do I cut a clip here?", "How do I round these corners?", "Teach me how to cut a clip", "Walk me through it", "Guide me through this", "How can I make this darker?", "How would I line these up?",
        "Where do I put my name?", "Take me through it step by step", "I want to make this bigger, how do I do that?", "How is this done?", "What do I do to blur the back?", "What's the best way to trim this?",
        "Can you walk me through making a table?", "How to merge these cells", "How'd you do that?", "What do I click to hide this?", "How am I supposed to join these?", "I don't know how to split this", "Show me how to do that", "What are the steps to make this gray?",
    ]
    static let others = [
        "How do I export this as a PDF?", "Where is the dark mode setting?", "How do I insert an equation here?", "How do I crop this image?", "Help me export this", "How do I change the function of this key?",
        "How do I insert a matrix here?", "How'd you crop this?",
    ]
    static let none = [
        "What's on this page?", "Who wrote this?", "Export this as a PDF", "Why does the test fail?", "What is the capital of Peru?", "Thanks!", "Summarize this for me", "How do I prove this?", "How do I solve this?",
        "How do I compute the determinant?", "How do I find the eigenvalues of this?", "How do you pronounce this?", "How would you say that in French?", "How do I know if that is true?", "What do you think of this?",
        "How old is she?", "How much is it?", "What does shipping cost?", "Do it for me", "Next", "How are you?", "Where am I?", "What should I wear?", "What do I have tomorrow?", "How do I find the inverse of this matrix?", "Scroll down", "What would you call this?",
    ]

    func testQuestionsThatAGuideMayAnswer() {
        for question in Self.missedByHowTo {
            XCTAssertTrue(GuideWords.mayBeGuide(question), question)
            XCTAssertFalse(HowTo.isAsked(in: question), "\(question): the slip still says no when in doubt")
        }
        for question in Self.others { XCTAssertTrue(GuideWords.mayBeGuide(question), question) }
    }

    func testOtherQuestions() {
        for question in Self.none { XCTAssertFalse(GuideWords.mayBeGuide(question), question) }
    }

    static let wishes: [(GuideWish, [String])] = [
        (.next, ["Next.", "Done", "Okay, and now?", "Next step, please", "I did it.", "What's next?", "Okay, done.", "What do I do now?", "Skip this one"]),
        (.goOn, ["Continue", "Go on", "Okay, continue please", "Where were we?"]),
        (.back, ["Back", "One step back", "Go back a step", "Go back", "Previous step"]),
        (.again, ["Again", "Where?", "Once more", "Where is it?", "Show me again, please"]),
        (.stuck, ["I'm stuck", "I\u{2019}m stuck!", "I can't find it", "It's not there", "I don't see it", "That didn't work", "Um, nothing happened"]),
        (.doThis, ["Do this one for me", "Can you do this step for me?", "You do this one"]),
        (.howMany, ["How many more?", "How many steps are left?", "Is that all?"]),
        (.stop, ["Stop", "That's enough", "Okay, stop.", "Stop the guide", "No thanks, never mind", "I'll do the rest"]),
    ]

    func testTheSentencesOfAGuide() {
        for (wish, sentences) in Self.wishes { for sentence in sentences { XCTAssertEqual(GuideWords.wish(in: sentence), wish, sentence) } }
    }

    func testAnythingMoreIsAQuestion() {
        for sentence in [
            "Next tab", "What's next to the Save button?", "Where is the Save button?", "Go back to the first page", "Stop the music", "Again from the top of the page", "How many pages does this have?",
            "I'm stuck on exercise three", "Done is better than perfect, who said that?", "Continue reading", "Okay", "", "Thank you", "Yes please", "How do I go back?",
        ] { XCTAssertNil(GuideWords.wish(in: sentence), sentence) }
    }

    func testGoBackIsThePageInABrowser() {
        XCTAssertNil(GuideWords.wish(in: "Go back", isBrowserInFront: true))
        XCTAssertNil(GuideWords.wish(in: "Okay, go back.", isBrowserInFront: true))
        for sentence in ["Back", "One step back", "Go back a step"] { XCTAssertEqual(GuideWords.wish(in: sentence, isBrowserInFront: true), .back, sentence) }
    }

    /// "Do it for me" is all that is left, and `Handover` knows how.
    func testNoSentenceBelongsToTheHandoverAsWell() {
        for sentence in ["Do it for me", "Do it", "Do step two", "Do the next step", "Go ahead", "Do this for me", "Do the rest", "Do everything"] { XCTAssertNil(GuideWords.wish(in: sentence), sentence) }
        for (_, sentences) in Self.wishes { for sentence in sentences { XCTAssertNil(HandoverWords.scope(of: sentence, after: .offered), sentence) } }
    }

    /// The other features that are asked before it, or that count while it is there.
    func testTheOthersKeepTheirs() {
        for sentence in ["Say that again", "Slower", "Clear that", "Copy that", "Another hint", "Show me the answer", "Hide", "Pause", "Undo that", "Stop talking", "Come back"] {
            XCTAssertNil(GuideWords.wish(in: sentence), sentence)
        }
    }
}
