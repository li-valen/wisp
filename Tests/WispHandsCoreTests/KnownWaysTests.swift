import XCTest
@testable import WispHandsCore

final class KnownWaysTests: XCTestCase {
    private func step(_ command: HandCommand, _ kind: ElementKind? = nil, _ name: String = "") -> KnownWays.Step {
        KnownWays.Step(command, at: Aim(context: ActionContext(app: nil, kind: kind, name: name)))
    }

    private let e = HandTarget.element(ElementID(1))
    private var milk: [KnownWays.Step] {
        [step(.open("Reminders")), step(.wait()), step(.click(e), .button, "New Reminder"), step(.type(text: "Milk, for Dr. Smith\n", into: e), .field, "Title")]
    }

    func testTheNextRequestLikeItGetsTheNames() throws {
        let ways = KnownWays().adding(milk, for: "Put milk on my list")
        let note = try XCTUnwrap(ways.note(for: "put eggs on the list, please"))
        XCTAssertTrue(note.contains("\nopen \"Reminders\"\nclick \"New Reminder\"\ntype \"Title\" \"...\\n\"\n</way-1>"), note)
        XCTAssertFalse(note.contains("Smith") || note.lowercased().contains("milk"), "never what was typed")
    }

    func testAnythingElseGetsNothing() {
        let ways = KnownWays().adding(milk, for: "Put milk on my list")
        for request in ["Set a timer for ten minutes", "What's on my list?", "list", "", "Put it there"] { XCTAssertNil(ways.note(for: request), request) }
        XCTAssertNil(KnownWays().note(for: "Put milk on my list"))
    }

    /// Whose chat it was is nobody's business but theirs, and the next message is for somebody else.
    func testRowsLinksAndTabsHaveNoNames() throws {
        for kind in [ElementKind.row, .cell, .link, .tab] {
            let note = try XCTUnwrap(KnownWays().adding([step(.click(e), kind, "Sofia, See you at seven")], for: "Open the chat with Sofia").note(for: "Open the chat with Leo"))
            XCTAssertTrue(note.contains("click the \(kind.rawValue) that fits"), note)
            XCTAssertFalse(note.contains("Sofia"))
        }
    }

    func testWhatCannotBeRepeatedOrCouldGiveSomethingAwayIsNotKept() {
        let request = "Put milk on my list"
        for steps in [
            [], [step(.click(.pixel(PicturePixel(x: 1, y: 2))))], [step(.open("https://shop.example/?q=milk"))], [step(.open("mailto:anna@example.com"))],
            [step(.drag(from: e, to: e), .row, "A")], Array(repeating: step(.key(KeyChord(.named(.down)))), count: 11),
        ] { XCTAssertEqual(KnownWays().adding(steps, for: request), KnownWays()) }
        XCTAssertEqual(KnownWays().adding(milk, for: "do it"), KnownWays(), "nothing would tell it from others")
    }

    func testTheNewestOfTwoAlikeCounts() throws {
        let ways = KnownWays().adding(milk, for: "Put milk on my list").adding([step(.open("Notes"))], for: "Put milk on my list")
        XCTAssertTrue(try XCTUnwrap(ways.note(for: "Put eggs on my list")).contains("open \"Notes\""))
        XCTAssertNil(ways.forgetting("Put tea on my list").note(for: "Put eggs on my list"))
    }

    func testThereAreNeverMany() {
        let ways = (1...60).reduce(KnownWays()) { $0.adding([step(.open("App \($1)"))], for: "thing number \($1)") }
        XCTAssertNil(ways.note(for: "thing 3"))
        XCTAssertNotNil(ways.note(for: "thing 60"))
    }
}
