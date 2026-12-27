import XCTest
@testable import WispHandsCore

/// How much of a page goes along, and how the part that is looked for is found in the rest.
final class PageTextTests: XCTestCase {
    private func shop(_ paragraphs: Int, links: Bool = false) throws -> PageNode {
        var tree = page(heading("Start", level: 1))
        for number in 0..<paragraphs {
            tree.children += [
                heading("Part \(number)"),
                links ? element("AXGroup", link("Link \(number)", to: "https://other.example/a/long/way/to/page/\(number)"))
                    : paragraph("This is what part \(number) says about the lamp and the desk."),
            ]
        }
        tree.children += [
            heading("Returns"), paragraph("You have 30 days."), paragraph("The refund policy covers lamps."), paragraph("Write to us."),
            heading("Contact"), paragraph("Call us."),
        ]
        return try tree.walked()
    }

    // MARK: - All of it

    func testAPageThatFitsIsThereWhole() throws {
        let text = PageText.whole(of: try shop(3), limit: 10_000)
        XCTAssertTrue(text.text.hasPrefix("# Start\n## Part 0\n"))
        XCTAssertTrue(text.text.hasSuffix("Call us."))
        XCTAssertNil(text.note)
    }

    func testTheAddressesGoFirst() throws {
        let page = try shop(40, links: true)
        let text = PageText.whole(of: page, limit: 2_000)
        XCTAssertFalse(text.text.contains("https://"))
        XCTAssertTrue(text.text.hasSuffix("Call us."), "all of the words are there")
        XCTAssertTrue(try XCTUnwrap(text.note).contains("addresses"))
    }

    func testWhatIsCutIsNamedByItsHeadings() throws {
        let text = PageText.whole(of: try shop(200), limit: 3_000)
        XCTAssertLessThan(text.text.count, 3_000 + PageText.headingsLimit + 200)
        XCTAssertTrue(text.text.contains("## Part 0\n"))
        XCTAssertTrue(text.text.contains("Part 60"))
        XCTAssertFalse(text.text.contains("what part 60 says"))
        let note = try XCTUnwrap(text.note)
        XCTAssertTrue(note.contains("read page \""), "how to get at the rest")
    }

    /// One paragraph without an end must not leave nothing.
    func testAVeryLongLineIsCutInTheMiddle() throws {
        let tree = try page(paragraph(String(repeating: "word ", count: 5_000))).walked()
        let text = PageText.whole(of: tree, limit: 1_000)
        XCTAssertGreaterThan(text.text.count, 800)
        XCTAssertNotNil(text.note)
    }

    // MARK: - The parts about something

    func testFindsAPartFarDownWithWhatIsAroundIt() throws {
        let found = PageText.passages(about: "refund policy", in: try shop(500))
        XCTAssertTrue(found.text.contains("## Returns\nYou have 30 days.\nThe refund policy covers lamps.\nWrite to us."), found.text)
        XCTAssertLessThan(found.text.count, 400)
        XCTAssertTrue(try XCTUnwrap(found.note).contains("only the parts"))
    }

    func testCapitalsAndAccentsDoNotMatter() throws {
        let tree = try page(paragraph("Das Café öffnet um 9.")).walked()
        XCTAssertTrue(PageText.passages(about: "CAFE", in: tree).text.contains("Café"))
    }

    func testAHeadingBringsItsWholePart() throws {
        let found = PageText.passages(about: "returns", in: try shop(5))
        XCTAssertEqual(found.text, "## Returns\nYou have 30 days.\nThe refund policy covers lamps.\nWrite to us.")
    }

    /// It used to be cut after a few lines without a word, and Claude would have taken half of a table for all of it.
    func testThePartIsThereToItsEndWithWhatIsBelowIt() throws {
        let rows = (0..<100).map { [words("Lamp \($0)")] }
        let tree = try page(heading("Prices", level: 2), table(rows), heading("Old ones", level: 3), paragraph("None."), heading("Contact", level: 2)).walked()
        let found = PageText.passages(about: "prices", in: tree)
        XCTAssertTrue(found.text.contains("Lamp 99") && found.text.hasSuffix("### Old ones\nNone."), found.text)
    }

    func testTheWordsMayStandApart() throws {
        let found = PageText.passages(about: "policy for lamps", in: try shop(5))
        XCTAssertTrue(found.text.contains("The refund policy covers lamps."), found.text)
    }

    func testARowBringsTheHeadOfItsTable() throws {
        let rows = [[words("Plan"), words("Price")]] + (0..<50).map { [words("Plan \($0)"), words("\($0) Euro")] }
        let found = PageText.passages(about: "plan 42", in: try page(table(rows, name: "Prices")).walked())
        XCTAssertTrue(found.text.contains("| Plan | Price |"), found.text)
        XCTAssertTrue(found.text.contains("| Plan 42 | 42 Euro |"))
        XCTAssertFalse(found.text.contains("Plan 12"))
    }

    func testSaysWhenThereIsNothingAndWhatThereIs() throws {
        let found = PageText.passages(about: "warranty", in: try shop(5))
        XCTAssertTrue(found.text.contains("Returns"), "its headings: \(found.text)")
        XCTAssertFalse(found.text.contains("30 days"))
        XCTAssertTrue(try XCTUnwrap(found.note).contains("nowhere"))
    }

    func testTooManyPlacesAreCut() throws {
        let found = PageText.passages(about: "lamp", in: try shop(2_000), limit: 5_000)
        XCTAssertLessThan(found.text.count, 5_500)
        XCTAssertTrue(try XCTUnwrap(found.note).contains("more places"))
    }
}
