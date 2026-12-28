import WispCore
import XCTest
@testable import Wisp

/// A caption is left out while the open panel has the same words. So Wisp has to know what the panel shows, in its real arrangement.
@MainActor
final class CaptionPanelTests: ShortcutAppCase {
    private nonisolated static let reply = "It is open until nine.", news = "Hints first is on."

    /// With the last answer in it, on a 14 inch display.
    private func appWithItsPanel(_ reply: String = reply) throws -> (app: AppState, window: NSWindow) {
        let app = try app(drawings: Drawings(displays: { [TwoDisplays.laptop] }, pointer: { CGPoint(x: 700, y: 500) }))
        app.isPanelOpen = true
        (app.lastQuestion, app.lastReply, app.hasMemory) = ("When does it close?", reply, true)
        let window = panel(app)
        app.drawings.panelFrame = { [unowned window] in
            let size = window.frame.size
            return CGRect(x: 1150, y: TwoDisplays.laptop.visibleFrame.maxY - 6 - size.height, width: size.width, height: size.height)
        }
        return (app, window)
    }

    private func assertKnown(_ words: String, in app: AppState, _ window: NSWindow, _ isThere: Bool, _ what: String, line: UInt = #line) {
        XCTAssertEqual(texts(in: window).contains(words), isThere, "the panel, \(what)", line: line)
        XCTAssertEqual(app.speaker.captions.isInPanel(words), isThere, "what Wisp knows of it, \(what)", line: line)
    }

    func testMoreTakesThePlaceOfTheAnswerAndNotOfTheStatus() async throws {
        let (app, window) = try appWithItsPanel()
        for phase in [AppState.Phase.idle, .speaking] {
            app.phase = phase
            app.notice = Self.news
            app.isShowingMore = false
            assertKnown(Self.reply, in: app, window, true, "closed")
            assertKnown(Self.news, in: app, window, true, "closed")
            app.isShowingMore = true
            assertKnown(Self.reply, in: app, window, false, "More")
            assertKnown(Self.news, in: app, window, true, "More")
        }
        app.isPanelOpen = false
        XCTAssertFalse(app.speaker.captions.isInPanel(Self.reply))
        await app.shutdown()
    }

    /// The same line tells what it waits for, and at the end how it went.
    func testDuringATaskTheStatusIsWhatWispSays() async throws {
        let (app, window) = try appWithItsPanel()
        (app.phase, app.isActing, app.notice) = (.speaking, true, Self.news)
        assertKnown(Self.news, in: app, window, true, "acting")
        app.isActing = false
        app.notice = Self.news
        assertKnown(Self.news, in: app, window, true, "over")
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// As long as an answer can be and still count, with everything that stands around it.
    func testALongAnswerIsInSightOnALaptop() async throws {
        let words = String(repeating: "It is open until nine. ", count: 16).trimmingCharacters(in: .whitespaces)
        let (app, window) = try appWithItsPanel(words)
        assertKnown(words, in: app, window, true, "\(words.count) letters")
        XCTAssertLessThan(window.frame.height, 600)
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// Closing it, as a click elsewhere does, and opening More have to bring the words up while Wisp says them.
    func testWhatLeavesThePanelIsLookedAtAgain() async throws {
        let (app, _) = try appWithItsPanel()
        var looks = 0
        app.speaker.captions.isShowing = { looks += 1; return true }
        app.speaker.captions.add(Self.reply)
        app.speaker.captions.hears(at: 0, breath: BreathGroups.longest)
        looks = 0
        app.isShowingMore = true
        try await eventually("More was noticed") { looks > 0 }
        looks = 0
        app.isPanelOpen = false
        XCTAssertGreaterThan(looks, 0, "at once")
        await app.shutdown()
    }
}
