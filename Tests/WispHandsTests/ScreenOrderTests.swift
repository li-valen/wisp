import ApplicationServices
import CoreGraphics
import XCTest
@testable import WispHands

/// Which window lies on top, and which notifications an app is still to be asked for. Made-up windows and answers.
final class ScreenOrderTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    private let point = CGPoint(x: 500, y: 500)

    private func apps(_ windows: [WindowOrder.Window]) -> [pid_t] {
        WindowOrder.apps(at: point, in: windows, screens: [screen], without: 1)
    }

    private func window(_ app: pid_t, layer: Int = 0, x: Double = 400, opacity: Double = 1) -> WindowOrder.Window {
        WindowOrder.Window(app: app, layer: layer, frame: CGRect(x: x, y: 400, width: 300, height: 300), opacity: opacity)
    }

    func testTheWindowOnTopComesFirstAndNothingBelowAnOrdinaryOne() {
        XCTAssertEqual(apps([window(1, layer: 102), window(2, layer: 3), window(3), window(4)]), [2, 3])
        XCTAssertEqual(apps([window(3), window(2)]), [3])
        XCTAssertEqual(apps([window(2, layer: 3, x: 900), window(3)]), [3], "somewhere else")
        XCTAssertEqual(apps([]), [])
    }

    func testInvisibleWindowsAndThoseOverAWholeScreenDoNotCount() {
        let overlay = WindowOrder.Window(app: 5, layer: 25, frame: screen)
        XCTAssertEqual(apps([overlay, window(6, layer: 3, opacity: 0), window(3)]), [3])
        let fullScreen = WindowOrder.Window(app: 7, layer: 0, frame: screen)
        XCTAssertEqual(apps([overlay, fullScreen]), [7], "an ordinary window may fill the screen")
    }

    // MARK: - Listening to an app that starts

    func testAnAppThatWasNotReadyIsAskedForTheRestLater() {
        var asked: [String] = []
        let first = NameWishes(["focus", "window", "value"]).asking { name in
            asked.append(name)
            return name == "window" ? .cannotComplete : .success
        }
        XCTAssertEqual(asked, ["focus", "window"])
        XCTAssertFalse(first.isOver)
        XCTAssertFalse(first.isHeard, "it would seem quiet while it opens a window")
        asked = []
        let second = first.asking { name in
            asked.append(name)
            return name == "value" ? .notificationUnsupported : .success
        }
        XCTAssertEqual(asked, ["window", "value"])
        XCTAssertTrue(second.isOver && second.isHeard)
    }

    func testAnAppThatKnowsNoneOfTheNamesIsNotAskedAgain() {
        let wishes = NameWishes(["focus"]).asking { _ in .notificationUnsupported }
        XCTAssertTrue(wishes.isOver)
        XCTAssertFalse(wishes.isHeard)
        XCTAssertFalse(NameWishes().isOver, "there was no app to ask yet")
    }
}
