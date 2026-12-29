import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// The ring stays on its thing while windows and pages move under it. No window is opened, and nothing real is looked at.
@MainActor
final class GuideRingTests: MarkTestCase {
    private var found: CGRect?, wanted: [MarkFinder.Thing] = [], drawn: [CGRect] = []
    private lazy var ring: GuideRing = {
        let ring = GuideRing(drawings, mainHeight: { 982 }) { [unowned self] thing, _ in
            wanted += [thing]
            return found
        }
        ring.onDraw = { [unowned self] in drawn += [$0] }
        return ring
    }()
    private let place = CGRect(x: 400, y: 600, width: 80, height: 24)
    private var guide: CGRect? { drawings.guideMark?.place }

    private func share(_ place: CGRect, _ name: String = "Share") -> ScreenElement {
        ScreenElement(id: ElementID(1), kind: .button, name: name, frame: QuartzSpace.flipped(place, mainHeight: 982))
    }
    private func list(_ elements: ScreenElement..., isCut: Bool = false) -> ElementList {
        ElementList(app: .init(name: "Arc", bundleID: "", window: "", pid: 100, windowNumber: 7), elements: elements, isCut: isCut)
    }

    private func showRing(isControl: Bool = true) {
        look(chrome, slack)
        let mark = Drawings.GuideMark(place: place, label: "Share", display: TwoDisplays.laptop.frame, isControl: isControl)
        drawings.drawGuideMark(mark)
        ring.begin(mark, on: isControl ? share(place) : nil)
        look(chrome, slack)
    }

    /// As twice a second in the app.
    private func look(_ windows: DeskWindow...) {
        drawings.looked(at: windows)
        ring.looked(at: windows)
    }
    private func scroll() {
        drawings.scrolled(at: CGPoint(x: 700, y: 500))
        ring.scrolled()
    }
    private func isAt(_ expected: CGRect, line: UInt = #line) {
        XCTAssertEqual(guide?.midX ?? 0, expected.midX, accuracy: 0.6, line: line)
        XCTAssertEqual(guide?.midY ?? 0, expected.midY, accuracy: 0.6, line: line)
    }
    private func eventually(_ what: String, _ isDone: () -> Bool) async throws {
        for _ in 0 ..< 200 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), what)
    }

    func testAWindowThatWasDraggedTakesItAlongOnceItRests() {
        showRing()
        look(chrome.moved(by: 40), slack)
        XCTAssertNil(guide, "It goes, and does not slide")
        look(chrome.moved(by: 90), slack)
        XCTAssertNil(guide, "Still on its way")
        look(chrome.moved(by: 90), slack)
        isAt(place.offsetBy(dx: 90, dy: 0))
        XCTAssertEqual(wanted, [], "It is as far from its window as before")
        XCTAssertEqual(drawn.count, 1)
        look(chrome.moved(by: 90), slack)
        isAt(place.offsetBy(dx: 90, dy: 0))
    }

    func testInAWindowOfAnotherSizeItIsLookedFor() async throws {
        showRing()
        let wide = DeskWindow(number: 7, process: 100, frame: chrome.frame.insetBy(dx: 60, dy: 0))
        found = place.offsetBy(dx: -33, dy: 12)
        look(wide, slack)
        look(wide, slack)
        try await eventually("it was found") { self.guide != nil }
        isAt(place.offsetBy(dx: -33, dy: 12))
        XCTAssertEqual(wanted, [.init(control: NamedControl(.button, "Share"), words: "")], "The word may stand in the text as well")
    }

    func testAfterAScrollItIsDrawnWhereTheThingIsOnceThePageRests() async throws {
        showRing()
        found = place.offsetBy(dx: 0, dy: 120)
        for _ in 0 ..< 3 {
            scroll()
            XCTAssertNil(guide)
            try await Task.sleep(for: .milliseconds(80))
        }
        XCTAssertEqual(wanted, [])
        try await eventually("it was found") { self.guide != nil }
        isAt(place.offsetBy(dx: 0, dy: 120))
        XCTAssertEqual(wanted.count, 1)
    }

    func testOutOfViewThereIsNoneAndItComesBackWithTheThing() async throws {
        showRing()
        scroll()
        try await eventually("it was looked for") { self.wanted.count == 1 }
        XCTAssertNil(guide)
        XCTAssertTrue(drawings.watchers.contains(.guide), "Or nobody would hear of the next scroll")
        ring.seen(in: list(share(place, "Print")))
        XCTAssertNil(guide)
        ring.seen(in: list(share(place.offsetBy(dx: 5, dy: -40))))
        isAt(place.offsetBy(dx: 5, dy: -40))
    }

    func testAPlaceWithoutAControlIsLookedForByItsWords() async throws {
        showRing(isControl: false)
        scroll()
        try await eventually("it was looked for") { !self.wanted.isEmpty }
        XCTAssertEqual(wanted, [.init(control: nil, words: "Share")])
    }

    func testItGoesWhenItsThingIsGone() {
        showRing()
        ring.seen(in: list(share(place), share(place.offsetBy(dx: 200, dy: 0))))
        XCTAssertNotNil(guide, "Another one of that name does not make this one wrong")
        ring.seen(in: list(share(place, "Print")))
        XCTAssertNotNil(guide, "The same place, and another name for it: that is for the step to say")
        ring.seen(in: list(isCut: true))
        XCTAssertNotNil(guide, "It may only be missing in the list")
        ring.seen(in: list())
        XCTAssertNil(guide)
        ring.restore()
        XCTAssertNil(guide, "Nobody draws it on whatever is there now")
    }

    func testItFollowsAControlThatHasMovedInItsWindow() {
        showRing()
        ring.seen(in: list(share(place.offsetBy(dx: 1, dy: 2))))
        XCTAssertEqual(drawn, [])
        ring.seen(in: list(share(place.offsetBy(dx: 0, dy: -60))))
        isAt(place.offsetBy(dx: 0, dy: -60))
    }

    func testTheListOfAnotherWindowSaysNothing() {
        showRing()
        ring.seen(in: ElementList(app: .init(name: "Slack", bundleID: "", window: "", pid: 200, windowNumber: 8), elements: []))
        XCTAssertNotNil(guide)
    }

    func testAMinimizedWindowKeepsItAndAClosedOneDoesNot() {
        showRing()
        look(slack, chrome.away())
        XCTAssertNotNil(guide)
        XCTAssertEqual(seen, [])
        look(chrome, slack)
        XCTAssertEqual(seen, ["Share"])
        look(slack)
        look(slack)
        XCTAssertNil(guide)
    }

    func testWhatWasDraggedOutOfItIsNotMarkedAnyMore() {
        showRing(isControl: false)
        let start = CGPoint(x: 440, y: 612)
        XCTAssertNil(ring.dragged(from: CGPoint(x: 900, y: 300), to: start), "Something else was dragged")
        XCTAssertNil(ring.dragged(from: start, to: CGPoint(x: 460, y: 612)))
        XCTAssertNotNil(guide)
        XCTAssertEqual(ring.dragged(from: start, to: CGPoint(x: 240, y: 612))?.place.minX ?? 0, 200, accuracy: 1)
        XCTAssertNil(guide)
        let next = ring.dragged(from: CGPoint(x: 236, y: 618), to: CGPoint(x: 136, y: 618))
        XCTAssertEqual(next?.place.minX ?? 0, 100, accuracy: 1, "They drag it further from there")
        ring.restore()
        look(chrome.moved(by: 40), slack)
        look(chrome.moved(by: 40), slack)
        XCTAssertNil(guide)
    }

    /// A slider has its place in the list, wherever its knob is.
    func testAControlKeepsItWhenItIsDragged() {
        showRing()
        XCTAssertNil(ring.dragged(from: CGPoint(x: 440, y: 612), to: CGPoint(x: 240, y: 612)))
        XCTAssertNotNil(guide)
    }

    func testNothingIsLookedForAfterTheEnd() async throws {
        showRing()
        scroll()
        ring.end()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(wanted, [])
        XCTAssertTrue(drawings.watchers.isEmpty)
        XCTAssertNil(keeper.guidesWindow)
    }
}
