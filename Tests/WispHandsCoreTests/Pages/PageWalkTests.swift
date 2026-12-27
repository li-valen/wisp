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

    // MARK: - Merged cells

    /// "Europe" reaches over two rows, and a cell of "Asia" over two columns. As Chrome 159 tells it: each row is counted from 0, and the
    /// headers that it names are wrong as well, but the places are right.
    private func prices(knowsPlaces: Bool = true) -> FakeElement {
        let columns = [51.0, 105, 147, 211]
        let rows: [[(String, Int)]] = [
            [("Region", 0), ("Plan", 1), ("Monthly", 2), ("Yearly", 3)], [("Europe", 0), ("Basic", 1), ("10", 2), ("100", 3)],
            [("Pro", 1), ("20", 2), ("200", 3)], [("Asia", 0), ("on request", 1), ("300", 3)], [("Africa", 0), ("Basic", 1), ("5", 2)],
        ]
        var tree = table(rows.map { $0.map { words($0.0) } })
        for (row, cells) in rows.enumerated() {
            for (cell, place) in cells.enumerated() where knowsPlaces { tree.ownRows[row].children[cell].x = columns[place.1] }
        }
        return tree
    }

    func testMergedCellsStayUnderTheirHeader() throws {
        XCTAssertEqual(try page(prices()).lines(), [
            "| Region | Plan | Monthly | Yearly |", "|---|---|---|---|", "| Europe | Basic | 10 | 100 |", "|  | Pro | 20 | 200 |",
            "| Asia | on request |  | 300 |", "| Africa | Basic | 5 |",
        ])
    }

    func testIfNobodyCanTellItSaysSo() throws {
        XCTAssertEqual(try page(prices(knowsPlaces: false)).lines().first, "(Some of its cells are merged, so columns may be shifted.)")
    }

    /// Each place is a trip of its own, and a table can have thousands of cells.
    func testATableWithoutMergedCellsIsNotAskedForPlaces() throws {
        let log = CallLog()
        _ = try page(table([[words("a"), words("b")], [words("c"), words("d")]])).logging(to: log).walked()
        XCTAssertEqual(log.all.filter { $0 == "place" }, [])
    }

    // MARK: - Nested deeply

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
