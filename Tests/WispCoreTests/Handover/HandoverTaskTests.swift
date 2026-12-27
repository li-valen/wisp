import WispCore
import XCTest

final class HandoverTaskTests: XCTestCase {
    private let new = HandoverTask()

    func testNobodyClaimsAnythingBeforeACommandWorked() {
        XCTAssertFalse(new.replyBegan().isOnlyClaim, "Words before the steps are Claude's own")
        XCTAssertTrue(new.replyBegan().replyEnded().isOnlyClaim, "What comes then is the sentence of done")
        XCTAssertTrue(new.replyBegan().tried(hasWorked: false).replyEnded().isOnlyClaim)
        XCTAssertFalse(new.replyBegan().tried(hasWorked: true).replyEnded().isOnlyClaim)
        XCTAssertFalse(new.replyBegan().replyEnded().replyBegan().isOnlyClaim, "The next turn talks again")
    }

    func testOneThatWorkedIsEnoughWhateverFailsAfterwards() {
        let task = new.tried(hasWorked: true).tried(hasWorked: false).replyEnded()
        XCTAssertFalse(task.isOnlyClaim)
        XCTAssertNil(task.ending(after: "Export is open."))
    }

    /// Both have to be true in every case, also when the export was done long ago.
    func testTheEndingSaysOnlyWhatWispKnows() {
        XCTAssertEqual(new.ending(after: "That's already exported, the PDF is on your desktop."), "I didn't change anything.")
        XCTAssertEqual(new.ending(after: ""), "I didn't change anything.")
        // Half of a text may have been typed, so "I didn't change anything" could be wrong.
        XCTAssertEqual(new.tried(hasWorked: false).ending(after: "The field is gone."), "That didn't work.")
    }

    func testAQuestionBackIsLeftAlone() {
        for answer in ["Which folder should it go in?", "Which one? ", "Should I name it \"Notes?\"", "保存到哪里？"] {
            XCTAssertNil(new.ending(after: answer), answer)
            XCTAssertNil(new.tried(hasWorked: false).ending(after: answer), answer)
        }
        XCTAssertNotNil(new.ending(after: "Which folder? I took the first one."))
    }
}
