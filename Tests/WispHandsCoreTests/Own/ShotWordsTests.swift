import XCTest
@testable import WispHandsCore

final class ShotWordsTests: XCTestCase {
    private func wish(_ sentence: String) -> InstantWish? {
        InstantWords.wish(in: sentence, isSpoken: true, among: .init(apps: { [] }, folders: { [] }, boards: { [] }))
    }

    func testWhatTakesAPicture() {
        let cases: [(String, ShotWish)] = [
            ("Take a screenshot.", ShotWish()), ("Screenshot this", ShotWish()), ("Screenshot.", ShotWish()), ("Can you take a screenshot?", ShotWish()),
            ("take a screen shot please", ShotWish()), ("Grab a screenshot of this", ShotWish()), ("screenshot this window", ShotWish(.window)),
            ("capture this window", ShotWish(.window)), ("Screenshot the whole screen", ShotWish(.screen)), ("screenshot the screen", ShotWish(.screen)),
            ("take a screenshot of my entire screen", ShotWish(.screen)), ("take a plain screenshot", ShotWish(isPlain: true)),
            ("Plain screenshot of this window", ShotWish(.window, isPlain: true)), ("screenshot this with the marks", ShotWish(withMarks: true)),
            ("take a screenshot in 3 seconds", ShotWish(delay: 3)), ("screenshot the screen in five seconds", ShotWish(.screen, delay: 5)),
        ]
        for (sentence, expected) in cases { XCTAssertEqual(wish(sentence), .shot(expected), sentence) }
    }

    func testWhatIsLeftToClaudeAndOthers() {
        let sentences = [
            "How do I take a screenshot?", "how do i take a screenshot", "Open the screenshot", "Where is my last screenshot?", "send Anna a screenshot",
            "take a screenshot and send it to Anna", "screenshot of the error in my code", "take a screenshot in 90 seconds", "what does this screenshot show",
            "capture this", "take a note",
        ]
        for sentence in sentences {
            if case .shot = wish(sentence) { XCTFail(sentence) }
        }
    }

    func testAnUnfinishedSentenceMayBecomeOne() {
        for soFar in ["take", "take a", "take a screenshot", "take a screenshot of the", "screenshot the whole"] {
            XCTAssertTrue(ShotWords.mayBecomeWish(soFar), soFar)
        }
        XCTAssertFalse(ShotWords.mayBecomeWish("take me home to the start"))
    }

    func testAgainTakesAnotherAndNoKeyUndoesIt() {
        XCTAssertEqual(InstantWish.shot(ShotWish()).repeated(.same), .shot(ShotWish()))
        XCTAssertFalse(InstantWish.shot(ShotWish()).isUndoneByKey)
    }
}
