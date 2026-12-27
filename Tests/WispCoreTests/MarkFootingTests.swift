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
        XCTAssertEqual(footing.state(in: [graph, notes]), .inSight)
        XCTAssertEqual(footing.state(in: [graph]), .inSight)
        XCTAssertEqual(MarkFooting().state(in: []), .inSight, "Without a window there is nothing to follow")
    }

    func testAWindowThatMovedOrGrewOrClosedLosesThem() {
        let footing = footing(low, in: [graph, notes])
        for change in [CGRect(x: 104, y: 100, width: 600, height: 400), CGRect(x: 100, y: 100, width: 600, height: 420)] {
            XCTAssertEqual(footing.state(in: [DeskWindow(number: 7, process: 100, frame: change), notes]), .lost)
        }
        XCTAssertEqual(footing.state(in: [notes]), .lost, "closed")
        XCTAssertEqual(footing.state(in: [DeskWindow(number: 7, process: 100, frame: graph.frame.offsetBy(dx: 0.4, dy: 0))]), .inSight, "rounding")
    }

    func testAWindowThatIsOutOfSightMayComeBack() {
        let footing = footing(low, in: [graph, notes])
        let away = DeskWindow(number: 7, process: 100, frame: .zero, isOnScreen: false)
        XCTAssertEqual(footing.state(in: [notes, away]), .outOfSight, "minimized, hidden or on another desktop")
        XCTAssertEqual(footing.state(in: [notes, graph]), .outOfSight, "another app is in front of it")
    }

    func testAPieceThatIsCoveredHidesNothing() {
        let footing = footing(low, high, in: [graph])
        let small = DeskWindow(number: 9, process: 300, frame: CGRect(x: 120, y: 120, width: 100, height: 100))
        XCTAssertEqual(footing.state(in: [small, graph]), .inSight)
        let own = DeskWindow(number: 10, process: 100, frame: notes.frame)
        XCTAssertEqual(footing.state(in: [own, graph]), .inSight, "a menu or panel of the app itself")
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
