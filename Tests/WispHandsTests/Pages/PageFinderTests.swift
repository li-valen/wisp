import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

final class PageFinderTests: XCTestCase {
    /// Counted from each question: all tests are made before the first one runs.
    private var later: ContinuousClock.Instant { .now + .seconds(5) }
    private let view = CGRect(x: 0, y: 80, width: 900, height: 600)

    private func page(_ name: String, in frame: CGRect, isEmpty: Bool = false) -> HandsTestNode {
        let page = HandsTestNode("AXWebArea", name, frame: CGRect(x: 0, y: -900, width: frame.width, height: 9_000), children: isEmpty ? [] : [HandsTestNode("AXGroup")])
        return HandsTestNode("AXScrollArea", frame: frame, children: [HandsTestNode("AXGroup", children: [page])])
    }

    private func found(in window: HandsTestNode) throws -> PageFinder<HandsTestNode>.Found? {
        try PageFinder(outline: { $0.outline() }, address: { $0.title }).find(in: window, until: later)
    }

    /// The page is as large as all of its text. A place on it is measured in the part that can be seen.
    func testThePageAndWhatCanBeSeenOfIt() throws {
        let window = HandsTestNode("AXWindow", children: [HandsTestNode("AXToolbar", children: [HandsTestNode("AXButton")]), page("https://a.example", in: view)])
        let found = try XCTUnwrap(found(in: window))
        XCTAssertEqual(found.page.title, "https://a.example")
        XCTAssertEqual(found.view, view)
    }

    func testDeveloperToolsAndSideBarsAreNotThePage() throws {
        let small = CGRect(x: 0, y: 80, width: 300, height: 600)
        let window = HandsTestNode("AXWindow", children: [
            page("devtools://devtools/x", in: view), page("https://a.example", in: small), page("https://ads.example", in: CGRect(x: 0, y: 0, width: 10, height: 10)),
        ])
        XCTAssertEqual(try found(in: window)?.page.title, "https://a.example")
        XCTAssertEqual(try found(in: HandsTestNode("AXWindow", children: [page("chrome://history", in: view)]))?.page.title, "chrome://history")
    }

    /// WebKit and Chromium begin with it when they are asked for the first time.
    func testAPageThatIsOnlyBeingBuiltIsKnownAsSuch() throws {
        let empty = page("https://a.example", in: view, isEmpty: true), small = CGRect(x: 0, y: 80, width: 300, height: 600)
        XCTAssertEqual(try found(in: HandsTestNode("AXWindow", children: [empty]))?.isBuilt, false)
        XCTAssertEqual(try found(in: HandsTestNode("AXWindow", children: [empty, page("https://b.example", in: small)]))?.page.title, "https://b.example")
        XCTAssertNil(try found(in: HandsTestNode("AXWindow", children: [HandsTestNode("AXTextArea")])))
    }

    func testDoesNotLookForever() throws {
        let window = HandsTestNode("AXWindow", children: [page("https://a.example", in: view)])
        XCTAssertNil(try PageFinder(outline: { $0.outline() }, address: { $0.title }).find(in: window, until: .now))
    }
}
