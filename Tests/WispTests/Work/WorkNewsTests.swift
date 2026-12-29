import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// What the slip says about a task, and what it never says.
final class WorkNewsTests: XCTestCase {
    private func aim(_ kind: ElementKind? = nil, _ name: String = "", app: String? = "Calendar") -> Aim {
        let front = app.map { WispHandsCore.FrontApp(name: $0, bundleID: "a.b", window: "Letter to Ann") }
        return Aim(label: name, context: ActionContext(app: front, kind: kind, name: name))
    }

    private func line(_ command: HandCommand, _ aim: Aim) -> String { WorkNews().approaching(command, aim).line }
    private let spot = HandTarget.element(ElementID(1))

    func testItSaysWhatIsDoneAndWhere() {
        XCTAssertEqual(WorkNews().line, "Working")
        for (command, aim, words) in [
            (.click(spot), aim(.button, "Add"), "Clicking Add"),
            (.click(spot), aim(.item, "Export"), "Choosing Export"),
            (.click(spot), aim(), "Clicking in Calendar"),
            (.type(text: "Dinner"), aim(.field, "Title"), "Typing into Calendar"),
            (.type(text: "Germany", into: spot), aim(.popup, "Country"), "Choosing in Calendar"),
            (.menu(["File", "Export To…"]), aim(), "Choosing Export To"),
            (.scroll(.down), aim(), "Scrolling in Calendar"),
            (.drag(from: spot, to: spot), aim(), "Dragging in Calendar"),
            (.wait(), aim(app: nil), "Waiting a moment"),
            (.focus(app: "Notes"), aim(), "Going to Notes"),
            (.click(spot), aim(app: nil), "Clicking"),
        ] as [(HandCommand, Aim, String)] { XCTAssertEqual(line(command, aim), words) }
        XCTAssertEqual(line(.done("It is there."), aim()), "Working", "no step")
    }

    func testWhatIsOpenedIsAnAppASiteOrAFolder() {
        for (name, words) in [
            ("Notes", "Notes"), ("https://www.youtube.com/results?search_query=my+rash", "youtube.com"), ("example.com/a", "example.com"),
            ("~/Work/Taxes", "Taxes"), ("mailto:ann@example.com?body=hi", "a mail"), ("Downloads", "Downloads"),
        ] { XCTAssertEqual(line(.open(name), aim()), "Opening \(words)") }
    }

    /// A person beside them can read it.
    func testNothingThatWasTypedNorWhatIsInAWindowStandsThere() throws {
        let typed = TypedText().adding("Dinner with Sam")
        XCTAssertEqual(WorkNews().approaching(.click(spot), aim(.button, "Dinner with Sam"), hiding: typed).line, "Clicking in Calendar")
        XCTAssertEqual(WorkNews().approaching(.menu(["Move to", "Dinner with Sam"]), aim(), hiding: typed).line, "Choosing in Calendar")
        for kind in [ElementKind.row, .cell, .link, .field, .area, .search] { XCTAssertEqual(line(.click(spot), aim(kind, "Biopsy")), "Clicking in Calendar") }
        XCTAssertEqual(line(.click(spot), aim(.button, "Dinner with Sam, 7 PM to 9 PM, Thursday")), "Clicking in Calendar", "that is no name")
        XCTAssertEqual(line(.click(spot), aim(.button, "PIN 4821")), "Clicking in Calendar")
        let key = try XCTUnwrap(KeyChord(parsing: "x"))
        XCTAssertEqual(line(.key(key), aim()), "Pressing keys in Calendar", "a letter is typed text, too")
    }

    func testTheLastStepsAreKeptWithWhatCameOfThem() {
        var news = WorkNews().beginning(.open("Calendar"), aim(app: "Mail")).ending(hasWorked: true)
        news = news.beginning(.click(spot), aim(.button, "Add"))
        XCTAssertEqual(news.steps, [.init(words: "Opening Calendar", state: .done), .init(words: "Clicking Add", state: .underWay)])
        XCTAssertEqual(news.postponing().steps.count, 1, "it is tried again")
        news = news.ending(hasWorked: false)
        XCTAssertEqual(news.steps.last?.state, .failed)
        XCTAssertEqual(news.ending(hasWorked: true), news, "nothing is under way")
        for _ in 1...3 { news = news.beginning(.type(text: "Dinner"), aim()).ending(hasWorked: true) }
        XCTAssertEqual(news.steps.map(\.words), ["Opening Calendar", "Clicking Add", "Typing into Calendar"], "one text of three lines")
        for name in ["A", "B", "C", "D"] { news = news.beginning(.click(spot), aim(.button, name)).ending(hasWorked: true) }
        XCTAssertEqual(news.steps.map(\.words), ["Typing into Calendar", "Clicking A", "Clicking B", "Clicking C", "Clicking D"])
    }

    func testBetweenStepsItLooksAndWhileItWaitsItSaysSo() {
        let news = WorkNews().beginning(.click(spot), aim(.button, "Add")).ending(hasWorked: true)
        XCTAssertEqual(news.looking(at: "Calendar", isReading: false).line, "Looking at Calendar")
        XCTAssertEqual(news.looking(at: "Safari", isReading: true).line, "Reading the page")
        XCTAssertEqual(news.looking(at: nil, isReading: false).line, "Looking")
        XCTAssertEqual(news.waiting(true).line, "Waiting for you")
        XCTAssertEqual(news.waiting(true).waiting(false).line, "Clicking Add")
    }

    // MARK: - The end

    private func trace(_ end: TaskTrace.End, hasDone: Bool = true) -> TaskTrace {
        let begun = TaskTrace().beginning(.click(spot), at: aim(.button, "Add"))
        return (hasDone ? begun.ending(hasWorked: true) : begun.ending(hasWorked: false)).ended(end)
    }

    func testItOnlySaysDoneIfTheHandsDidSomething() {
        let news = WorkNews().beginning(.click(spot), aim(.button, "Add"))
        XCTAssertEqual(news.end(of: trace(.finished), by: .done("Your dates are in.")), .init(words: "Done in Calendar", isDone: true))
        XCTAssertNil(news.end(of: trace(.finished, hasDone: false), by: .done("Your dates are in.")))
        XCTAssertNil(news.end(of: trace(.finished), by: .answered), "Claude asks something, or answers")
        XCTAssertEqual(news.end(of: trace(.nothingDone, hasDone: false), by: .done("")), .init(words: "Nothing was changed"))
    }

    func testAnythingElseIsNoSuccess() {
        let news = WorkNews().beginning(.click(spot), aim(.button, "Add"))
        for end in [TaskTrace.End.gaveUp(.time), .broke, .stopped(.unanswered)] {
            XCTAssertEqual(news.end(of: trace(end), by: nil), .init(words: "Only part of it is done"))
            XCTAssertEqual(news.end(of: trace(end, hasDone: false), by: nil), .init(words: "Not done"))
        }
        for end in [TaskTrace.End.stopped(.escape), .stopped(.app), .stopped(.declined)] { XCTAssertNil(news.end(of: trace(end), by: nil), "they know it") }
    }
}
