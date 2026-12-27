import AppKit
@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import ScreenCaptureKit
import XCTest

/// The parts of the macOS side that can be looked at without capturing anything.
final class MacScreensTests: XCTestCase {
    func testTheCaptureIsSetUpAsWATCHSays() {
        let configuration = MacDisplay.configuration(for: .madeUp())
        XCTAssertEqual([configuration.width, configuration.height], [320, 200])
        XCTAssertEqual(configuration.pixelFormat, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
        XCTAssertEqual(configuration.colorSpaceName, CGColorSpace.sRGB)
        XCTAssertFalse(configuration.showsCursor, "or every move of the mouse would be a change")
        XCTAssertFalse(configuration.capturesAudio)
        XCTAssertEqual(configuration.queueDepth, 5)
        XCTAssertEqual(configuration.minimumFrameInterval.seconds, 0.033, accuracy: 0.0001)
    }

    func testPicturesHaveAnEvenSize() {
        XCTAssertTrue(MacScreens.evenSize((1596, 1036)) == (1596, 1036))
        XCTAssertTrue(MacScreens.evenSize((1595, 1037)) == (1594, 1036))
        XCTAssertTrue(MacScreens.evenSize((0, 1)) == (2, 2))
    }

    func testTheReasonsOfScreenCaptureKit() {
        let refused = NSError(
            domain: SCStreamErrorDomain, code: SCStreamError.userDeclined.rawValue, userInfo: [NSLocalizedDescriptionKey: "no"]
        )
        XCTAssertEqual(LiveFeedError(capturing: refused), .notAllowed)
        XCTAssertEqual(LiveFeedError(capturing: SCStreamError(.userStopped)), .endedByUser)
        XCTAssertEqual(LiveFeedError(capturing: LiveFeedError.noSuchDisplay), .noSuchDisplay)
        let other = NSError(
            domain: SCStreamErrorDomain, code: -3821, userInfo: [NSLocalizedDescriptionKey: "The stream was stopped"]
        )
        XCTAssertEqual(
            LiveFeedError(capturing: other), .failed("The stream was stopped (\(SCStreamErrorDomain) -3821)")
        )
    }

    func testNewsOfTheDisplaysAreHeardUntilNobodyListens() async throws {
        let (displays, workspace) = (NotificationCenter(), NotificationCenter())
        let changes = MacScreens.changes(displays: displays, workspace: workspace)
        // Heard from the moment it is asked for, not only once somebody waits.
        displays.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.post(name: NSWorkspace.didHideApplicationNotification, object: nil)
        var reader = changes.makeAsyncIterator()
        let (first, second) = (await reader.next(), await reader.next())
        XCTAssertEqual([first, second], [.displays, .woke])

        let listening = Task { await changes.reduce(0) { count, _ in count + 1 } }
        listening.cancel()
        let count = await listening.value
        XCTAssertEqual(count, 0)
        displays.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }
}
