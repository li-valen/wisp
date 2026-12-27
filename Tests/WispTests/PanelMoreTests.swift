import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// The panel stays short: one line for each switch, and what is rarely changed is behind "More".
@MainActor
final class PanelMoreTests: ShortcutAppCase {
    func testEverySwitchHasOneLineAndTheRestIsBehindMore() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        let short = texts(in: window)
        for name in Switch.allCases { XCTAssertEqual(short.filter { $0 == name.title }.count, 1, name.title) }
        XCTAssertTrue(short.contains("More settings"))
        XCTAssertTrue(short.contains("Closed"))
        for hidden in ["Change the shortcut", "Change the folder for pictures"] { XCTAssertFalse(short.contains(hidden), hidden) }
        let height = window.frame.height

        app.isShowingMore = true
        let long = texts(in: window)
        for shown in ["Change the shortcut", "Change the folder for pictures", MoreSection.wayBack(isShortcutOn: true)] {
            XCTAssertTrue(long.contains(shown), shown)
        }
        XCTAssertGreaterThan(window.frame.height, height + 60)

        app.isPanelOpen = false
        app.isPanelOpen = true
        XCTAssertFalse(app.isShowingMore, "It is short again the next time")
        app.isPanelOpen = false
        await app.shutdown()
    }

    func testAShortcutThatDoesNotWorkIsNotHidden() async throws {
        fake.isVoiceOverOn = true
        let app = try app()
        app.isPanelOpen = true
        XCTAssertTrue(app.isShowingMore)
        app.isPanelOpen = true
        app.isShowingMore = false
        app.isPanelOpen = true
        XCTAssertFalse(app.isShowingMore, "The panel is open already, and the user closed the row")
        app.isPanelOpen = false
        app.isPanelOpen = true
        XCTAssertTrue(app.isShowingMore)
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// It can stay that way for years, so the panel does not get longer for it.
    func testAnAppWithTheSameKeysIsOnlyAHint() async throws {
        fake.runningApps = ["com.knollsoft.Rectangle"]
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertFalse(app.isShowingMore)
        XCTAssertTrue(texts(in: window).contains("Rectangle uses Control and Option, too."), "VoiceOver says what the dot means")
        XCTAssertFalse(texts(in: window).contains("Use Right Option"))
        app.isShowingMore = true
        XCTAssertTrue(texts(in: window).contains("Use Right Option"))
        app.isPanelOpen = false
        await app.shutdown()
    }

    func testChangingTheShortcutKeepsTheRowOpen() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        app.shortcuts.change()
        settle(window)
        XCTAssertTrue(app.isShowingMore)
        app.shortcuts.choose(.rightOption)
        settle(window)
        XCTAssertTrue(app.isShowingMore, "Nothing closes under the pointer")
        app.isPanelOpen = false
        await app.shutdown()
    }
}
