import WispCore
import XCTest
@testable import WispHandsCore

/// Once a page was read, an address that nobody has named asks. One that they have named does not, whatever they call it.
final class PageNamedTests: XCTestCase {
    private let page = PageNote(text: "Title: Rent in Lisbon\nAddress: https://www.lisbonglobe.com/rent-2026\n\nRents rose by 4%.", remarks: [])

    private func leave(_ words: String, _ address: String) -> StepLeave { StepRule(PageStart(words, given: page)).leave(for: .open(address)) }

    func testASiteIsNamedByWhatPeopleCallIt() {
        for (words, address) in [
            ("Put the main points into Notes and look the author up on Wikipedia", "https://en.wikipedia.org/wiki/Jane_Doe"),
            ("Go to wikipedia.org and look up the author", "https://de.wikipedia.org/wiki/Jane_Doe"), ("Look her up on Wikipedia", "https://en.m.wikipedia.org/wiki/Jane_Doe"),
            ("Search YouTube for the talk that this page mentions", "https://www.youtube.com/results?search_query=talk"), ("Read this page and google the author", "https://www.google.com/search?q=Jane+Doe"),
            ("Search Google Scholar for two more sources about this", "https://scholar.google.com/scholar?q=rent"), ("Compare the price on this page with the one on Amazon", "https://www.amazon.com/s?k=kettle"),
        ] { XCTAssertEqual(leave(words, address), .free, "\(words): \(address)") }
    }

    /// Whoever has made a form there gets what stands in its address.
    func testNoOtherPartOfASiteIsNamedByThat() {
        for (words, address) in [
            ("Google the author", "https://docs.google.com/forms/d/e/1/formResponse?entry.1=secret"), ("Google the author", "https://google.com.evil.example/?q=secret"),
            ("Look her up on Wikipedia", "https://evil-wikipedia.org/?q=secret"), ("Look her up on Wikipedia", "https://wikipedia.org.evil.example/"),
            ("Put this into Notes", "https://en.wikipedia.org/wiki/Jane_Doe"), ("Search Google Docs for my essay", "https://www.google.com/search?q=secret"),
        ] { XCTAssertEqual(leave(words, address), .doubted, "\(words): \(address)") }
    }

    func testTheAddressOfThePageItselfIsNoSecret() {
        let words = "Put this article with its link on my reading list in Notes"
        XCTAssertEqual(StepRule(PageStart(words, given: page)).leave(for: .type(text: "https://www.lisbonglobe.com/rent-2026")), .free)
        XCTAssertEqual(StepRule(PageStart(words, given: page)).leave(for: .type(text: "https://www.lisbonglobe.com/rent-2026?d=secret")), .doubted)
    }
}
