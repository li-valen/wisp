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

    // MARK: - What Claude was told

    /// A look of its own that ends after Claude got a new list is the older one.
    func testAnOldLookDoesNotOverruleANewList() async throws {
        let told = ToldElements()
        let list = { (name: String) in
            ElementList(app: nil, elements: self.rows([(1, "Monday"), (2, "Monday"), (3, name)]))
        }
        await told.note(list("Anna"))
        let (old, new) = (list("Anna"), list("Berlin"))
        _ = try await told.stillMeans(ElementID(1), at: .zero, frames: NoFrames()) {
            await told.note(new)
            return old
        }
        let wasRenamed = await told.wasRenamed(ElementID(3))
        XCTAssertFalse(wasRenamed)
        _ = try await told.stillMeans(ElementID(1), at: .zero, frames: NoFrames()) { old }
        let isRenamed = await told.wasRenamed(ElementID(3))
        XCTAssertTrue(isRenamed)
    }

    /// A head start reads lists that Claude may never get, also for the next question while this one still acts.
    func testOnlyAListThatClaudeGotCounts() async throws {
        let told = ToldElements()
        let list = { (name: String) in ElementList(app: nil, elements: self.rows([(1, name), (2, "Monday"), (3, "Monday")])) }
        let see = { (list: ElementList) in
            _ = try await told.stillMeans(ElementID(2), at: .zero, frames: NoFrames()) { list }
        }
        await told.note(list("Anna"))
        await told.keep(list("Berlin"), looks: [], isNew: false)
        try await see(list("Berlin"))
        let before = await told.wasRenamed(ElementID(1))
        XCTAssertTrue(before, "Claude still thinks it is Anna")
        await told.note(list("Berlin"))
        try await see(list("Berlin"))
        let after = await told.wasRenamed(ElementID(1))
        XCTAssertFalse(after)
        // In a new task the numbers start again.
        let next = ElementList(app: nil, elements: rows([(2, "Rent"), (3, "Monday"), (4, "Monday")]))
        await told.keep(next, looks: [], isNew: true)
        await told.note(next)
        _ = try await told.stillMeans(ElementID(3), at: .zero, frames: NoFrames()) { self.list(of: "Zoo") }
        let old = await told.wasRenamed(ElementID(1))
        XCTAssertFalse(old, "number 1 belonged to the last task")
    }

    private func list(of name: String) -> ElementList {
        ElementList(app: nil, elements: rows([(1, name), (2, "Rent"), (3, "Monday"), (4, "Monday")]))
    }
}

private struct NoFrames: LiveFrames {
    var displays: [LiveDisplay] { [] }
    func newest(of display: CGDirectDisplayID) -> LiveFrame? { nil }
    func frame(of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant) async throws -> LiveFrame {
        throw LiveFeedError.off
    }
    func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame> { AsyncStream { $0.finish() } }
}
