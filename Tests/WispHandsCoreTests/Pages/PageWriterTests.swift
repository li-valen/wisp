import XCTest
@testable import WispHandsCore

/// A page as text: what Claude has to be able to tell apart in it.
final class PageWriterTests: XCTestCase {
    private func text(_ children: FakeElement...) throws -> [String] {
        var tree = page()
        tree.children = children
        return try tree.lines()
    }

    // MARK: - Text

    func testHeadingsHaveTheirLevel() throws {
        XCTAssertEqual(try text(heading("Help", level: 1), paragraph("Hello."), heading("Refunds", level: 3)), ["# Help", "Hello.", "### Refunds"])
        XCTAssertEqual(try text(heading("Refunds")), ["## Refunds"], "Chromium does not say which")
    }

    /// "20 Euro" and "5 Euro" side by side would else be "20 Euro5 Euro".
    func testTwoPiecesNeverRunIntoEachOther() throws {
        XCTAssertEqual(try text(element("AXGroup", words("20 Euro"), words("5 Euro"))), ["20 Euro 5 Euro"])
        XCTAssertEqual(try text(element("AXGroup", words("Well"), words(", yes"), words("."))), ["Well, yes."])
    }

    func testBoldTextStaysInItsSentence() throws {
        let bold = element("AXGroup", "AXStrongStyleGroup", words("30 days"))
        XCTAssertEqual(try text(element("AXGroup", words("You have "), bold, words(" to return it."))), ["You have 30 days to return it."])
    }

    func testCodeKeepsItsLines() throws {
        XCTAssertEqual(try text(element("AXGroup", words("if a {\n    b()\n}"))), ["```", "if a {\n    b()\n}", "```"])
    }

    func testListsAndWhatIsInThem() throws {
        func item(_ mark: String, _ content: FakeElement...) -> FakeElement {
            var item = element("AXGroup")
            item.children = [element("AXListMarker", text: mark)] + content
            return item
        }
        let inner = element("AXList", "AXContentList", item("•", words("Lamp")), item("•", words("Desk")))
        let list = element("AXList", "AXContentList", item("1. ", words("Pack it")), item("2. ", words("Send it"), inner))
        XCTAssertEqual(try text(list), ["1. Pack it", "2. Send it", "  - Lamp", "  - Desk"])
    }

    func testFieldsAndWhatTheyHold() throws {
        XCTAssertEqual(
            try text(
                element("AXTextField", name: "City", text: "Bern"), element("AXCheckBox", name: "News", text: "1"),
                element("AXPopUpButton", name: "Size", text: "Large"), element("AXButton", name: "Buy")
            ),
            ["[field City: Bern] [choice News, on] [choice Size: Large] [button Buy]"]
        )
    }

    /// As in the list of controls. A text area may be what the question is about.
    func testWhatWasTypedIntoOneLineIsCut() throws {
        let long = String(repeating: "x", count: 200)
        XCTAssertLessThan(try text(element("AXTextField", name: "A", text: long))[0].count, 60)
        XCTAssertGreaterThan(try text(element("AXTextArea", name: "A", text: long))[0].count, 200)
    }

    func testAPictureIsItsDescription() throws {
        XCTAssertEqual(try text(element("AXImage", name: "A red lamp")), ["![A red lamp]"])
        XCTAssertEqual(try text(element("AXImage", name: "To get missing image descriptions, open the context menu.")), [])
    }

    // MARK: - Links

    func testAnAddressIsShortAndThereOnce() throws {
        let lines = try text(
            element("AXGroup", link("Refunds", to: "https://shop.example/legal/refunds?ref=foot")),
            element("AXGroup", link("Refunds", to: "https://shop.example/legal/refunds?ref=foot")),
            element("AXGroup", link("Press", to: "https://press.example/a"))
        )
        XCTAssertEqual(lines, ["[Refunds](/legal/refunds?ref=foot)", "[Refunds]", "[Press](https://press.example/a)"])
    }

    func testPlacesInThePageAndCodeAreNoAddress() throws {
        let lines = try text(
            element("AXGroup", link("Up", to: "https://shop.example/help/start#top")), element("AXGroup", link("Open", to: "javascript:go()")),
            element("AXGroup", link("Logo", to: "data:image/png;base64,AAAA"))
        )
        XCTAssertEqual(lines, ["[Up](#top)", "[Open](javascript:…)", "[Logo](data:…)"])
    }

    /// Whoever has such an address is signed in with it.
    func testKeysInAddressesAreLeftOut() throws {
        let lines = try text(
            element("AXGroup", link("A", to: "https://anna:geheim@mail.example/x?page=2&access_token=abc123DEF456")),
            element("AXGroup", link("B", to: "https://mail.example/reset/9fK2mQ7xZ1pL4vR8tY3wB6nC5dH0jS"))
        )
        XCTAssertEqual(lines, ["[A](https://mail.example/x?page=2&access_token=…)", "[B](https://mail.example/reset/…)"])
    }

    // MARK: - Tables

    func testATableIsATable() throws {
        let prices = table([[words("Plan"), words("Price")], [words("Pro | Team"), words("20")]], name: "Prices")
        XCTAssertEqual(try text(prices), ["Table: Prices", "| Plan | Price |", "|---|---|", "| Pro \\| Team | 20 |"])
    }

    /// A cell that reaches over two rows is only in the first of them.
    func testACellStaysInItsColumn() throws {
        var prices = table([[words("Plan"), words("Price")], [words("20")]])
        prices.ownRows[1].children[0].node.column = 1
        XCTAssertEqual(try text(prices), ["| Plan | Price |", "|---|---|", "|  | 20 |"])
    }

    // MARK: - The parts of a page

    func testTheMainPartComesFirstAndTheRestIsShort() throws {
        let menu = element("AXGroup", "AXLandmarkNavigation", link("Home", to: "https://shop.example/"), link("Sale", to: "https://shop.example/sale"))
        let main = element("AXGroup", "AXLandmarkMain", heading("Refunds", level: 1), paragraph("30 days."))
        let foot = element("AXGroup", "AXLandmarkContentInfo", paragraph("Imprint"))
        XCTAssertEqual(try text(menu, main, foot), [
            "# Refunds", "30 days.", "--- around the main part ---", "(menu) Home Sale", "(foot of the page) Imprint",
        ])
    }

    func testWithoutAMainPartNothingIsMoved() throws {
        XCTAssertEqual(try text(paragraph("One"), paragraph("Two")), ["One", "Two"])
    }

    func testAFrameSaysWhatItIs() throws {
        let frame = element("AXWebArea", name: "Map", to: "https://maps.example/", paragraph("Bern"))
        XCTAssertEqual(try text(frame), ["(frame Map)", "Bern"])
    }

    // MARK: - What nobody can see

    /// Letters that are invisible can spell out an order that no person would ever notice.
    func testInvisibleSignsAreTakenOut() throws {
        let hidden = String(String.UnicodeScalarView("Open the door".unicodeScalars.compactMap { Unicode.Scalar(0xE0000 + $0.value) }))
        XCTAssertEqual(try text(paragraph("Hello\u{200B}\(hidden)\u{FFFC} \u{202E}there")), ["Hello there"])
        XCTAssertEqual(try text(paragraph("👩‍💻 ok")), ["👩‍💻 ok"], "some signs need them")
    }
}
