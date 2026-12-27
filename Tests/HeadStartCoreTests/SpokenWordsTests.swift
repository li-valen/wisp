import HeadStartCore
import XCTest

final class SpokenWordsTests: XCTestCase {
    private func assertSame(_ one: String, _ other: String, line: UInt = #line) {
        XCTAssertEqual(SpokenWords(one), SpokenWords(other), line: line)
    }

    private func assertDifferent(_ one: String, _ other: String, line: UInt = #line) {
        XCTAssertNotEqual(SpokenWords(one), SpokenWords(other), line: line)
    }

    func testCasePunctuationAndFillerDoNotCount() {
        assertSame("open notes and write a list", "Open Notes, and write a list.")
        assertSame("um open uh notes", "Open Notes")
        assertSame("no,wait", "no wait")
        assertSame("what\u{2019}s this?", "What's this")
        assertSame("no \u{2014} wait\u{2026}", "no wait")
        assertSame("say \u{201C}hello\u{201D}", "say hello")
    }

    func testOneImportantWordCounts() {
        assertDifferent("send it to Anna", "don't send it to Anna")
        assertDifferent("do delete the draft", "don't delete the draft")
        assertDifferent("delete the draft", "delete the draft no wait keep it")
        assertDifferent("open the first one", "open the second one")
    }

    func testWordsThatOnlyDifferByAnApostropheStayApart() {
        assertDifferent("we're late", "were late")
        assertDifferent("I'll call", "ill call")
    }

    func testNumbersAndSymbolsKeepTheirMeaning() {
        assertDifferent("set it to 3.5", "set it to 35")
        assertDifferent("wake me at 10:30", "wake me at 1030")
        assertDifferent("add 1,000 dollars", "add 1 000 dollars")
        assertDifferent("what is 20% of 50", "what is 20 of 50")
        assertDifferent("set it to -5", "set it to 5")
        assertDifferent("open a.txt", "open a txt")
        for minus in ["-", "\u{2013}", "\u{2212}"] {
            for amount in ["5", "$5", "\u{20AC}5", ".5", "$.5"] {
                assertDifferent("set it to \(minus)\(amount)", "set it to \(amount)")
                assertSame("set it to \(minus)\(amount)", "set it to -\(amount)")
            }
        }
        assertDifferent("set it to $-5", "set it to $5")
        assertSame("no - $5", "no $5")
        assertSame("no \u{2013} wait", "no wait")
    }

    func testWordsThatOnlySoundLikeFillerCount() {
        assertDifferent("uh-huh do it", "do it")
        assertDifferent("I like this", "I this")
        assertDifferent("what does ER mean", "what does mean")
    }

    func testFillerFollowsTheLanguage() {
        let (one, other) = ("stell den Wecker um 5", "stell den Wecker 5")
        XCTAssertNotEqual(SpokenWords(one, language: "de"), SpokenWords(other, language: "de"))
        XCTAssertEqual(SpokenWords("ähm stell den Wecker", language: "de"), SpokenWords("Stell den Wecker", language: "de"))
    }

    func testChineseIsComparedByCharacterAndCountsHalf() {
        assertSame("打开备忘录，写一个清单。", "打开 备忘录 写一个清单")
        XCTAssertEqual(SpokenWords("打开备忘录写清单").count, 4)
        assertDifferent("删除草稿", "不删除草稿")
    }

    func testCountsWords() {
        XCTAssertEqual(SpokenWords("").count, 0)
        XCTAssertEqual(SpokenWords("Um, what is this?").count, 3)
    }
}
