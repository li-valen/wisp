import CoreGraphics
import XCTest
@testable import WispHandsCore

/// Whether something has scrolled, from the scroll bars around the place. An app that says nothing about it is never accused.
final class ScrollSightTests: XCTestCase {
    private let tree = FakeTree()
    private let middle = CGPoint(x: 400, y: 300)

    private func sight(at node: TreeNode?, going direction: ScrollDirection = .down, limit: Duration = .seconds(1)) async -> ScrollSight? {
        let reader = ElementReader(desktop: TreeDesktop(top: node), now: { [tree] in tree.now })
        return await reader.scrollSight(at: middle, going: direction, within: limit)
    }

    private func area(_ position: Double?, height: Double = 500, in parent: TreeNode?) -> TreeNode {
        tree.add("AXScrollArea", at: CGRect(x: 0, y: 50, width: 800, height: height), in: parent) { $0.value = position.map { "\($0)" } }
    }

    func testItReadsEveryScrollBarAroundThePlace() async throws {
        let outer = area(0.2, in: tree.window()), inner = area(0.7, height: 90, in: outer)
        let found = await sight(at: tree.add("AXStaticText", in: inner))
        XCTAssertEqual(found, ScrollSight(positions: [0.7, 0.2], height: 500, isInPage: false, isWhole: true, hasArea: true), "The page is the large one")
    }

    func testWithoutAnythingThatScrollsNothingIsKnown() async throws {
        let found = await sight(at: tree.add("AXButton", "Send", in: tree.window()))
        XCTAssertEqual(found?.canScroll, false)
        XCTAssertNil(found?.stuck(going: .down, since: found!))
        let nothing = await sight(at: nil)
        XCTAssertEqual(nothing?.canScroll, false)
    }

    /// As in Chrome, whose page is all that a place names before somebody has asked for more.
    func testAnAreaWithoutScrollBarsScrollsAllTheSame() async throws {
        let found = await sight(at: area(nil, height: 700, in: tree.window()))
        XCTAssertEqual(found?.canScroll, true)
        XCTAssertEqual(found?.canTell, false)
        XCTAssertEqual(found?.height, 700)
    }

    func testAnAppThatIsSlowIsNotWaitedFor() async throws {
        let slow = FakeTree(callTime: .milliseconds(10))
        var node = slow.window()
        for _ in 0 ..< 20 { node = slow.add("AXGroup", in: node) }
        let reader = ElementReader(desktop: TreeDesktop(top: node), now: { slow.now })
        let found = await reader.scrollSight(at: middle, going: .down, within: .milliseconds(20))
        XCTAssertEqual(found?.isWhole, false)
        XCTAssertLessThan(slow.calls, 6)
    }

    func testAnAppThatDoesNotAnswerIsNoTrouble() async throws {
        let node = tree.add("AXGroup", in: tree.window()) { $0.error = .busy }
        let found = await sight(at: node)
        XCTAssertNil(found)
    }

    // MARK: - Nothing moved

    private func stuck(_ before: [Double], _ after: [Double], _ direction: ScrollDirection = .down, isInPage: Bool = false, isWhole: Bool = true) -> ScrollSight.Stuck? {
        ScrollSight(positions: after, height: nil, isInPage: isInPage, isWhole: isWhole)
            .stuck(going: direction, since: ScrollSight(positions: before, height: nil, isInPage: isInPage, isWhole: true))
    }

    func testTheEndIsToldFromSomethingThatMoved() {
        XCTAssertEqual(stuck([1], [1]), .atEnd)
        XCTAssertEqual(stuck([0], [0], .up), .atEnd)
        XCTAssertEqual(stuck([0], [0]), .notMoving)
        XCTAssertNil(stuck([0.98], [1]))
        XCTAssertNil(stuck([0], [0.001]))
        // The inner one is at its end, and the page around it went on.
        XCTAssertNil(stuck([1, 0.3], [1, 0.4]))
        XCTAssertEqual(stuck([1, 1], [1, 1]), .atEnd)
    }

    /// A part of a page that scrolls by itself has no scroll bar that anybody could read. It may well have moved.
    func testInAPageOnlyTheEndIsCertain() {
        XCTAssertNil(stuck([0.3], [0.3], isInPage: true))
        XCTAssertEqual(stuck([1], [1], isInPage: true), .atEnd)
    }

    func testWhenInDoubtNothingIsClaimed() {
        XCTAssertNil(stuck([], []))
        XCTAssertNil(stuck([1], [1], isWhole: false))
        XCTAssertNil(stuck([1], [1, 1]), "Something else lies there now")
    }
}
