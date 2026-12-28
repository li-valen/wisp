import XCTest
@testable import Wisp

/// Somebody is in the middle of a question and clicks one in the list. What they wrote is not lost.
@MainActor
final class PutAsideTests: XCTestCase {
    private func field(_ text: String = "") -> TypedQuestion {
        let field = TypedQuestion()
        field.text = text
        return field
    }

    func testHalfAQuestionComesBackOnceTheOtherOneWasAsked() {
        let field = field("And how do I")
        field.put("Where is Save?")
        XCTAssertEqual(field.text, "Where is Save?")
        XCTAssertEqual(field.aside, ["And how do I"])
        XCTAssertEqual(field.take(), "Where is Save?")
        XCTAssertEqual(field.text, "And how do I")
        XCTAssertEqual(field.aside, [])
        XCTAssertFalse(field.isBeingTyped, "a task does not wait for it")
        XCTAssertEqual(field.take(), "And how do I")
        XCTAssertEqual(field.text, "")
    }

    func testItCanBeTakenBackAtOnce() {
        let field = field("And how do I")
        field.put("Where is Save?")
        field.takeBack()
        XCTAssertEqual(field.text, "And how do I")
        XCTAssertEqual(field.aside, [])
        field.takeBack()
        XCTAssertEqual(field.text, "And how do I")
    }

    func testOnlyWhatThePersonWroteIsPutAside() {
        let field = field("  ")
        field.put("Where is Save?")
        field.put("What is a kernel?")
        field.put("What is a kernel?")
        XCTAssertEqual(field.text, "What is a kernel?")
        XCTAssertEqual(field.aside, [], "both came from the list")
        field.text = "What is a kernel of T?"
        field.put("Where is Save?")
        XCTAssertEqual(field.aside, ["What is a kernel of T?"], "this one was changed")
        field.text = "Where is Open?"
        field.put("What is a kernel?")
        XCTAssertEqual(field.aside, ["What is a kernel of T?", "Where is Open?"])
        field.takeBack()
        XCTAssertEqual(field.text, "Where is Open?")
        XCTAssertEqual(field.take(), "Where is Open?")
        XCTAssertEqual(field.text, "What is a kernel of T?")
    }

    /// The question comes back so that Return tries again, and the half one waits a little longer.
    func testAQuestionThatFailedTakesItsPlaceAgain() {
        let field = field("And how do I")
        field.put("Where is Save?")
        _ = field.take()
        field.failed()
        XCTAssertEqual(field.text, "Where is Save?")
        XCTAssertEqual(field.aside, ["And how do I"])
        _ = field.take()
        field.text = "And how do I do this"
        field.failed()
        XCTAssertEqual(field.text, "And how do I do this", "they went on writing")
        XCTAssertEqual(field.aside, [])
        // One of their own that failed is not from the list, so it is kept like the others.
        let other = self.field("Why?")
        _ = other.take()
        other.failed()
        XCTAssertEqual(other.text, "Why?")
        other.put("Where is Save?")
        XCTAssertEqual(other.aside, ["Why?"])
    }
}
