import XCTest
@testable import WispHandsCore

/// Where a step is cut, so that Wisp looks again before it presses Return.
final class StepPartsTests: XCTestCase {
    private let field = ActionContext(kind: .field, name: "Email")
    private let area = ActionContext(kind: .area, name: "Message")
    private let send = ActionContext(kind: .button, name: "Send")

    /// The parts of a step, when the focus is there before each of them. The last one stays.
    private func parts(_ command: HandCommand, risk: Risk? = nil, in places: ActionContext...) -> [HandStep] {
        var cutter = StepParts()
        var left: HandStep? = HandStep(command, risk: risk)
        var parts: [HandStep] = []
        while let step = left {
            let (now, rest) = cutter.next(of: step, in: places[min(parts.count, places.count - 1)])
            parts.append(now)
            left = rest
        }
        return parts
    }

    private func texts(_ text: String, in places: ActionContext...) -> [String] {
        var cutter = StepParts()
        var left: HandStep? = HandStep(.type(text: text))
        var texts: [String] = []
        while let step = left {
            let (now, rest) = cutter.next(of: step, in: places[min(texts.count, places.count - 1)])
            texts.append(now.command.typedText)
            left = rest
        }
        return texts
    }

    func testReturnInAFieldIsAPartOfItsOwn() {
        XCTAssertEqual(texts("ada@example.com\n", in: field), ["ada@example.com", "\n"])
        XCTAssertEqual(texts("ada", in: field), ["ada"])
        XCTAssertEqual(texts("ada\tBerlin", in: field), ["ada\tBerlin"], "Tab alone sets nothing off")
        XCTAssertEqual(texts("ada\tBerlin\n", in: field), ["ada\tBerlin", "\n"])
        XCTAssertEqual(texts("\n", in: field), ["\n"])
    }

    func testATextAreaTakesALongTextInOnePiece() {
        let text = String(repeating: "A line.\n", count: 100)
        XCTAssertEqual(texts(text, in: area), [text])
        XCTAssertEqual(texts("See you.\t\n", in: area, send), ["See you.\t", "\n"], "Tab may have led to a button")
        XCTAssertEqual(texts("a\tb\nc\td\n", in: area), ["a\tb", "\nc\td\n"], "Tab stays in this one")
    }

    /// Once a Return has left everything as it was, looking again would only cost time.
    func testOnlyTheFirstReturnsAreLookedAtWhileNothingChanges() {
        let silent = ActionContext(app: FrontApp(name: "Game", bundleID: "x"))
        XCTAssertEqual(texts("a\nb\nc\nd\n", in: silent), ["a", "\n", "b\nc\nd\n"])
        XCTAssertEqual(texts("a\nb\nc", in: field, field, send), ["a", "\n", "b", "\n", "c"], "the Return has opened something")
    }

    func testAChoiceFromAPopUpIsNotCut() {
        let choice = HandCommand.type(text: "Blue\n", into: .element(ElementID(1)))
        XCTAssertEqual(parts(choice, in: ActionContext(kind: .popup, name: "Color")), [HandStep(choice)])
    }

    func testSearchFieldsAndTerminalsNeedNoSecondLook() {
        XCTAssertEqual(texts("milk\n", in: ActionContext(kind: .search)), ["milk\n"])
        XCTAssertEqual(texts("example.com\n", in: ActionContext(kind: .field, name: "Address and search bar")), ["example.com\n"])
        let terminal = ActionContext(app: FrontApp(name: "Terminal", bundleID: "com.apple.Terminal"), kind: .area)
        XCTAssertEqual(texts("ls\nrm a\n", in: terminal), ["ls\nrm a\n"], "every line is judged by its words")
    }

    func testRepeatedReturnsAreLookedAtOneByOne() {
        let enter = KeyChord(.named(.enter))
        XCTAssertEqual(parts(.key(enter, times: 3), in: field, send, send).map(\.command), [.key(enter), .key(enter), .key(enter)])
        XCTAssertEqual(parts(.key(enter, times: 9), in: area).map(\.command), [.key(enter), .key(enter, times: 8)])
        let down = HandCommand.key(KeyChord(.named(.down)), times: 9)
        XCTAssertEqual(parts(down, in: field).map(\.command), [down])
    }

    func testClaudesMarkGoesWithTheReturn() {
        XCTAssertEqual(parts(.type(text: "Hi\n"), risk: .send, in: field), [
            HandStep(.type(text: "Hi")), HandStep(.type(text: "\n"), risk: .send),
        ])
        XCTAssertEqual(parts(.type(text: "Hi"), risk: .send, in: field), [HandStep(.type(text: "Hi"), risk: .send)])
        XCTAssertEqual(parts(.key(KeyChord(.named(.enter)), times: 2), risk: .pay, in: field).first?.risk, .pay)
    }

    func testOnlyTheFirstPartGoesToTheTarget() {
        let target = HandTarget.element(ElementID(5))
        XCTAssertEqual(parts(.type(text: "Ann\n", into: target), in: field).map(\.command), [
            .type(text: "Ann", into: target), .type(text: "\n"),
        ])
    }
}
