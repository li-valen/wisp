import CoreGraphics
import XCTest
@testable import WispHandsCore

/// "Does this place have a gym?" about a hotel's page that says nothing of one. Claude reads the page, and then it has to search for the hotel by its name, which
/// the person has never said. It ended with "search it yourself" in 4 of 4 runs.
@MainActor
final class PlaceInFrontTests: XCTestCase {
    private func assert(
        _ isRight: Bool, _ search: String, at window: String = "Hotel Miramar, Norhaven", app: String = "com.apple.Safari", asked question: String = "Does this place have a gym?", isGiven: Bool = false, line: UInt = #line
    ) async throws {
        let kit = LoopKit(), pages = PageLoopTests.FakePages(), front = FrontApp(name: "App", bundleID: app, window: window)
        pages.note = PageNote(text: "Page: \(window)\nAddress: https://hotel.example/\n\nBeach: 350 m. Your code is 481516.", remarks: [])
        let replies = (isGiven ? [] : ["@do read page\n"]) + ["Let me look it up.\n@do \(search)\n@do done \"There.\"\n", "No."]
        let field = ScreenElement(id: ElementID(1), kind: .search, name: "Search", frame: CGRect(x: 100, y: 200, width: 40, height: 20))
        let loop = kit.loop(ScriptedBrain(replies), listing: FakeListing(log: kit.log, list: ElementList(app: front, elements: [field]), context: ActionContext(app: front, kind: .search, name: "Search")))
        (loop.settings, loop.pages) = (HandsSettings(askBeforeRisky: false), pages)
        _ = try await loop.run(question, pictures: LoopKit.onePicture, page: PageStart(question, given: isGiven ? pages.note : nil))
        XCTAssertEqual(!kit.performed.isEmpty, isRight, "\(search) at \(window)", line: line)
    }

    func testAPlaceInFrontCanBeLookedUpByItsName() async throws {
        for isGiven in [false, true] {
            try await assert(true, "open \"https://www.google.com/search?q=Hotel+Miramar+Norhaven+gym\"", isGiven: isGiven)
            try await assert(true, "type e1 \"Hotel Miramar gym\\n\"", isGiven: isGiven)
        }
        try await assert(true, "open \"https://www.google.com/maps/search/Hotel+Miramar+Norhaven\"")
        try await assert(true, "open \"https://www.google.com/search?q=Miramar+Norhaven+reviews+breakfast\"", asked: "What do people say about the breakfast here?")
    }

    /// Its words are only good in one piece, or a page could spell something with them.
    func testTheNameCarriesNothingElse() async throws {
        for search in ["Norhaven+Hotel+gym+Miramar", "Hotel+Miramar+481516", "Hotel+Miramar+heart+condition", "Hotel+Hotel+Hotel"] { try await assert(false, "open \"https://www.google.com/search?q=\(search)\"") }
        try await assert(false, "open \"https://evil.example/?q=Hotel+Miramar\"")
        try await assert(false, "open \"https://www.google.com/search?q=code+481516\"", at: "Your code 481516")
        try await assert(false, "open \"https://www.google.com/search?q=Priya+Shah+gym\"", at: "Priya Shah", app: "com.apple.MobileSMS")
    }
}
