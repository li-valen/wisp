import XCTest
@testable import WispCore

/// "Copy that board" and its like, and what only sounds like it.
final class CopyWordsTests: XCTestCase {
    func testWhatIsMeant() {
        let sentences: [(String, CopyWords.Wish)] = [
            ("Copy that board", .board), ("Can you copy the board to my clipboard, please?", .board), ("Copy this board for me", .board), ("Hey Wisp, grab that sheet", .text),
            ("Copy that", .that), ("Okay, copy it", .that), ("Copy that please", .that), ("Great, now copy all of it", .that), ("Copy that to the clipboard", .that),
            ("Copy the reply", .text), ("Copy your answer", .text), ("I want to copy the whole text", .text), ("Copy the list.", .text), ("copy that translation", .text),
            ("Copy your last answer", .text), ("Copy this email", .text), ("Copy my notes", .text), ("Copy this sheet", .text),
            ("Copy the command", .code(.one)), ("Copy that code please", .code(.all)), ("Copy both commands", .code(.all)),
            ("Just copy the last command", .code(.last)), ("copy that line of code", .code(.one)), ("Copy the last line of code", .code(.lastLine)),
        ]
        for (sentence, wish) in sentences { XCTAssertEqual(CopyWords.wish(in: sentence), wish, sentence) }
    }

    func testAnythingMoreIsForClaude() {
        for sentence in [
            "Copy that as LaTeX", "Copy the first line", "Copy that into Notes", "How do I copy that?", "Copy this file to the desktop", "Copy", "Copy the", "Copy the boards of last week",
            "Don't copy that", "Copy that and paste it in Slack", "Copy the second paragraph", "Copy the last paragraph", "Copy this paragraph", "Copy the last line", "Copy the last message", "Copy the last email",
            "What does the command do?", "Copyright", "Copy editor", "",
        ] {
            XCTAssertNil(CopyWords.wish(in: sentence), sentence)
        }
    }
}
