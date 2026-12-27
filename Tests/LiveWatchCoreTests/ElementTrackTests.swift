import CoreGraphics
@testable import LiveWatchCore
import WispHandsCore
import XCTest

final class ElementTrackTests: XCTestCase {
    /// Rows of 20 points, one below the other, from the top of a window at 100, 200. An empty name leaves a gap.
    private func rows(_ entries: [(Int, String)], from top: Double = 0) -> [ScreenElement] {
        entries.enumerated().map { index, entry in
            element(entry.0, .row, entry.1, y: top + Double(index) * 20)
        }
    }

    private func element(
        _ number: Int, _ kind: ElementKind, _ name: String, x: Double = 0, y: Double, width: Double = 300
    ) -> ScreenElement {
        ScreenElement(
            id: ElementID(number), kind: kind, name: name, frame: CGRect(x: 100 + x, y: 200 + y, width: width, height: 20)
        )
    }

    private func find(_ number: Int, from old: [ScreenElement], in new: [ScreenElement]) -> ElementPlace {
        ElementTrack.find(
            ElementID(number), from: ElementList(app: nil, elements: old), in: ElementList(app: nil, elements: new)
        )
    }

    private func found(_ number: Int, in list: [ScreenElement]) throws -> ElementPlace {
        .found(try XCTUnwrap(list.first { $0.id == ElementID(number) }))
    }

    // MARK: - Found

    func testAnElementWithANameOfItsOwnIsFoundWhereverItIs() throws {
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Paul")])
        let after = rows([(3, "Paul"), (1, "Anna"), (2, "Monday")], from: 40)
        XCTAssertEqual(find(2, from: before, in: after), try found(2, in: after))
        XCTAssertEqual(find(2, from: before, in: before), try found(2, in: before))
    }

    func testARowAmongEqualNamesIsFoundAfterScrolling() throws {
        let names = [(1, "Anna"), (2, "Monday"), (3, "Monday"), (4, "Paul"), (5, "Monday"), (6, "Rent")]
        let after = rows(Array(names.dropFirst()))
        for number in [2, 3, 5] {
            XCTAssertEqual(find(number, from: rows(names), in: after), try found(number, in: after))
        }
    }

    func testBoxesWithoutNamesAreFoundByTheirNumbersWhenTheyMoveTogether() throws {
        let boxes = { (top: Double) in (1...6).map { self.element($0, .checkbox, "", y: top + Double($0) * 20, width: 14) } }
        XCTAssertEqual(find(3, from: boxes(0), in: boxes(-40)), try found(3, in: boxes(-40)))
        // A new one above the third pushes only the rest down.
        let after = Array(boxes(0).prefix(2)) + [element(9, .checkbox, "", y: 60, width: 14)] + Array(boxes(20).dropFirst(2))
        XCTAssertEqual(find(3, from: boxes(0), in: after), try found(3, in: after))
        XCTAssertEqual(find(1, from: boxes(0), in: after), try found(1, in: after))
    }

    /// Pages often build the row anew, and then it has another number.
    func testARowThatWasBuiltAnewIsFoundByWhatIsAroundIt() throws {
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Paul"), (4, "Monday"), (5, "Rent")])
        let after = rows([(1, "Anna"), (9, "Monday"), (3, "Paul"), (4, "Monday"), (5, "Rent")], from: 60)
        XCTAssertEqual(find(2, from: before, in: after), try found(9, in: after))
    }

    func testAFieldIsTheSameWhateverItIsCalledNow() throws {
        let after = [element(1, .field, "", y: 40)]
        XCTAssertEqual(find(1, from: [element(1, .field, "Search", y: 0)], in: after), try found(1, in: after))
    }

    /// Sorting a list of a page takes a row out of its surroundings, but the page keeps its number.
    func testARowThatWasSortedElsewhereKeepsItsNumber() throws {
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Paul"), (4, "Rent"), (5, "Monday"), (6, "Zoo")])
        let after = rows([(1, "Anna"), (3, "Paul"), (4, "Rent"), (5, "Monday"), (2, "Monday"), (6, "Zoo")])
        XCTAssertEqual(find(2, from: before, in: after), try found(2, in: after))
    }

    // MARK: - Gone

    func testWhatIsNoLongerListedIsGone() {
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Paul")])
        XCTAssertEqual(find(2, from: before, in: rows([(1, "Anna"), (3, "Paul")])), .gone)
        XCTAssertEqual(find(2, from: before, in: []), .gone)
        XCTAssertEqual(find(7, from: before, in: before), .gone, "never listed")
        XCTAssertEqual(find(2, from: before, in: [element(2, .button, "Monday", y: 20)]), .gone, "another kind of thing")
    }

    func testARowThatStandsForSomethingElseNowIsGone() {
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Paul")])
        XCTAssertEqual(find(2, from: before, in: rows([(1, "Rent"), (2, "Tuesday"), (3, "Zoo")])), .gone)
    }

    // MARK: - Not to be guessed

    /// Lists on the Mac use the views of rows that were scrolled out for those that come in.
    func testANumberThatWasGivenToAnotherRowWithThatNameIsNotTrusted() {
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Paul"), (4, "Rent"), (5, "Zoo")])
        let after = rows([(4, "Rent"), (5, "Zoo"), (1, "Berlin"), (2, "Monday"), (3, "Lunch")])
        XCTAssertEqual(find(2, from: before, in: after), .ambiguous)
    }

    func testARowThatWentAgainstTheRestIsNotTrusted() {
        // All have the same name, so only the way they moved shows that the first was used again at the end.
        let names = (1...5).map { ($0, "Untitled") }
        let after = rows([(2, "Untitled"), (3, "Untitled"), (4, "Untitled"), (5, "Untitled"), (1, "Untitled")])
        XCTAssertEqual(find(1, from: rows(names), in: after), .ambiguous)
        XCTAssertEqual(find(3, from: rows(names), in: after), .found(after[1]))
        // Without any names there is nothing but that.
        let boxes = { (order: [Int]) in
            order.enumerated().map { self.element($1, .checkbox, "", y: Double($0) * 20, width: 14) }
        }
        let used = boxes([2, 3, 4, 5, 1])
        XCTAssertEqual(find(1, from: boxes([1, 2, 3, 4, 5]), in: used), .ambiguous)
        XCTAssertEqual(find(3, from: boxes([1, 2, 3, 4, 5]), in: used), .found(used[1]))
    }

    func testAnotherOneWithThatNameIsNotIt() {
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Paul")])
        let after = rows([(7, "Rent"), (8, "Monday"), (9, "Zoo")])
        XCTAssertEqual(find(2, from: before, in: after), .ambiguous)
        // The button that shows up on the row under the mouse.
        let list = rows([(1, "Anna"), (2, "Paul"), (3, "Rent"), (4, "Zoo")])
        let hovering = list + [element(5, .button, "Delete", x: 320, y: 0, width: 40)]
        let elsewhere = list + [element(6, .button, "Delete", x: 320, y: 60, width: 40)]
        XCTAssertEqual(find(5, from: hovering, in: elsewhere), .ambiguous)
    }

    func testWhenAllNumbersAreNewAndNamesRepeatNothingIsCertain() {
        let before = rows([(1, "Monday"), (2, "Monday"), (3, "Monday")])
        XCTAssertEqual(find(2, from: before, in: rows([(7, "Monday"), (8, "Monday"), (9, "Monday")])), .ambiguous)
    }

    /// Two that were swapped, with the neighbours where they were: number and surroundings contradict each other.
    func testANumberThatContradictsTheSurroundingsIsNotTrusted() {
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Paul"), (4, "Rent"), (5, "Monday"), (6, "Zoo")])
        let after = rows([(1, "Anna"), (5, "Monday"), (3, "Paul"), (4, "Rent"), (2, "Monday"), (6, "Zoo")])
        XCTAssertEqual(find(2, from: before, in: after), .ambiguous)
    }

    // MARK: - Used again

    /// The same list, scrolled up by so many rows. Those that go out at the top are used for the ones that come in.
    private func scrolled(_ names: [String], by count: Int) -> (before: [ScreenElement], after: [ScreenElement]) {
        let before = names.enumerated().map { ($0.offset + 1, $0.element) }
        return (rows(before), rows(Array(before.dropFirst(count)) + before.prefix(count)))
    }

    func testSeveralRowsThatWereUsedAgainTogetherAreNotTrusted() throws {
        for (length, count) in [(10, 1), (10, 2), (12, 3), (20, 5)] {
            let (before, after) = scrolled(Array(repeating: "Untitled", count: length), by: count)
            for number in 1...count {
                XCTAssertEqual(find(number, from: before, in: after), .ambiguous, "\(number) of \(length), \(count) used again")
            }
            for number in (count + 1)...length {
                XCTAssertEqual(find(number, from: before, in: after), try found(number, in: after))
            }
        }
        // Four of six went up and two down. Or was it the other way round? With equal names nobody can tell.
        for count in [2, 3, 4] {
            let (before, after) = scrolled(Array(repeating: "Untitled", count: 6), by: count)
            for number in 1...count { XCTAssertEqual(find(number, from: before, in: after), .ambiguous, "\(number), \(count)") }
        }
    }

    /// The next Monday and Tuesday stand beside each other as the last ones did.
    func testRowsUsedAgainTogetherDoNotVouchForEachOther() throws {
        let (before, after) = scrolled(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"], by: 2)
        for number in [1, 2] { XCTAssertEqual(find(number, from: before, in: after), .ambiguous) }
        let (old, new) = scrolled(["Reply", "Open", "Print", "Reply", "Open", "Print"], by: 2)
        for number in [1, 2] { XCTAssertEqual(find(number, from: old, in: new), .ambiguous) }
    }

    func testANameOfItsOwnIsNoProofWhenItsRowWasUsedAgain() throws {
        let (before, after) = scrolled(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"], by: 1)
        XCTAssertEqual(find(1, from: before, in: after), .ambiguous)
        for number in 2...5 { XCTAssertEqual(find(number, from: before, in: after), try found(number, in: after)) }
        // A new mail comes in below two that are pinned, and gets the row that is pushed out at the bottom.
        let mail = rows([(1, "Pinned"), (2, "Bank"), (3, "Anna"), (4, "Paul"), (5, "Rent"), (6, "Amazon")])
        let newer = rows([(1, "Pinned"), (2, "Bank"), (6, "Amazon"), (3, "Anna"), (4, "Paul"), (5, "Rent")])
        XCTAssertEqual(find(6, from: mail, in: newer), .ambiguous)
        for number in 1...5 { XCTAssertEqual(find(number, from: mail, in: newer), try found(number, in: newer)) }
    }

    /// The rows stay where they are, and the page writes the next names into them.
    func testOtherNamesInTheSameRowsNeedMoreThanOneNeighbour() {
        let one = rows([(1, "Anna"), (2, "Monday"), (3, "Paul"), (4, "Monday"), (5, "Rent")])
        let two = rows([(1, "Zoe"), (2, "Monday"), (3, "Anna"), (4, "Monday"), (5, "Paul")])
        XCTAssertEqual(find(2, from: one, in: two), .ambiguous)
        // Here another Monday stands above it now as then.
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Monday"), (4, "Paul"), (5, "Rent")])
        let after = rows([(1, "Zoe"), (2, "Monday"), (3, "Monday"), (4, "Anna"), (5, "Monday")])
        XCTAssertEqual(find(3, from: before, in: after), .ambiguous)
        // What stands still around the list says nothing about the rows.
        let tools = (20...22).map { element($0, .button, "Tool \($0)", x: Double($0 - 20) * 60, y: -200, width: 40) }
        let folders = (30...34).map { element($0, .row, "Folder \($0)", x: -900, y: Double($0 - 30) * 20) }
        XCTAssertEqual(find(3, from: before + tools + folders, in: after + tools + folders), .ambiguous)
    }

    // MARK: - Not held against them

    func testWhatOnlyMadeRoomIsStillTrusted() throws {
        let before = rows((1...6).map { ($0, "Untitled") })
        for place in 1...5 {
            let new = [(9, "Untitled")]
            let entries = (1...6).map { ($0, "Untitled") }
            let after = rows(Array(entries.prefix(place)) + new + entries.dropFirst(place))
            for number in 1...6 {
                XCTAssertEqual(find(number, from: before, in: after), try found(number, in: after), "\(number), new at \(place)")
            }
        }
        // A banner makes room at the top and a picture further down, so the two halves went down by different ways.
        let links = { (first: Double, second: Double) in
            (1...10).map { self.element($0, .link, "", y: Double($0) * 20 + ($0 < 8 ? first : second), width: 90) }
        }
        XCTAssertEqual(find(9, from: links(0, 0), in: links(10, 90)), try found(9, in: links(10, 90)))
    }

    func testAListThatIsSortedAnewKeepsNamesOfTheirOwn() throws {
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Paul"), (4, "Rent"), (5, "Berlin"), (6, "Zoo")])
        let after = rows([(6, "Zoo"), (4, "Rent"), (3, "Paul"), (2, "Monday"), (5, "Berlin"), (1, "Anna")])
        XCTAssertEqual(find(2, from: before, in: after), try found(2, in: after))
    }

    /// A row at the edge of the list is cut, so its middle is not where it was.
    func testARowThatIsCutIsKnownByItsOtherEdge() throws {
        let before = rows([(1, "Anna"), (2, "Monday"), (3, "Monday"), (4, "Paul"), (5, "Rent")])
        let cut = ScreenElement(id: ElementID(1), kind: .row, name: "Anna", frame: CGRect(x: 100, y: 200, width: 300, height: 8))
        let after = [cut] + rows([(9, "Monday"), (3, "Monday"), (4, "Paul"), (5, "Rent")], from: 8)
        XCTAssertEqual(find(2, from: before, in: after), try found(9, in: after))
    }
}
