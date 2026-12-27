import XCTest
@testable import WispCore

/// "Copy that board" and its like, and what only sounds like it.
final class CopyWordsTests: XCTestCase {
    func testWhatIsMeant() {
        let sentences: [(String, CopyWords.Wish)] = [
            ("Copy that board", .board), ("Can you copy the board to my clipboard, please?", .board), ("Copy this board for me", .board), ("Hey Wisp, grab that sheet", .board),
            ("Copy that", .that), ("Okay, copy it", .that), ("Copy that please", .that), ("Great, now copy all of it", .that), ("Copy that to the clipboard", .that),
            ("Copy the reply", .text), ("Copy your answer", .text), ("I want to copy the whole text", .text), ("Copy the list.", .text), ("copy that translation", .text),
            ("Copy the command", .code), ("Copy that code please", .code), ("Just copy the last command", .code), ("copy that line of code", .code),
        ]
        for (sentence, wish) in sentences { XCTAssertEqual(CopyWords.wish(in: sentence), wish, sentence) }
    }

    func testAnythingMoreIsForClaude() {
        for sentence in [
            "Copy that as LaTeX", "Copy the first line", "Copy that into Notes", "How do I copy that?", "Copy this file to the desktop", "Copy", "Copy the", "Copy the boards of last week",
            "Don't copy that", "Copy that and paste it in Slack", "Copy the second paragraph", "What does the command do?", "Copyright", "Copy editor", "",
        ] {
            XCTAssertNil(CopyWords.wish(in: sentence), sentence)
        }
    }
}
