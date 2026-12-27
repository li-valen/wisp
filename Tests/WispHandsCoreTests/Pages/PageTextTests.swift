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

    // MARK: - Menus and side parts

    /// A shop with a menu, its text, a box beside it and a foot.
    private func site() throws -> PageNode {
        let menu = element("AXGroup", "AXLandmarkNavigation", (0..<120).map { link("Guide number \($0)", to: "https://shop.example/guides/\($0)") }
            + [link("Webhooks", to: "https://shop.example/guides/webhooks")])
        let main = element("AXGroup", "AXLandmarkMain", heading("Red shoe", level: 1), paragraph("A shoe for the index finger."))
        let box = element("AXGroup", "AXLandmarkComplementary", [heading("Good to know")]
            + (0..<60).map { paragraph("Sentence \($0) of a long box beside the text.") } + [paragraph("Refunds take 30 days.")])
        let foot = element("AXGroup", "AXLandmarkContentInfo", paragraph("Our shop"), link("Refund policy", to: "https://shop.example/legal/refunds"))
        return try page(menu, main, box, foot).walked()
    }

    /// They were one line of 1,500 letters without addresses, also for whoever looked for something in it.
    func testFindsWhatStandsInTheMenuBesideTheTextAndInTheFoot() throws {
        let site = try site()
        XCTAssertTrue(PageText.passages(about: "refund policy", in: site).text.contains("(foot of the page)\nOur shop\n[Refund policy](/legal/refunds)"))
        XCTAssertTrue(PageText.passages(about: "webhooks", in: site).text.contains("[Webhooks](/guides/webhooks)"))
        let box = PageText.passages(about: "refunds take", in: site).text
        XCTAssertTrue(box.hasPrefix("(beside the text)\n## Good to know\n…\n") && box.hasSuffix("Refunds take 30 days."), box)
    }

    func testAllOfItSaysThatTheseAreShortAndHowToSeeThem() throws {
        let whole = PageText.whole(of: try site())
        XCTAssertFalse(whole.text.contains("Webhooks"))
        let note = try XCTUnwrap(whole.note)
        XCTAssertTrue(note.contains("shortened") && note.contains("read page \""), note)
    }

    /// The text goes on below a menu, and what stands above it there is not what the menu ends with.
    func testAHeadingBelongsToItsPart() throws {
        let menu = element("AXGroup", "AXLandmarkNavigation", heading("Topics"), paragraph("Lamps"))
        let tree = try page(heading("Returns"), paragraph("One"), menu, paragraph("Two"), paragraph("Three"), paragraph("You have 30 days.")).walked()
        XCTAssertEqual(PageText.passages(about: "30 days", in: tree).text, "## Returns\n…\nThree\nYou have 30 days.")
        XCTAssertTrue(PageText.passages(about: "returns", in: tree).text.hasSuffix("Three\nYou have 30 days."), "its part goes on below the menu")
    }

    /// "z-index" brought lines about nothing of the kind, because "index" stood in their addresses.
    func testAddressesAreNotWhatIsLookedFor() throws {
        let tree = try page(element("AXGroup", link("Start", to: "https://a.example/index.md")), paragraph("Nothing here.")).walked()
        XCTAssertTrue(try XCTUnwrap(PageText.passages(about: "z-index", in: tree).note).contains("nowhere"))
    }

    func testSaysWhenTheWordsDoNotStandTogether() throws {
        XCTAssertTrue(try XCTUnwrap(PageText.passages(about: "policy for lamps", in: try shop(5)).note).contains("Nowhere do these words stand together"))
    }

    /// Whoever asks for a part sees its links, wherever else on the page they stand.
    func testEveryLinkThatIsShownHasItsAddress() throws {
        let again = { element("AXGroup", link("Refunds", to: "https://shop.example/legal/refunds")) }
        let tree = try page(again(), heading("Far below"), again()).walked()
        XCTAssertTrue(PageText.passages(about: "far below", in: tree).text.contains("[Refunds](/legal/refunds)"))
    }

    // MARK: - Very long pages

    /// For each line that fit it looked back to the last heading, and only at the end how much of it was wanted. 20,000 rows took 3.5 s.
    func testLookingForSomethingInAVeryLongPageIsQuick() throws {
        let tree = try page(paragraph("Start"), table((0..<20_000).map { [words("Lamp \($0)"), words("in stock")] })).walked()
        let started = ContinuousClock.now
        let found = PageText.passages(about: "lamp", in: tree)
        XCTAssertLessThan(started.duration(to: .now), .seconds(4), "a debug build took half a minute before")
        XCTAssertTrue(try XCTUnwrap(found.note).contains("more places") && found.text.utf8.count < PageText.passagesLimit + 100)
    }

    /// Chinese has three bytes for a letter, and costs as much.
    func testTheLimitIsInBytes() throws {
        let tree = try page(paragraph(String(repeating: "\u{8D27}", count: 5_000))).walked()
        XCTAssertLessThanOrEqual(PageText.whole(of: tree, limit: 9_000).text.utf8.count, 9_000 + 10)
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
