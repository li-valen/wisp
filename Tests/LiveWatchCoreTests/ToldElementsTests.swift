import CoreGraphics
@testable import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// What Claude knows of the elements, and what only the reader does.
final class ToldElementsTests: XCTestCase {
    private let told = ToldElements()
    private let noFrames = PresentFrames(FakeFeed(displays: []), clock: VirtualClock())

    private func list(_ entries: [(Int, String)], kind: ElementKind = .row, isCut: Bool = false) -> ElementList {
        ElementList(app: nil, elements: entries.enumerated().map { index, entry in
            ScreenElement(
                id: ElementID(entry.0), kind: kind, name: entry.1,
                frame: CGRect(x: 100, y: 200 + Double(index) * 20, width: 300, height: 20)
            )
        }, isCut: isCut)
    }

    /// Asks about an element whose picture nobody has, so that the list is read again.
    @discardableResult
    private func ask(
        _ number: Int, isLearnt: Bool = true, _ read: @escaping @Sendable () async -> ElementList
    ) async throws -> Bool {
        try await told.stillMeans(ElementID(number), at: .zero, now: noFrames) {
            ToldElements.SecondLook(list: await read(), isLearnt: isLearnt)
        }
    }

    private func assertRenamed(_ number: Int, _ expected: Bool, _ message: String = "", line: UInt = #line) async {
        let isRenamed = await told.wasRenamed(ElementID(number))
        XCTAssertEqual(isRenamed, expected, message, line: line)
    }

    /// A look of its own that ends after Claude got a new list is the older one.
    func testAnOldLookDoesNotOverruleANewList() async throws {
        let of = { (name: String) in self.list([(1, "Monday"), (2, "Monday"), (3, name)]) }
        await told.note(of("Anna"))
        try await ask(1) { [told] in
            await told.note(of("Berlin"))
            return of("Anna")
        }
        await assertRenamed(3, false)
        try await ask(1) { of("Anna") }
        await assertRenamed(3, true)
    }

    /// A head start reads lists that Claude may never get, also for the next question while this one still acts.
    func testOnlyAListThatClaudeGotCounts() async throws {
        let of = { (name: String) in self.list([(1, name), (2, "Monday"), (3, "Monday")]) }
        await told.note(of("Anna"))
        await told.keep(of("Berlin"), looks: [], isNew: false)
        try await ask(2) { of("Berlin") }
        await assertRenamed(1, true, "Claude still thinks it is Anna")
        await told.note(of("Berlin"))
        try await ask(2) { of("Berlin") }
        await assertRenamed(1, false)
        // In a new task the numbers start again.
        let next = list([(2, "Rent"), (3, "Monday"), (4, "Monday")])
        await told.keep(next, looks: [], isNew: true)
        await told.note(next)
        try await ask(3) { self.list([(1, "Zoo"), (2, "Rent"), (3, "Monday"), (4, "Monday")]) }
        await assertRenamed(1, false, "number 1 belonged to the last task")
    }

    /// The first second look shows that number 1 is Berlin now. The next one meets a busy app and sees nothing.
    func testAnEmptyLookUnlearnsNothing() async throws {
        await told.note(list([(1, "Anna"), (2, "Monday"), (3, "Monday")]))
        try await ask(2) { self.list([(1, "Berlin"), (2, "Monday"), (3, "Monday")]) }
        try await ask(3) { self.list([], isCut: true) }
        await assertRenamed(1, true)
        try await ask(3) { self.list([(3, "Monday")], isCut: true) }
        await assertRenamed(1, true)
    }

    /// The reader knows one "Delete" from the next by the text beside it, and a second look has taught it another text.
    func testAButtonWithANamesakeIsNotBelievedOnceTheReaderHasLearntMore() async throws {
        let buttons = list([(1, "Open"), (2, "Open"), (3, "Delete"), (4, "Delete")], kind: .button)
        await told.note(buttons)
        let first = try await ask(1) { buttons }
        XCTAssertTrue(first)
        let again = try await ask(1) { buttons }
        XCTAssertTrue(again, "that one was compared with Claude's list when the reader learnt it")
        let other = try await ask(4) { buttons }
        XCTAssertFalse(other)
        await told.note(buttons)
        let told = try await ask(4) { buttons }
        XCTAssertTrue(told, "Claude has the list that the reader goes by")
    }

    func testAReaderThatOnlyPeeksHasLearntNothing() async throws {
        let buttons = list([(1, "Open"), (2, "Open"), (3, "Delete"), (4, "Delete")], kind: .button)
        await told.note(buttons)
        for number in [1, 4, 3] {
            let isSame = try await ask(number, isLearnt: false) { buttons }
            XCTAssertTrue(isSame)
        }
        try await ask(1, isLearnt: false) { self.list([(1, "Open"), (2, "Open"), (3, "Rename")], kind: .button) }
        await assertRenamed(3, false, "the reader itself notices that")
    }

    func testAnElementThatIsMissingFromAWholeListIsGone() async throws {
        await told.note(list([(1, "Monday"), (2, "Monday")]))
        let whole = try await ask(2) { self.list([(1, "Monday")]) }
        XCTAssertFalse(whole)
        let cut = try await ask(2) { self.list([(1, "Monday")], isCut: true) }
        XCTAssertTrue(cut)
    }

    // MARK: - Names

    func testOnlyCountsAndTimesMayChange() {
        let same: [(ElementKind, String, String)] = [
            (.button, "Save (3)", "Save (4)"), (.button, "Save (3)", "Save"), (.tab, "Inbox 12", "Inbox 1,013"),
            (.button, "Timer 4:59", "Timer 4:58"), (.item, "Undo [2]", "Undo [3]"), (.tab, "Chat (9+)", "Chat (10+)"),
            (.row, "Invoice 1041", "Invoice 1041"),
        ]
        for (kind, one, other) in same { XCTAssertTrue(ControlName.isSame(one, other, kind: kind), "\(one), \(other)") }
        let different: [(ElementKind, String, String)] = [
            (.row, "Invoice 1041", "Invoice 1042"), (.cell, "12:30", "13:30"), (.link, "Room (3)", "Room (4)"),
            (.button, "2", "3"), (.button, "Save (3)", "Delete (3)"), (.button, "5 seats left", "4 seats left"),
        ]
        for (kind, one, other) in different { XCTAssertFalse(ControlName.isSame(one, other, kind: kind), "\(one), \(other)") }
    }

    /// The list says only the row, and the reader finds what stands in it.
    func testWhatIsInARowIsTheRow() async {
        await told.note(list([(1, "Invoice 1041 PDF")]))
        let place = CGPoint(x: 150, y: 210)
        for (kind, name, expected) in [
            (ElementKind.cell, "Invoice 1041", false), (.field, "PDF", false), (.cell, "Invoice 1042", true),
            (.button, "PDF", true), (.row, "Invoice 1042 PDF", true),
        ] {
            let isReplaced = await told.isReplaced(at: place, by: ActionContext(kind: kind, name: name))
            XCTAssertEqual(isReplaced, expected, name)
        }
    }
}
