import XCTest
@testable import WispCore

/// "Captions off" and "turn on the captions". Whole sentences only, and never somebody else's.
final class CaptionWordsTests: XCTestCase {
    static let on = [
        "Captions on.", "Turn on the captions", "Turn captions on, please", "Wisp, show captions", "Can you show the captions again?", "Show me your captions",
        "Turn on subtitles", "Switch the subtitles on", "Use captions from now on", "Enable captions", "Bring back the captions", "Turn your captions back on",
    ]
    static let off = [
        "Captions off.", "Turn off the captions", "Turn the captions off, please", "Hey Wisp, hide the captions", "No captions", "No more captions, please",
        "Stop showing captions", "Stop the captions", "Can you turn off your captions?", "Don't show captions", "Turn off closed captions", "Subtitles off",
        "I don't want captions", "Disable captions", "Without captions from now on", "Get rid of the captions",
    ]
    static let forClaude = [
        "Turn on the captions in YouTube", "Turn off the captions of this video", "What are captions?", "Captions", "Write a caption for this picture",
        "How do I turn on captions?", "Where are the captions?", "Translate the captions", "Is there a way to turn the subtitles off", "Turn it off", "Turn off",
        "Show", "Off", "", "Add captions to this clip", "Copy the captions", "Turn off speak answers", "The captions are off by a second",
    ]

    func testTheSentencesTurnThemOnAndOff() {
        for sentence in Self.on { XCTAssertEqual(CaptionWords.wish(in: sentence), true, sentence) }
        for sentence in Self.off { XCTAssertEqual(CaptionWords.wish(in: sentence), false, sentence) }
    }

    func testEverythingElseIsForClaude() {
        for sentence in Self.forClaude { XCTAssertNil(CaptionWords.wish(in: sentence), sentence) }
    }

    /// A video has captions as well. Only Wisp's own are called "your captions".
    func testMostOfThemMayMeanAVideo() {
        for sentence in ["Captions on.", "Turn off the captions", "Subtitles off"] { XCTAssertTrue(CaptionWords.mayMeanAVideo(sentence), sentence) }
        for sentence in ["Turn on your captions", "Can you turn off your captions?", "Show me your captions"] {
            XCTAssertFalse(CaptionWords.mayMeanAVideo(sentence), sentence)
        }
    }

    func testNoSentenceBelongsToTwo() {
        for sentence in Self.on + Self.off {
            XCTAssertNil(TutorWords.wish(in: sentence), sentence)
            XCTAssertNil(LaTeXWords.wish(in: sentence), sentence)
            XCTAssertNil(VoiceWords.wish(in: sentence), sentence)
            XCTAssertNil(CopyWords.wish(in: sentence), sentence)
        }
        for sentence in VoiceWordsTests.writing + VoiceWordsTests.talking { XCTAssertNil(CaptionWords.wish(in: sentence), sentence) }
    }

    /// An ordinary question comes by here between its last word and the answer.
    func testAnOrdinaryQuestionCostsNothing() {
        let sentences = ["What does this button do?", "How do I export this as a PDF?", "What's on this page?"]
        _ = sentences.map(CaptionWords.wish)
        let time = ContinuousClock().measure { for _ in 0 ..< 1000 { for sentence in sentences { _ = CaptionWords.wish(in: sentence) } } }
        XCTAssertLessThan(time / 3000, .microseconds(50))
        print("Looked for captions in \(time / 3000)")
    }
}
