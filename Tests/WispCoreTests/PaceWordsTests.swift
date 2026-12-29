import XCTest
@testable import WispCore

/// "Speak slower" and "say that again". Whole sentences only, because everything else is a question.
final class PaceWordsTests: XCTestCase {
    static let slower = [
        "Speak slower.", "Slow down", "Speak a bit slower, please", "Wisp, talk slower", "Can you speak more slowly?", "You talk too fast", "You're speaking too fast.", "Talk slower from now on",
        "Slower", "A bit slower", "Slow down a little, please",
    ]
    static let faster = ["Speak a bit faster", "Talk faster", "Could you talk a little faster?", "You speak too slowly", "Speed up", "Faster", "Just talk faster"]
    static let again = ["Say it again", "Say that again.", "Repeat that", "Can you say that again, please?", "Say that one more time", "What did you say?", "Could you repeat that?", "Repeat your answer"]
    static let forClaude = [
        "Speak slower than he does", "Slow down the video", "Speed up my Mac", "Make this faster", "How do I speak slower?", "Say that again in German", "Say that again but shorter", "Repeat that step in Notes",
        "What did he say?", "What did you say about the kernel?", "Repeat the last command", "Is this too fast?", "Say hello again", "Explain it slowly", "Again", "",
    ]

    func testTheSentencesAreUnderstood() {
        for sentence in Self.slower { XCTAssertEqual(PaceWords.wish(in: sentence), .slower, sentence) }
        for sentence in Self.faster { XCTAssertEqual(PaceWords.wish(in: sentence), .faster, sentence) }
        for sentence in Self.again { XCTAssertEqual(PaceWords.wish(in: sentence), .again, sentence) }
    }

    func testEverythingElseIsForClaude() {
        for sentence in Self.forClaude { XCTAssertNil(PaceWords.wish(in: sentence), sentence) }
    }

    /// These can be about something that moves.
    func testSomeDoNotSayWhatIsMeant() {
        for sentence in ["Slower", "A bit faster", "Slow down", "Speed up a bit"] { XCTAssertTrue(PaceWords.isVague(sentence), sentence) }
        for sentence in ["Speak slower", "You talk too fast", "Say that again"] { XCTAssertFalse(PaceWords.isVague(sentence), sentence) }
    }

    /// An answer waits for as long as the words can still ask for another pace.
    func testHalfASentenceMayStillChangeThePace() {
        for words in ["", "speak", "You talk", "You talk too fast", "can you", "slow", "A bit"] { XCTAssertTrue(PaceWords.mayChangePace(words), words) }
        for words in ["Say that", "What did you", "speak about", "Can you explain", "slowly"] { XCTAssertFalse(PaceWords.mayChangePace(words), words) }
    }
}
