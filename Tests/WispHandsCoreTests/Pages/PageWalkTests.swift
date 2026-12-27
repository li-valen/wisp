import XCTest
@testable import WispHandsCore

/// How the tree of a page is read: once, in its order, not deeper than needed, and never for longer than it may take.
final class PageWalkTests: XCTestCase {
    func testReadsInTheOrderOfThePage() throws {
        let tree = try page(heading("One"), paragraph("Two"), element("AXGroup", paragraph("Three"))).walked()
        XCTAssertEqual(tree.texts, ["One", "Two", "Three"])
    }

    /// The children of a table have every cell by row and once more by column.
    func testEveryCellOfATableIsReadOnce() throws {
        let tree = try page(table([[words("a"), words("b")], [words("c"), words("d")]])).walked()
        XCTAssertEqual(tree.texts, ["a", "b", "c", "d"])
    }

    /// Each of them costs a trip to the browser, and a page has thousands.
    func testDoesNotGoBelowWhatIsKnownAlready() throws {
        let log = CallLog()
        var field = element("AXTextField", name: "City", text: "Bern")
        field.children = [words("Bern")]
        _ = try page(link("Refunds", to: "/refunds"), field).logging(to: log).walked()
        XCTAssertEqual(log.all, ["AXWebArea", "AXLink", "AXTextField"])
    }

    /// A card that is one large link holds a headline and a price.
    func testALinkAroundSeveralThingsIsReadToItsEnd() throws {
        var card = element("AXLink", name: "Lamp 20 Euro", to: "/lamp")
        card.children = [heading("Lamp"), paragraph("20 Euro")]
        XCTAssertEqual(try page(card).walked().texts, ["Lamp", "20 Euro"])
    }

    func testAPasswordIsNeverKept() throws {
        let secret = element("AXTextField", "AXSecureTextField", name: "Password", text: "•••••••••••••")
        let field = try XCTUnwrap(page(secret).walked().children.first)
        XCTAssertEqual(field.text, "")
        XCTAssertFalse(try page(secret).lines().joined().contains("•"), "it would give away how long it is")
    }

    func testStopsWhenTheTimeIsOverAndSaysSo() throws {
        var left = 3
        var walk = PageWalk {
            left -= 1
            return left < 0
        }
        let tree = try walk.read(page(paragraph("One"), paragraph("Two"), paragraph("Three")))
        XCTAssertTrue(walk.isCut)
        XCTAssertEqual(tree.texts, ["One"])
    }

    /// A page changes while it is read.
    func testWhatHasGoneIsLeftOut() throws {
        var gone = paragraph("Old")
        gone.error = .gone
        var walk = PageWalk { false }
        XCTAssertEqual(try walk.read(page(paragraph("One"), gone, paragraph("Three"))).texts, ["One", "Three"])
        XCTAssertFalse(walk.isCut)
    }

    /// Every question to an app that hangs takes a quarter of a second.
    func testABrowserThatDoesNotAnswerIsLeftInPeace() throws {
        let log = CallLog()
        var busy = paragraph("Never")
        busy.error = .busy
        var tree = page()
        tree.children = Array(repeating: busy, count: 50)
        var walk = PageWalk { false }
        _ = try walk.read(tree.logging(to: log))
        XCTAssertTrue(walk.isCut)
        XCTAssertLessThan(log.all.count, 6)
    }

    func testWithoutThePermissionItFails() {
        var refused = page()
        refused.error = .notAllowed
        XCTAssertThrowsError(try refused.walked()) { XCTAssertEqual($0 as? AccessError, .notAllowed) }
    }

    func testAPageThatIsNestedWithoutEndIsCut() throws {
        var tree = paragraph("Deep")
        for _ in 0..<1_000 {
            var outer = element("AXGroup")
            outer.children = [tree]
            tree = outer
        }
        var walk = PageWalk { false }
        _ = try walk.read(page(tree))
        XCTAssertTrue(walk.isCut)
    }
}

private extension PageNode {
    var texts: [String] { (role == "AXStaticText" ? [text] : []) + children.flatMap(\.texts) }
}
