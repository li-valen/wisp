import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What is noted of an answer, and which part of it belongs to words that were cut off.
final class ToldAnswerTests: XCTestCase {
    private let layer = UUID()
    private func kind(_ index: Int) -> ToldAnswer.Kind { .mark(layer, index) }
    private func mark(_ x: CGFloat) -> ToldAnswer.Mark {
        ToldAnswer.Mark(command: .circle(around: CGRect(x: x, y: 20, width: 30, height: 10), label: "\(Int(x))"), picture: PixelSize(width: 1600, height: 1000), display: CGRect(x: 0, y: 0, width: 800, height: 500))
    }

    private var told: ToldAnswer {
        var told = ToldAnswer()
        told.shows(kind(0))
        told.says("Here is the one.")
        told.says("\n")
        told.shows(kind(1))
        told.shows(kind(2))
        told.says("And here is that.")
        told.shows(kind(3))
        for index in 0 ..< 4 { told.drew(kind(index), as: mark(CGFloat(index))) }
        return told
    }

    private func labels(_ told: ToldAnswer?) -> [String]? { told?.shown.compactMap { $0.command.shown?.0 } }

    func testAllOfItWithAllOfTheWords() {
        XCTAssertEqual(labels(told.upTo("Here is the one. And here is that.")), ["0", "1", "2", "3"], "The last one belongs to the last words")
    }

    func testWhatWasCutOffHasNoneOfTheRest() {
        XCTAssertEqual(labels(told.upTo("Here is the one.")), ["0"])
        XCTAssertEqual(labels(told.upTo("Here is the one. And here")), ["0", "1", "2"])
    }

    func testOtherWordsHaveNothingToShow() {
        for words in ["", "Done.", "There is the one.", "Here is the one. And here is that. More."] { XCTAssertNil(told.upTo(words), words) }
    }

    /// It is written on a board if its thing is gone, and there it is one sentence, however the voice divides it.
    func testTheSentenceOfAThingIsAWholeOne() {
        var told = ToldAnswer()
        told.says("First, ")
        told.shows(kind(0))
        told.says("operators have opened thirty four new night routes since twenty twenty one, so the beds")
        told.says(" are back. And more.")
        told.shows(kind(1))
        XCTAssertEqual(told.sentence(with: 1), "operators have opened thirty four new night routes since twenty twenty one, so the beds are back.")
        XCTAssertEqual(told.sentence(with: 3), "And more.", "Nothing comes after it, so it belongs to the last one")
    }

    func testWhatWasNeverDrawnIsNotShown() {
        var told = ToldAnswer()
        told.shows(kind(0))
        told.shows(.wipe)
        told.says("Words.")
        XCTAssertEqual(told.pieces.count, 2)
        XCTAssertEqual(labels(told), [])
    }

    func testAMarkGoesWhereItsThingHasGone() throws {
        // The same display with a picture half as large.
        let screen = DrawnScreen(id: 1, displayFrame: CGRect(x: 0, y: 0, width: 800, height: 500), picture: PixelSize(width: 800, height: 500)), mark = mark(100)
        XCTAssertEqual(mark.moved(to: .unmoved, on: screen)?.place, CGRect(x: 50, y: 10, width: 15, height: 5))
        XCTAssertNil(mark.moved(to: .gone, on: screen))
        let words = ToldAnswer.Anchor(thing: .init(words: "one"), place: CGRect(x: 50, y: 400, width: 20, height: 10))
        XCTAssertEqual(mark.moved(to: .found(words, at: CGRect(x: 60, y: 430, width: 20, height: 10)), on: screen)?.place, CGRect(x: 60, y: -20, width: 15, height: 5))
        let button = ToldAnswer.Anchor(thing: .init(words: "one"), place: .zero, isAround: true)
        XCTAssertEqual(mark.moved(to: .found(button, at: CGRect(x: 60, y: 430, width: 24, height: 20)), on: screen)?.place, CGRect(x: 60, y: 50, width: 24, height: 20))
        XCTAssertEqual(mark.moved(to: .found(button, at: .zero), on: screen)?.shown?.0, "100", "with its label")
    }

    func testEveryKindOfMarkCanGoSomewhereElse() {
        let marks: [DrawCommand] = [
            .arrow(from: CGPoint(x: 1, y: 2), to: CGPoint(x: 30, y: 40), label: "a", screen: 2), .pen(through: [CGPoint(x: 1, y: 2), CGPoint(x: 8, y: 9), CGPoint(x: 5, y: 1)], label: "b", screen: 2),
            .underline(at: CGPoint(x: 4, y: 5), width: 60, label: "c", screen: 2), .step(number: 3, at: CGPoint(x: 7, y: 8), label: "d", screen: 2), .marker(over: CGRect(x: 1, y: 2, width: 3, height: 4), label: "e", screen: 2),
        ]
        for mark in marks {
            let there = mark.mapped(onto: 1) { CGPoint(x: $0.x + 10, y: $0.y + 20) }, back = there?.mapped(onto: 2) { CGPoint(x: $0.x - 10, y: $0.y - 20) }
            XCTAssertEqual(back, mark)
            XCTAssertEqual(there?.reach?.origin.x, mark.reach.map { $0.origin.x + 10 })
        }
        XCTAssertNil(DrawCommand.clear.mapped(onto: 1) { $0 })
    }
}
