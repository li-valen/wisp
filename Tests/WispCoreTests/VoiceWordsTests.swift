import XCTest
@testable import WispCore

/// "Write your answers" and "talk to me again". Whole sentences only, because everything else is a question.
final class VoiceWordsTests: XCTestCase {
    static let writing = [
        "Write your answers.", "write your answers", "Wisp, write your answers, please", "Can you write your answers instead?", "Answer in writing",
        "Please write your answers from now on.", "Don't speak your answers", "Stop reading your answers out loud", "Turn off speak answers",
    ]
    static let talking = [
        "Talk to me again.", "Okay, talk to me again", "Speak to me again, please", "You can talk again", "Speak your answers", "Say your answers out loud",
        "Could you talk to me again?", "Turn speak answers on", "Answer out loud from now on", "Stop writing your answers", "Don't write your answers",
    ]
    static let forClaude = [
        "Write your answers to exercise 3 into Notes", "Write", "Write a reply to this", "Write the answers down here", "Talk to me about eigenvalues", "Talk to me",
        "Speak", "Don't talk", "Stop talking", "What does speak answers do?", "Can you write that down?", "Write it down", "Answer this", "Say that again", "",
        "Type your answer here", "Write your answer here",
        // With a worksheet, a quiz or a form in front, all of these are something to do.
        "Write the answers.", "Can you write the answers?", "Just write the answers", "Could you write the answers now?", "You can write the answers now",
        "Write your answer.", "Write your answer instead", "Write me your answers", "Write your answers down", "Speak the answers", "Read the answers",
    ]

    func testTheSentencesTurnTheVoiceOffAndOn() {
        for sentence in Self.writing { XCTAssertEqual(VoiceWords.wish(in: sentence), .write, sentence) }
        for sentence in Self.talking { XCTAssertEqual(VoiceWords.wish(in: sentence), .speak, sentence) }
    }

    func testEverythingElseIsForClaude() {
        for sentence in Self.forClaude { XCTAssertNil(VoiceWords.wish(in: sentence), sentence) }
    }

    /// The first ones count only if they change something: Wisp may be talking already, and then "speak again" means "say that once more".
    func testSomeOfThemMayMeanSomethingElse() {
        for sentence in ["Write your answers.", "Can you write your answers now?", "Speak again.", "Talk again", "Can you speak again?", "Say your answers again", "Stop writing your answers"] {
            XCTAssertNotNil(VoiceWords.wish(in: sentence), sentence)
            XCTAssertTrue(VoiceWords.mayMeanSomethingElse(sentence), sentence)
        }
        for sentence in ["Talk to me again.", "Okay, talk to me again", "Turn on speak answers", "Turn speak answers off", "Don't speak your answers", "Answer in writing"] {
            XCTAssertNotNil(VoiceWords.wish(in: sentence), sentence)
            XCTAssertFalse(VoiceWords.mayMeanSomethingElse(sentence), sentence)
        }
    }

    /// Nobody else's sentence may be taken, and nobody else may take these.
    func testNoSentenceBelongsToTwo() {
        for sentence in Self.writing + Self.talking {
            XCTAssertNil(TutorWords.wish(in: sentence), sentence)
            XCTAssertNil(LaTeXWords.wish(in: sentence), sentence)
            XCTAssertNil(ShelfPhrase(sentence), sentence)
        }
    }
}
