import CoreGraphics
import LiveWatchCore
import WispHandsCore
import XCTest

final class FirstClickGuessTests: XCTestCase {
    func testTheButtonThatSharesTheMostWordsWithTheRequest() {
        let elements = [button(1, "New Message"), button(2, "Send Message"), button(3, "Archive")]
        XCTAssertEqual(guess("Send the message", elements), .click(.element(ElementID(2))))
    }

    func testWordsMatchInAnyCaseAndWithoutAccents() {
        XCTAssertEqual(guess("ARCHIVE it!", [button(7, "archive")]), .click(.element(ElementID(7))))
        XCTAssertEqual(guess("löschen", [button(7, "Loschen")]), .click(.element(ElementID(7))))
    }

    func testOnlyWholeWordsCount() {
        XCTAssertNil(guess("open the sender's page", [button(1, "Send")]))
    }

    func testATieIsNoGuess() {
        XCTAssertNil(guess("send it", [button(1, "Send"), button(2, "Send Later")]))
        XCTAssertNil(guess("open Monday", [button(1, "Monday", .row), button(2, "Monday", .row)]))
    }

    func testAWordSaidTwiceCountsOnce() {
        XCTAssertNil(guess("send send archive", [button(1, "Send"), button(2, "Archive")]))
    }

    func testWithoutASharedWordThereIsNoGuess() {
        XCTAssertNil(guess("pay for this", [button(1, "Place your order")]))
        XCTAssertNil(guess("", [button(1, "Send")]))
        XCTAssertNil(guess("send", []))
    }

    func testSmallWordsDoNotCount() {
        XCTAssertNil(guess("move this to the top", [button(1, "To the Back")]))
        XCTAssertNil(guess("schick das an die Bank", [button(1, "An die Tür")]))
    }

    func testDimmedAndNamelessOnesAreLeftOut() {
        let elements = [button(1, "Send", states: [.dimmed]), button(2, ""), button(3, "  ")]
        XCTAssertNil(guess("send", elements))
        XCTAssertEqual(guess("send", elements + [button(4, "Send now")]), .click(.element(ElementID(4))))
    }

    func testTextAndPasswordFieldsAreNeverGuessed() {
        for kind in ElementKind.allCases where kind.isText || [.password, .slider, .stepper].contains(kind) {
            XCTAssertNil(guess("search mail", [button(1, "Search mail", kind)]), kind.rawValue)
        }
    }

    func testEveryOtherKindCanBe() {
        let kinds: [ElementKind] = [
            .button, .link, .checkbox, .switch, .radio, .tab, .popup, .item, .disclosure, .row, .cell,
        ]
        for kind in kinds {
            XCTAssertEqual(guess("drafts", [button(9, "Drafts", kind)]), .click(.element(ElementID(9))), kind.rawValue)
        }
    }

    func testOnlyTheFirstTwentyFourCandidatesAreLookedAt() {
        // Fields and dimmed ones do not use up a place.
        let fields = (1...30).map { button($0, "Send", .field) }
        let others = (31...53).map { button($0, "Other \($0)") }
        XCTAssertEqual(guess("send", fields + others + [button(54, "Send")]), .click(.element(ElementID(54))))
        XCTAssertNil(guess("send", fields + others + [button(99, "Another"), button(54, "Send")]))
    }

    private func guess(_ request: String, _ elements: [ScreenElement]) -> HandCommand? {
        FirstClickGuess.command(for: request, in: ElementList(app: nil, elements: elements))
    }

    private func button(
        _ number: Int, _ name: String, _ kind: ElementKind = .button, states: Set<ElementState> = []
    ) -> ScreenElement {
        ScreenElement(
            id: ElementID(number), kind: kind, name: name, states: states, frame: CGRect(x: 0, y: 0, width: 40, height: 20)
        )
    }
}
