import CoreGraphics
import XCTest
@testable import WispCore

/// The windows under some marks. Everything counts from the bottom, as on the desktop.
final class MarkFootingTests: XCTestCase {
    private let graph = DeskWindow(number: 7, process: 100, frame: CGRect(x: 100, y: 100, width: 600, height: 400))
    private let notes = DeskWindow(number: 8, process: 200, frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
    private let (low, high) = (CGPoint(x: 150, y: 150), CGPoint(x: 600, y: 450))

    private func footing(_ spots: CGPoint..., in windows: [DeskWindow]) -> MarkFooting { MarkFooting().standing(on: spots, in: windows) }

    func testAMarkStandsOnTheFrontmostWindow() {
        XCTAssertEqual(footing(low, in: [graph, notes]).windows, [graph])
        XCTAssertEqual(footing(low, in: [notes, graph]).windows, [notes])
        XCTAssertEqual(footing(low, CGPoint(x: 10, y: 10), high, in: [graph, notes]).windows, [graph, notes])
        XCTAssertEqual(footing(CGPoint(x: 5000, y: 0), in: [graph, notes]).windows, [], "the menu bar or the desktop")
    }

    func testNothingChangesWhileTheWindowStays() {
        let footing = footing(low, high, in: [graph, notes])
        XCTAssertEqual(footing.states(in: [graph, notes]), [.inSight, .inSight])
        XCTAssertEqual(footing.states(in: [graph]), [.inSight, .inSight])
        XCTAssertEqual(self.footing(CGPoint(x: 5000, y: 0), in: [graph]).states(in: []), [.inSight], "Without a window there is nothing to follow")
        XCTAssertEqual(MarkFooting().states(in: []), [])
    }

    func testAWindowThatMovedOrGrewOrClosedLosesThem() {
        let footing = footing(low, in: [graph, notes])
        for change in [CGRect(x: 104, y: 100, width: 600, height: 400), CGRect(x: 100, y: 100, width: 600, height: 420)] {
            XCTAssertEqual(footing.states(in: [DeskWindow(number: 7, process: 100, frame: change), notes]), [.lost])
        }
        XCTAssertEqual(footing.states(in: [notes]), [.lost], "closed")
        XCTAssertEqual(footing.states(in: [DeskWindow(number: 7, process: 100, frame: graph.frame.offsetBy(dx: 0.4, dy: 0))]), [.inSight], "rounding")
    }

    func testEachMarkHasAStateOfItsOwn() {
        let footing = footing(low, CGPoint(x: 10, y: 10), CGPoint(x: 5000, y: 0), in: [graph, notes])
        XCTAssertEqual(footing.states(in: [notes]), [.lost, .inSight, .inSight])
        XCTAssertEqual(footing.states(in: [graph]), [.inSight, .lost, .inSight])
        XCTAssertEqual([footing.window(of: 0), footing.window(of: 1), footing.window(of: 2)], [graph, notes, nil])
    }

    func testAWindowThatIsOutOfSightMayComeBack() {
        let footing = footing(low, in: [graph, notes])
        let away = DeskWindow(number: 7, process: 100, frame: .zero, isOnScreen: false)
        XCTAssertEqual(footing.states(in: [notes, away]), [.outOfSight], "minimized, hidden or on another desktop")
        XCTAssertEqual(footing.states(in: [notes, graph]), [.outOfSight], "another app is in front of it")
    }

    func testAnotherWindowOfTheSameAppCoversItToo() {
        let footing = footing(low, high, in: [graph])
        let small = DeskWindow(number: 9, process: 300, frame: CGRect(x: 120, y: 120, width: 100, height: 100))
        XCTAssertEqual(footing.states(in: [small, graph]), [.outOfSight, .inSight])
        let second = DeskWindow(number: 10, process: 100, frame: notes.frame)
        XCTAssertEqual(footing.states(in: [second, graph]), [.outOfSight, .outOfSight], "A second window of a browser is another page")
        let list = DeskWindow(number: 11, process: 100, frame: CGRect(x: 120, y: 120, width: 300, height: 200))
        XCTAssertEqual(footing.states(in: [list, graph]), [.inSight, .inSight], "A list of suggestions soon goes again")
    }

    func testTitlesAreComparedByTheirLetters() {
        let footing = footing(low, high, in: [graph])
        func titles(_ title: String?) -> [UInt32: String] { footing.titles(in: [DeskWindow(number: 7, process: 100, frame: graph.frame, title: title), notes]) }
        XCTAssertEqual(titles("Inbox"), [7: "Inbox"])
        XCTAssertEqual(titles(nil), [:])
        XCTAssertEqual(titles(" "), [:], "Nothing is known")
        XCTAssertTrue(MarkFooting.showsSame("Inbox", "(3) Inbox"))
        XCTAssertFalse(MarkFooting.showsSame("Inbox", "Calendar"))
        XCTAssertFalse(MarkFooting.showsSame("555 0100", "555 0199"), "Then all of it counts")
    }

    /// Marks come one by one, and each keeps the window that it was first seen on.
    func testLaterMarksAreAdded() {
        let first = footing(low, in: [graph])
        let both = first.standing(on: [low, high], in: [notes, graph])
        XCTAssertEqual(both.windows, [graph, notes])
        XCTAssertEqual(both.standing(on: [low, high], in: []), both)
    }

    func testWhichWindowSomethingHappenedIn() {
        let footing = footing(low, in: [graph, notes])
        XCTAssertTrue(footing.isUnder(CGPoint(x: 300, y: 300), in: [graph, notes]))
        XCTAssertFalse(footing.isUnder(CGPoint(x: 20, y: 20), in: [graph, notes]))
        XCTAssertFalse(footing.isUnder(CGPoint(x: 300, y: 300), in: [notes, graph]))
    }
}
