import CoreGraphics
import XCTest
@testable import WispHandsCore

final class InputPlannerTests: XCTestCase {
    private let here = CGPoint(x: 100, y: 200)
    private let target = HandTarget.element(ElementID(1))

    private func events(_ steps: [InputStep]) -> [InputEvent] {
        steps.compactMap { if case let .post(event) = $0 { return event } else { return nil } }
    }

    private func events(for command: HandCommand, kind: ElementKind? = nil) -> [InputEvent] {
        let aim = Aim(point: here, end: CGPoint(x: 180, y: 120), context: ActionContext(kind: kind))
        return events(InputPlanner.steps(for: command, aim: aim))
    }

    private func texts(_ events: [InputEvent]) -> [String] {
        events.compactMap { if case let .text(text) = $0 { return text } else { return nil } }
    }

    func testAClickGoesThereThenPressesOnce() {
        XCTAssertEqual(events(for: .click(target)), [
            .move(to: here), .buttonDown(.left, at: here), .buttonUp(.left, at: here),
        ])
        XCTAssertEqual(events(for: .click(target, .right)), [
            .move(to: here), .buttonDown(.right, at: here), .buttonUp(.right, at: here),
        ])
    }

    func testTheSecondPressOfADoubleClickSaysSo() {
        XCTAssertEqual(events(for: .click(target, .double)).suffix(2), [
            .buttonDown(.left, at: here, clicks: 2), .buttonUp(.left, at: here, clicks: 2),
        ])
    }

    func testLongTextArrivesWholeInPiecesOneEventCanCarry() {
        let text = String(repeating: "Grüße, 世界! 👩‍👩‍👧‍👦 e\u{301} 🇩🇪 ", count: 90)
        let pieces = texts(events(for: .type(text: text)))
        XCTAssertEqual(pieces.joined(), text)
        XCTAssertTrue(pieces.allSatisfy { (1...InputEvent.maxTextUnits).contains($0.utf16.count) })
        XCTAssertEqual(pieces.flatMap(Array.init), Array(text), "a character was torn apart")
    }

    func testACharacterTooLongForOneEventStillArrivesWhole() {
        let tower = "a" + String(repeating: "\u{301}", count: 45)
        XCTAssertEqual(tower.count, 1)
        let pieces = texts(events(for: .type(text: "x" + tower)))
        XCTAssertEqual(Array(pieces.joined().utf16), Array(("x" + tower).utf16))
        XCTAssertTrue(pieces.allSatisfy { $0.utf16.count <= InputEvent.maxTextUnits })
    }

    func testLineBreaksAndTabsAreKeys() {
        let enter = KeyChord(.named(.enter)), tab = KeyChord(.named(.tab))
        XCTAssertEqual(events(for: .type(text: "a\nb\tc")), [
            .text("a"), .keyDown(enter), .keyUp(enter), .text("b"), .keyDown(tab), .keyUp(tab), .text("c"),
        ])
        XCTAssertEqual(events(for: .type(text: "\r\n")), [.keyDown(enter), .keyUp(enter)], "one line break, one Return")
    }

    func testControlCharactersThatAppsTakeForKeysAreLeftOut() {
        XCTAssertEqual(texts(events(for: .type(text: "a\u{03}b\u{1B}c\u{08}\u{7F}"))), ["abc"])
    }

    func testTheFocusIsLookedAtAgainEvery200CharactersAndAroundKeys() {
        let stretches = InputPlanner.stretches(of: String(repeating: "x", count: 450) + "\ny")
        XCTAssertEqual(stretches.map { texts(events($0.steps)).joined().count }, [200, 200, 50, 0, 1])
        XCTAssertEqual(stretches.map(\.key), [nil, nil, nil, .enter, nil])
    }

    func testOnlyAOneLineFieldThatWasNamedIsReplaced() {
        let selectAll = KeyChord(.character("a"), .command)
        XCTAssertEqual(events(for: .type(text: "x", into: target), kind: .field), [
            .keyDown(selectAll), .keyUp(selectAll), .text("x"),
        ])
        XCTAssertEqual(events(for: .type(text: "x", into: target), kind: .area), [.text("x")])
        XCTAssertEqual(events(for: .type(text: "x"), kind: .field), [.text("x")])
        XCTAssertEqual(events(for: .type(text: "x", into: target)), [.text("x")], "unknown, so nothing may be wiped")
    }

    func testTypingNothingEmptiesAOneLineField() {
        XCTAssertEqual(events(for: .type(text: "", into: target), kind: .search).last, .keyUp(KeyChord(.named(.delete))))
        XCTAssertEqual(events(for: .type(text: "", into: target), kind: .area), [])
    }

    func testAKeyIsLetGoBeforeItIsPressedAgain() {
        let down = KeyChord(.named(.down))
        XCTAssertEqual(events(for: .key(down, times: 2)), [.keyDown(down), .keyUp(down), .keyDown(down), .keyUp(down)])
    }

    func testScrollingGoesTheWayItSays() {
        let directions: [(ScrollDirection, Double, Double)] = [
            (.down, 100, 0), (.up, -100, 0), (.right, 0, 100), (.left, 0, -100),
        ]
        for (direction, down, right) in directions {
            XCTAssertEqual(events(for: .scroll(direction, steps: 1)), [
                .move(to: here), .scroll(down: down, right: right, at: here),
            ])
        }
        XCTAssertEqual(events(for: .scroll(.down, steps: 5)).count, 6)
    }

    func testADragWaitsMovesInEightPartsAndLetsGoAtTheEnd() {
        let end = CGPoint(x: 180, y: 120)
        let steps = InputPlanner.steps(for: .drag(from: target, to: target), aim: Aim(point: here, end: end))
        XCTAssertEqual(steps[1...2], [.post(.buttonDown(.left, at: here)), .pause(.milliseconds(50))])
        let moves = events(steps).filter { if case .drag = $0 { return true } else { return false } }
        XCTAssertEqual(moves.count, 8)
        XCTAssertEqual(moves.first, .drag(.left, to: CGPoint(x: 110, y: 190)))
        XCTAssertEqual(moves.last, .drag(.left, to: end))
        XCTAssertEqual(steps.last, .post(.buttonUp(.left, at: end)))
    }

    func testNothingIsPlannedWithoutAPlaceOrForOtherCommands() {
        let commands: [HandCommand] = [
            .click(target), .scroll(.down), .drag(from: target, to: target), .open("Notes"), .focus(app: "Notes"),
            .menu(["File"]), .wait(), .done("Ready."),
        ]
        for command in commands { XCTAssertEqual(InputPlanner.steps(for: command, aim: Aim()), []) }
    }

    /// All the way to the top takes no longer than the longest line that Claude can write.
    func testManyStepsGoInLargerPieces() throws {
        let aim = Aim(point: CGPoint(x: 5, y: 6))
        func amounts(_ steps: Int) -> [Double] {
            InputPlanner.steps(for: .scroll(.up, steps: steps), aim: aim).compactMap {
                if case let .post(.scroll(down, _, _)) = $0 { down } else { nil }
            }
        }
        XCTAssertEqual(amounts(50), Array(repeating: -100, count: 50))
        XCTAssertEqual(amounts(75), Array(repeating: -150, count: 50))
        XCTAssertEqual(amounts(2_500), Array(repeating: -5_000, count: 50))
        XCTAssertEqual(amounts(0), [])
    }
}
