import XCTest
@testable import WispCore

/// Which questions are about several things. The note costs little, but nobody needs it for a single one.
final class ManyThingsTests: XCTestCase {
    func testSeveralThings() {
        for question in ["What do all of these do?", "What are these icons?", "Explain each of them", "Which of these buttons do I need?", "Give me some tips for this essay", "What are good ways to learn this?", "How can I improve my slide?"] {
            XCTAssertNotNil(ManyThings.note(for: question), question)
        }
    }

    func testOneThing() {
        for question in ["What does this do?", "Where is Share?", "What's on this page?", "Is this worth reading?", "Tell me a joke", "How do I export this?", "Make each line shorter", "Tip the driver"] {
            XCTAssertNil(ManyThings.note(for: question), question)
        }
    }

    /// It stands behind instructions that are nearly full, so it stays short, and names no draw line that could change.
    func testTheNoteIsShort() {
        XCTAssertLessThanOrEqual(ManyThings.text.split(whereSeparator: \.isWhitespace).count, 80)
        XCTAssertFalse(ManyThings.text.contains("@"))
    }
}
