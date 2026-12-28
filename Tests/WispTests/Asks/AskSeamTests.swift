import XCTest
@testable import Wisp

/// From the person's words to the question, or to none.
@MainActor
final class AskSeamTests: HandsTestCase {
    private static let restart = "Sure.\n@do menu \"Apple > Restart…\"\n@do done \"It restarts.\""

    // MARK: - What macOS asks

    func testTheSwitchNamesWhatElseItAsksAbout() throws {
        let tip = try XCTUnwrap(Switch.askBeforeRisky.tip(in: try settings()))
        for word in ["signature", "restart your Mac", "administrator", "you didn't ask for"] { XCTAssertTrue(tip.contains(word), word) }
        XCTAssertLessThan(tip.count, 330, "nobody reads more")
    }

    // MARK: - The window

    /// The ember has just flown to the button. Whoever is asked about it wants to see it.
    func testTheQuestionDoesNotCoverTheButton() {
        let area = CGRect(x: 0, y: 0, width: 1500, height: 900), size = CGSize(width: 320, height: 120)
        for pointer in [CGPoint(x: 20, y: 20), CGPoint(x: 750, y: 600), CGPoint(x: 700, y: 450)] {
            for x in stride(from: 0.0, through: 1500, by: 75) {
                for y in stride(from: 0.0, through: 900, by: 45) {
                    let button = CGPoint(x: x, y: y)
                    let frame = CGRect(origin: RiskWindow.origin(for: size, in: area, awayFrom: pointer, and: button), size: size)
                    XCTAssertFalse(frame.insetBy(dx: -20, dy: -20).contains(pointer), "\(pointer) \(button)")
                    XCTAssertFalse(frame.insetBy(dx: -40, dy: -40).contains(button), "\(pointer) \(button)")
                    XCTAssertTrue(area.contains(frame), "\(pointer) \(button)")
                }
            }
        }
    }

    /// On a small display it may lie over the button, and never under the pointer.
    func testThePointerMattersMoreThanTheButton() {
        let area = CGRect(x: 0, y: 0, width: 420, height: 300), size = CGSize(width: 320, height: 120)
        let pointer = CGPoint(x: 210, y: 220), button = CGPoint(x: 210, y: 60)
        let frame = CGRect(origin: RiskWindow.origin(for: size, in: area, awayFrom: pointer, and: button), size: size)
        XCTAssertFalse(frame.contains(pointer))
        XCTAssertTrue(area.contains(frame))
    }
}
