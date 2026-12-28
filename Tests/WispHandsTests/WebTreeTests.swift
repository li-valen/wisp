import CoreGraphics
import Foundation
import WispHandsCore
import XCTest
@testable import WispHands

private struct PageNode: AccessNode {
    let id: Int
    var role = "AXGroup"
    var children: [PageNode] = []
    var error: AccessError?

    static func == (one: PageNode, other: PageNode) -> Bool { one.id == other.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    func outline() throws -> NodeOutline<PageNode> {
        if let error { throw error }
        return NodeOutline(role: role, children: children)
    }
    func details() -> NodeDetails { NodeDetails() }
    func parent() -> PageNode? { nil }
    func press() {}
    func takeFocus() {}
}

final class WebTreeTests: XCTestCase {
    func testKnowsBrowsersAndElectronApps() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: folder)) }
        let framework = folder.appending(path: "Chat.app/Contents/Frameworks/Electron Framework.framework")
        try FileManager.default.createDirectory(at: framework, withIntermediateDirectories: true)
        XCTAssertTrue(WebTree.showsPages(bundleID: "com.example.chat", bundle: folder.appending(path: "Chat.app")))
        let plain = folder.appending(path: "Plain.app")
        XCTAssertFalse(WebTree.showsPages(bundleID: "com.apple.Notes", bundle: plain))
        XCTAssertFalse(WebTree.showsPages(bundleID: nil, bundle: plain))
        for browser in ["com.google.Chrome", "com.google.Chrome.beta", "company.thebrowser.Browser"] {
            XCTAssertTrue(WebTree.showsPages(bundleID: browser, bundle: plain), browser)
            XCTAssertTrue(WebTree.isBrowser(browser))
        }
        XCTAssertFalse(WebTree.isBrowser("com.example.chat"), "It would take Wisp for a screen reader, so a question leaves it alone")
    }

    /// The numbers of processes start over, and Wisp runs for weeks. Chrome may get the number that Notes had.
    func testAProcessIsKnownByItsNumberAndItsStart() {
        let tree = WebTree(), (morning, evening) = (Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 40_000))
        XCTAssertFalse(tree.showsPages(WebTree.Process(pid: 77, launched: morning)) { false })
        XCTAssertTrue(tree.showsPages(WebTree.Process(pid: 77, launched: evening)) { true })
        XCTAssertFalse(tree.showsPages(WebTree.Process(pid: 77, launched: morning)) { true }, "looked up once")
        XCTAssertFalse(tree.showsPages(-1), "macOS knows no such process")
    }

    func testAPageCountsOnceItHasContent() throws {
        let later = ContinuousClock.now + .seconds(5)
        let text = PageNode(id: 1)
        let broken = PageNode(id: 2, error: .busy)
        let empty = PageNode(id: 3, children: [broken, PageNode(id: 4, role: "AXWebArea")])
        let full = PageNode(id: 5, children: [broken, PageNode(id: 6, role: "AXWebArea", children: [text])])
        XCTAssertFalse(try WebTree.hasPage(empty, until: later))
        XCTAssertTrue(try WebTree.hasPage(full, until: later))
        XCTAssertFalse(try WebTree.hasPage(full, until: later, nodes: 2))
        XCTAssertFalse(try WebTree.hasPage(full, until: .now), "no time left")
        XCTAssertThrowsError(try WebTree.hasPage(PageNode(id: 7, error: .notAllowed), until: later))
    }
}
