import CoreGraphics
import XCTest
@testable import WispHandsCore

/// Several steps that somebody outside of Wisp has written for what Wisp has shown them.
@MainActor
final class OwnTaskTests: XCTestCase {
    private nonisolated static let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries", frame: CGRect(x: 100, y: 100, width: 800, height: 600))
    private let kit = LoopKit()

    private func look(_ app: FrontApp? = OwnTaskTests.notes) -> ScreenLook {
        ScreenLook(pictures: [], screens: [FakePictures.screen], list: ElementList(app: app, elements: []))
    }

    // MARK: - Reading the lines

    func testLinesAreReadLikeThoseOfClaude() throws {
        let steps = try HandLine.steps(in: ["click e5 sends", "key cmd+n", " type \"Milk\\nEggs\" ", "click 640 312 s2 safe", "wait"])
        XCTAssertEqual(steps, [
            HandStep(.click(.element(ElementID(5))), risk: .send), HandStep(.key(KeyChord(.character("n"), .command))), HandStep(.type(text: "Milk\nEggs")),
            HandStep(.click(.pixel(PicturePixel(x: 640, y: 312, screen: 2))), isSafe: true), HandStep(.wait()),
        ])
        // JSON has read the line break already. Nobody can mean anything else by one.
        XCTAssertEqual(try HandLine.steps(in: ["type \"Milk\nEggs\""]), [HandStep(.type(text: "Milk\nEggs"))])
    }

    func testOneThatMakesNoSenseIsNamed() {
        for wrong in ["dance", "click", "read page", "done \"all\"", "click e1 @do click e2", "", "type \"open"] {
            XCTAssertThrowsError(try HandLine.steps(in: ["wait", wrong])) { XCTAssertEqual(($0 as? HandLine.Unreadable)?.number, 2, wrong) }
        }
    }

    // MARK: - Looking

    func testTheListOfAPlaceIsReadThereAndNothingStays() async throws {
        let listing = PlacedListing(app: Self.notes, log: kit.log)
        _ = try await listing.list(in: nil)
        XCTAssertEqual(kit.log.all, ["preview new"])
        _ = try await listing.list(in: Self.notes)
        XCTAssertEqual(kit.log.all, ["preview new", "work", "preview", "work"])
    }

    func testALookIsKeptWithoutItsPictures() {
        let picture = HandsPicture(jpeg: Data([1, 2, 3]), label: "The only screen", screen: FakePictures.screen)
        let button = ScreenElement(id: ElementID(1), kind: .button, name: "Save", frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        let look = ScreenLook(pictures: [picture], screens: [FakePictures.screen], list: ElementList(app: Self.notes, elements: [button]))
        XCTAssertEqual(look.withoutPictures.pictures.map(\.jpeg), [Data()])
        XCTAssertEqual(look.withoutPictures.pictures.map(\.screen), [FakePictures.screen], "Which screens were seen still counts")
        XCTAssertTrue(look.controls?.contains("e1 button \"Save\"") ?? false)
        XCTAssertTrue(look.controls?.contains("never a message") ?? false)
        XCTAssertNil(self.look(nil).controls)
    }
}

/// Notes what it is asked. One window of one app, and everything is found in it.
private struct PlacedListing: ElementListing {
    let app: WispHandsCore.FrontApp
    let log: CallLog

    func begin() { log.add("begin") }
    func read() -> ElementList { ElementList(app: app, elements: []) }
    func preview(isNew: Bool) -> ElementList {
        log.add(isNew ? "preview new" : "preview")
        return read()
    }
    func adopt(_ list: ElementList) { log.add("adopt") }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim(context: ActionContext(app: app, kind: .field, name: "Text")) }
    func inFront() -> WispHandsCore.FrontApp? { app }
    func workplace() -> WispHandsCore.FrontApp? { app }
    func work(in app: WispHandsCore.FrontApp?) { log.add("work") }
    func taskBegins() { log.add("page") }
}
