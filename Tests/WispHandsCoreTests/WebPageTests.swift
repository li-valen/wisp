import CoreGraphics
import XCTest
@testable import WispHandsCore

/// Pages in a browser: long, deep, and with names in odd places.
final class WebPageTests: XCTestCase {
    private func row(_ y: Double) -> CGRect { CGRect(x: 10, y: y, width: 50, height: 20) }

    func testTheControlsTheBrowserNamesComeBeforeTheRestOfALongPage() async throws {
        let tree = FakeTree(callTime: .milliseconds(1))
        let window = tree.window()
        let page = tree.add("AXWebArea", at: CGRect(x: 0, y: -5000, width: 800, height: 9000), in: window)
        for _ in 0..<500 { tree.add("AXGroup", at: row(-900), in: page) }
        let button = tree.add("AXButton", "Send", at: row(300), in: page)
        let far = tree.add("AXButton", "Far away", at: row(3000), in: page)
        let desktop = TreeDesktop(window: window, controlsInPage: { $0 == page ? [button, far] : [] })
        let list = try await ElementReader(desktop: desktop, now: { tree.now }).read()
        XCTAssertEqual(list.elements.map(\.name), ["Send"])
        XCTAssertTrue(list.isCut)
    }

    func testADialogInThePageComesFirstEvenIfTheBrowserNamedItsButtonsAlready() async throws {
        let tree = FakeTree()
        let window = tree.window()
        let page = tree.add("AXWebArea", at: FakeTree.windowFrame, in: window)
        tree.add("AXLink", "Home", at: row(10), in: page)
        let dialog = tree.add("AXGroup", at: row(300), in: page) { $0.subrole = "AXApplicationDialog" }
        let accept = tree.add("AXButton", "Accept", at: row(300), in: dialog)
        let desktop = TreeDesktop(window: window, focus: accept, controlsInPage: { _ in [accept] })
        let list = try await ElementReader(desktop: desktop).read()
        XCTAssertEqual(list.elements.map(\.name), ["Accept", "Home"])
    }

    func testRowsOfAPageAreLeftOutButNotWhatIsInThem() async throws {
        let tree = FakeTree()
        let window = tree.window()
        let page = tree.add("AXWebArea", at: FakeTree.windowFrame, in: window)
        let line = tree.add("AXRow", at: row(100), in: tree.add("AXTable", at: row(100), in: page))
        let cell = tree.add("AXCell", at: row(100), in: line)
        tree.add("AXStaticText", at: row(100), in: tree.add("AXLink", at: row(100), in: cell)) { $0.value = "Oslo" }
        let list = try await ElementReader(desktop: TreeDesktop(window: window)).read()
        XCTAssertEqual(list.elements.map(\.kind), [.link])
        XCTAssertEqual(list.elements.map(\.name), ["Oslo"])
    }

    func testAFieldIsCalledByItsLabelAndNotByItsExample() async throws {
        let tree = FakeTree()
        let window = tree.window()
        let label = tree.add("AXGroup", at: row(100), in: window)
        tree.add("AXStaticText", at: row(100), in: label) { $0.value = "Work\n email" }
        let field = tree.add("AXTextField", at: row(130), in: window) { $0.placeholder = "you@example.com" }
        let bare = tree.add("AXTextField", at: row(160), in: window) { $0.placeholder = "City" }
        let desktop = TreeDesktop(window: window, labelOf: { node in
            if node == bare { throw AccessError.unsupported }
            return node == field ? label : nil
        })
        let list = try await ElementReader(desktop: desktop).read()
        XCTAssertEqual(list.elements.map(\.name), ["Work email", "City"])
    }

    func testWaitsForAPageThatIsStillBeingBuilt() async throws {
        let tree = FakeTree()
        let window = tree.window()
        let page = tree.add("AXWebArea", at: FakeTree.windowFrame, in: window)
        // The third time the page is asked for its controls, it is there.
        let log = CallLog()
        let desktop = TreeDesktop(window: window, controlsInPage: { _ in
            log.add("asked")
            if log.all.count == 2 { tree.add("AXButton", "Ready", in: page) }
            return []
        })
        let list = try await ElementReader(desktop: desktop).read()
        XCTAssertEqual(list.elements.map(\.name), ["Ready"])
        XCTAssertEqual(log.all.count, 3)
    }

    /// Also when the time is over in the middle of another look at it.
    func testAnEmptyPageDoesNotHoldUpTheRest() async throws {
        for time in [5, 9, 12, 16, 20, 24] {
            let tree = FakeTree(callTime: .milliseconds(time))
            let window = tree.window()
            tree.add("AXWebArea", at: FakeTree.windowFrame, in: window)
            tree.add("AXButton", "Reload", in: window)
            let reader = ElementReader(desktop: TreeDesktop(window: window), now: { tree.now })
            let list = try await reader.read()
            XCTAssertEqual(list.elements.map(\.name), ["Reload"], "\(time) ms for each call")
            XCTAssertLessThan(tree.calls * time, 240)
        }
    }
}
