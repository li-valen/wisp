import WispCore
import XCTest
@testable import WispHandsCore

final class CopyingWordsTests: XCTestCase {
    func testWhoAsksForSomethingOnTheClipboard() {
        for words in ["Copy the address from this mail", "Put the link on my clipboard", "Cut the last paragraph and paste it at the top", "Kopiere die Adresse", "复制这个链接"] {
            XCTAssertTrue(CopyingWords.askForIt(words), words)
        }
        for words in ["Move that to the other list", "Put milk on my list", "Make it bold", "Yes"] { XCTAssertFalse(CopyingWords.askForIt(words), words) }
        XCTAssertTrue(CopyingWords.askForIt("Yes", after: Exchange(user: "Where is the link?", assistant: "At the top. Shall I copy it?")))
        XCTAssertTrue(CopyingWords.askForIt("Do it for me", after: Exchange(user: "How do I copy this chart?", assistant: "Click it, then press Command and C.")))
    }
}
