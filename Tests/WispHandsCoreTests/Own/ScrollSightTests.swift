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
        XCTAssertEqual(found?.positions, [0.7, 0.2])
        XCTAssertEqual(found?.height, 500, "The page is the large one")
        XCTAssertEqual(found?.canTell, true)
    }

    func testWithoutAnythingThatScrollsNothingIsKnown() async throws {
        let found = await sight(at: tree.add("AXButton", "Send", in: tree.window()))
        XCTAssertEqual(found?.canScroll, false)
        XCTAssertEqual(found?.isStill, true)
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
        XCTAssertEqual(found?.isStill, false, "It may well have an area further up")
        XCTAssertLessThan(slow.calls, 6)
    }

    func testAnAppThatDoesNotAnswerIsNoTrouble() async throws {
        let node = tree.add("AXGroup", in: tree.window()) { $0.error = .busy }
        let found = await sight(at: node)
        XCTAssertNil(found)
    }

    func testTheMiddleIsThatOfWhatCanBeSeen() {
        func middle(_ frame: CGRect?) -> CGPoint? { FrontApp(name: "Notes", bundleID: "", window: "", frame: frame).middle(on: [FakeTree.screen]) }
        XCTAssertEqual(middle(CGRect(x: 100, y: 100, width: 400, height: 200)), CGPoint(x: 300, y: 200))
        XCTAssertEqual(middle(CGRect(x: 1400, y: 100, width: 400, height: 200)), CGPoint(x: 1500, y: 200), "Half of it hangs over the edge")
        XCTAssertNil(middle(nil))
    }

    // MARK: - Nothing moved

    /// With the same thing under the pointer both times.
    private func stuck(_ before: [Double], _ after: [Double], _ direction: ScrollDirection = .down, isInPage: Bool = false, isWhole: Bool = true) -> ScrollSight.Stuck? {
        ScrollSight(positions: after, height: nil, isInPage: isInPage, isWhole: isWhole, spot: 1)
            .stuck(going: direction, since: ScrollSight(positions: before, height: nil, isInPage: isInPage, isWhole: true, spot: 1))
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

    /// Something that takes the wheel for itself, such as a map, has no scroll bar that anybody could read.
    func testInAPageOnlyTheEndIsCertain() {
        XCTAssertNil(stuck([0.3], [0.3], isInPage: true))
        XCTAssertEqual(stuck([1], [1], isInPage: true), .atEnd)
    }

    /// The page is at its top and stays there. The list at its side scrolls by itself, and names no scroll bar.
    func testAPartOfAPageThatHasMovedIsNoEnd() async throws {
        let page = tree.add("AXWebArea", at: CGRect(x: 0, y: 50, width: 800, height: 500), in: area(0, in: tree.window()))
        let list = tree.add("AXGroup", at: CGRect(x: 0, y: 50, width: 200, height: 500), in: page)
        let links = [280, 320, 360].map { tree.add("AXLink", at: CGRect(x: 10, y: $0, width: 100, height: 20), in: list) }
        /// Looks, scrolls the list, and looks again at what is under the pointer then.
        func stuck(from first: TreeNode, by points: Double, to second: TreeNode) async throws -> ScrollSight.Stuck? {
            let before = await sight(at: first, going: .up)
            for link in links { tree.change(link) { $0.frame?.origin.y += points } }
            let after = await sight(at: second, going: .up)
            return try XCTUnwrap(after).stuck(going: .up, since: XCTUnwrap(before))
        }
        let moved = try await stuck(from: links[0], by: 500, to: links[0])
        XCTAssertNil(moved)
        let other = try await stuck(from: links[0], by: 0, to: links[1])
        XCTAssertNil(other)
        let between = try await stuck(from: list, by: 40, to: list)
        XCTAssertNil(between, "The pointer is on the list, which stays where it is")
        let still = try await stuck(from: links[0], by: 0, to: links[0])
        XCTAssertEqual(still, .atEnd)
        let stillBetween = try await stuck(from: list, by: 0, to: list)
        XCTAssertEqual(stillBetween, .atEnd)
    }

    /// The bar of the area around it says nothing about the inner one.
    func testAnAreaThatNamesNoScrollBarMayHaveMoved() async throws {
        let text = tree.add("AXStaticText", in: area(nil, height: 200, in: area(0.4, in: tree.window())))
        let (before, after) = (await sight(at: text), await sight(at: text))
        XCTAssertEqual(before?.canTell, false)
        XCTAssertEqual(before?.canScroll, true)
        XCTAssertNil(try XCTUnwrap(after).stuck(going: .down, since: XCTUnwrap(before)))
    }

    func testWhenInDoubtNothingIsClaimed() {
        XCTAssertNil(stuck([], []))
        XCTAssertNil(stuck([1], [1], isWhole: false))
        XCTAssertNil(stuck([1], [1, 1]), "Something else lies there now")
    }
}
