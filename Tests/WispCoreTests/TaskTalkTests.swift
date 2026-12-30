import WispCore
import XCTest

/// Who a sentence is for, while Wisp works and other people talk.
final class TaskTalkTests: XCTestCase {
    func testOrdersCorrectionsAndItsNameAreForWisp() {
        for words in ["use the left one", "no, the other one", "don't close it", "can you use the left one", "Wisp, what does kernel mean?", "what does that mean, Wisp?", "and then make it larger", "hey Wisp, tell her that I am late"] {
            XCTAssertTrue(TaskTalk.isForWisp(words), words)
        }
    }

    func testTalkBetweenPeopleIsNot() {
        for words in ["tell her that I am late", "what do you want to eat tonight?", "I told him to stop the car", "no", "yeah", "left", "", "take your shoes off", "don't tell mom", "he went home", "where is it?", "and then the"] {
            XCTAssertFalse(TaskTalk.isForWisp(words), words)
        }
    }

    func testWhatIsAboutTheProgramDoesNotWait() {
        for words in ["click only the red tiles", "no, not that one", "play faster", "Wisp, wait"] { XCTAssertTrue(TaskTalk.isAboutProgram(words), words) }
        for words in ["use the blue pen after that", "then open Notes"] { XCTAssertFalse(TaskTalk.isAboutProgram(words), words) }
    }

    func testAtWorkItTakesASureAndNearVoice() {
        let near = RoomLevel.Voice(length: .milliseconds(400), swing: 3, above: 20), far = RoomLevel.Voice(length: .milliseconds(400), swing: 3, above: 8)
        XCTAssertTrue(SpokenProof(voice: near, certainty: 0.95).isClear(for: "stop"))
        XCTAssertFalse(SpokenProof(voice: near, certainty: 0.8).isClear(for: "stop"))
        XCTAssertFalse(SpokenProof(voice: far, certainty: 0.95).isClear(for: "stop"))
        XCTAssertFalse(SpokenProof(voice: near, certainty: 0.95).isClear(for: "stop", isKnownLanguage: false))
    }
}
