import XCTest
@testable import WispCore

final class HandsFreeWordsTests: XCTestCase {
    func testWhatEndsIt() {
        for words in ["Stop listening.", "That's all", "Okay, that's all, thanks", "Never mind", "Thank you, that is all.", "Bye!", "You can stop listening, please", "Hands-free off"] {
            XCTAssertTrue(HandsFreeWords.endsIt(words), words)
        }
        for words in ["Stop", "That's all wrong", "Never mind the last one", "What is that all about?", "Thanks", "Is that all?", ""] { XCTAssertFalse(HandsFreeWords.endsIt(words), words) }
        XCTAssertTrue(HandsFreeWords.mayEndIt("that's"))
        XCTAssertTrue(HandsFreeWords.mayEndIt("okay stop"))
        XCTAssertFalse(HandsFreeWords.mayEndIt("what is"))
    }

    /// What a recognizer makes out of a door, a cough or a chair, and what people say to each other in passing.
    func testASoundIsNoQuestion() {
        for words in ["", "No.", "Yeah.", "Thank you.", "Okay so", "Hmm", "Uh, yeah", "And the", "Bye bye", "Table", "Danke"] { XCTAssertFalse(HandsFreeWords.saySomething(words), words) }
        for words in ["Why?", "And tomorrow?", "What's this", "Scroll down", "Is it raining", "How about Friday", "今天天气怎么样"] { XCTAssertTrue(HandsFreeWords.saySomething(words), words) }
    }

    func testTheWordsInTheEndHaveToBeTheOnesOfBefore() {
        XCTAssertTrue(HandsFreeWords.agree("where do I find the", "Where do I find the chart button?"))
        XCTAssertTrue(HandsFreeWords.agree("wear do I find the chart", "Where do I find the chart button?"))
        XCTAssertFalse(HandsFreeWords.agree("there was a man", "Thank you."))
        XCTAssertFalse(HandsFreeWords.agree("what is this", ""))
    }

    func testASentenceThatPlainlyGoesOn() {
        for words in ["Show me the", "Open Notes and", "And then", "I need milk, eggs,", "Send this to", "Put it on my", "So, um", "Zeig mir die", "What I mean is, when"] { XCTAssertTrue(HandsFreeWords.goOn(words), words) }
        for words in ["Where is the chart button", "What is this for", "Who am I talking to?", "Wisp, what am I looking at", "Okay, what is that for?", "Turn it on.", "Scroll down", "", "Zoom in", "What does it look like?", "What happened then"] { XCTAssertFalse(HandsFreeWords.goOn(words), words) }
    }
}
