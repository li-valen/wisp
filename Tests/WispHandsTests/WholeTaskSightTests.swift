import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// What Claude gets to see while the person has something else in front, when things are not as they should be: an app that hangs, somebody who leaves in
/// the middle of a look, a page that changes meanwhile. Nothing of what the person has on the screen may be in it.
@MainActor
final class WholeTaskSightTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let button = CGRect(x: 100, y: 20, width: 120, height: 24)

    // MARK: - In the middle of a look

    /// A click on a link in Chrome behind their window: title and controls change while the list is made twice.
    func testTitleAndControlsAreOfTheSamePage() async throws {
        let mac = FakeMac(), lists = CallNotes(), button = button
        let shop = mac.addApp("Chrome", "com.google.Chrome", window: "Cart", isChromium: true)
        mac.add("AXButton", "Go", at: button, in: shop) { $0.act = { _ in } }
        mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter")
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                mac.personGoes(to: "Pages")
                mac.onList = { mac in
                    lists.all.append("list")
                    guard lists.all.count == 2 else { return }
                    mac.change(shop) { $0.title = "Checkout" }
                    mac.add("AXButton", "Pay now", at: button.offsetBy(dx: 200, dy: 0), in: shop)
                }
                write("@do scroll down 1\n")
            case 2: write("@do key down\n@do done \"Yes.\"\n")
            default: write("no")
            }
        })
        let outcome = try await kit.run("Go on")
        XCTAssertTrue(kit.model.messages[1].contains("window \"Checkout\""), kit.model.messages[1])
        XCTAssertTrue(kit.model.messages[1].contains("Pay now"), kit.model.messages[1])
        XCTAssertEqual(outcome, .done("Yes."))
    }
}
