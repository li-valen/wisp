import XCTest
@testable import WispHandsCore

/// All commands together: the first word decides who looks at a sentence, and nobody may be left out by it.
final class WordsTogetherTests: XCTestCase {
    private func wish(_ sentence: String) -> InstantWish? { InstantWords.wish(in: sentence, isSpoken: true, among: OpenWordsTests.names) }

    func testEveryKindIsFound() {
        XCTAssertEqual(wish("Scroll down"), .scroll(.down))
        XCTAssertEqual(wish("Please turn it down a bit"), .volume(.by(-VolumeWish.step / 2)))
        XCTAssertEqual(wish("40 percent volume"), .volume(.to(40)))
        XCTAssertEqual(wish("Can you type your answer here?"), .answer(.insert(.answer)))
        XCTAssertEqual(wish("Type it here."), .answer(.insert(.text)))
        XCTAssertEqual(wish("Type it is raining."), .type("it is raining"))
        XCTAssertEqual(wish("Go back"), .browserKey(KeyChord(.character("["), .command)))
        guard case let .open(app)? = wish("Öffne Notes"), case let .open(other)? = wish("打开微信"), case let .open(page)? = wish("Go to YouTube.") else { return XCTFail("Not opened") }
        XCTAssertEqual([app.address, other.address, page.address], ["Notes.app", "微信.app", "https://youtube.com"])
    }

    /// The shortcuts of a browser have these words as well.
    func testKeysComeBeforeNames() {
        for sentence in ["open a new tab", "open the find bar", "switch to the next tab", "go to the top"] {
            guard let wish = wish(sentence) else { return XCTFail(sentence) }
            if case .open = wish { XCTFail(sentence) }
        }
    }

    func testEveryBeginningIsNoticed() {
        for sentence in ["Hey Wisp, can you open Voice Memos please", "Please turn the volume down a little", "okay now type see you at five", "Could you copy your last answer", "forty five percent volume", "switch over to Notes"] {
            XCTAssertNotNil(wish(sentence), sentence)
            let words = sentence.split(separator: " ")
            for count in 0 ... words.count {
                let soFar = words.prefix(count).joined(separator: " ")
                XCTAssertTrue(InstantWords.mayBecomeWish(soFar, among: OpenWordsTests.names), "“\(soFar)” of “\(sentence)”")
            }
        }
    }

    /// "Again" does more of what there can be more of.
    func testWhatAgainMeans() {
        let louder = InstantWish.volume(.by(12))
        XCTAssertEqual([louder.repeated(.same), louder.repeated(.more), louder.repeated(.aLittle)], [louder, louder, .volume(.by(6))])
        for once in [InstantWish.type("hello"), .answer(.copy), wish("open Notes")] { XCTAssertNil(once?.repeated(.same)) }
        XCTAssertNil(InstantWish.volume(.mute).repeated(.more))
    }
}
