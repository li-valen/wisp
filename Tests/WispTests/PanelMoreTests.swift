import SwiftUI
import WispCore
import WispDoor
import WispVisuals
import XCTest
@testable import Wisp

/// The panel stays short: what changes with the situation is always in sight, and everything else is behind "More", once each.
@MainActor
final class PanelMoreTests: ShortcutAppCase {
    private static let settings = [
        "Change the shortcut", "Microphone", "Language", "Keep my questions", "Change the folder for pictures", "Show Wisp beside the pointer",
        "Open at login", "Connection", DoorSection.title, "What you can say", "Remembered", "Copy a report", MoreSection.wayBack(isShortcutOn: true),
    ]

    func testEverySwitchHasOneLineAndTheRestIsBehindMore() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        let short = texts(in: window)
        for name in Switch.allCases { XCTAssertEqual(short.filter { $0 == name.title }.count, name.place == .everyday ? 1 : 0, name.title) }
        XCTAssertTrue(short.contains("More settings"))
        XCTAssertTrue(short.contains("Closed"))
        for hidden in Self.settings { XCTAssertFalse(short.contains(hidden), hidden) }
        let height = window.frame.height

        app.isShowingMore = true
        let long = texts(in: window)
        for name in Switch.allCases { XCTAssertEqual(long.filter { $0 == name.title }.count, name.place == .everyday ? 0 : 1, name.title) }
        for shown in Self.settings { XCTAssertTrue(long.contains(shown), shown) }
        XCTAssertGreaterThan(window.frame.height, height + 60)

        app.isPanelOpen = false
        app.isPanelOpen = true
        XCTAssertFalse(app.isShowingMore, "It is short again the next time")
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// On a 14 inch display, with nothing unfolded. What is below the edge has to be looked for.
    func testAllOfItFitsOnALaptop() async throws {
        let app = try app()
        app.isPanelOpen = true
        app.isShowingMore = true
        XCTAssertLessThan(panel(app).frame.height, 852 - 63 - 20, "The natural voice, which is not in here, takes 63 points, and one more line has to have room")
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// The arrow is below the part that scrolls, on the line above Quit. A click on it needs a real panel.
    func testWhereItGoesOnAnArrowLeadsOn() async throws {
        let app = try app()
        app.isPanelOpen = true
        app.isShowingMore = true
        let window = window(PanelView(state: app, mostHeight: 560, onClose: {}, onSizeChange: { _ in }))
        func offset() throws -> CGFloat {
            func scroller(_ view: NSView) -> NSScrollView? { (view as? NSScrollView) ?? view.subviews.lazy.compactMap(scroller).first }
            return try XCTUnwrap(window.contentView.flatMap(scroller)).contentView.bounds.minY
        }
        XCTAssertEqual(try offset(), 0)
        press("Scroll down", in: window)
        try await eventually("it has scrolled") { try offset() > 100 }
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// It names sentences that nobody would guess, so they have to work.
    func testTheSentencesInThePanelAreUnderstood() {
        for sentence in SayingsSection.asked {
            let isKnown = ProofWords.request(in: sentence, isOpen: false) != nil || LaTeXWords.wish(in: sentence) != nil
                || PlayAgain.isAsked(in: sentence) || ShelfPhrase(sentence) != nil || PageWords.wantsPage(sentence)
                || PresenceWords.wish(in: sentence) != nil || CaptionWords.wish(in: sentence) != nil || MotionRequest(sentence) != nil || GuideWords.mayBeGuide(sentence)
            XCTAssertTrue(isKnown, sentence)
        }
        XCTAssertTrue(SayingsSection.asked.contains { CaptionWords.wish(in: $0) == false }, "Whoever finds them in the way looks there")
    }

    func testWhatIsFoldedOpensAndIsFoldedAgainTheNextTime() async throws {
        let app = try app()
        await app.connector.finishKeyCheck()
        app.isPanelOpen = true
        app.isShowingMore = true
        let window = panel(app)
        let behind: [(PanelRows.Fold, String)] = [
            (.connection, "API key is saved"), (.connection, "Permissions are on"), (.sayings, "“summarize this page”"), (.sayings, "“next tab”"), (.memory, MemorySection.example),
            (.door, DoorProblem.switchName),
        ]
        let folded = texts(in: window)
        for (_, text) in behind { XCTAssertFalse(folded.contains(text), text) }
        app.rows.unfolded = [.connection, .door, .sayings, .memory]
        let open = texts(in: window)
        for (_, text) in behind { XCTAssertTrue(open.contains(text), text) }
        app.isPanelOpen = false
        XCTAssertEqual(app.rows, PanelRows())
        await app.shutdown()
    }

    /// With the sound off, this is the only place to read what came of a copy.
    func testThePanelShowsWhatWispSaidByItself() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        app.notice = "Nothing was copied."
        XCTAssertTrue(texts(in: window).contains("Nothing was copied."))
        app.isPanelOpen = false
        XCTAssertNil(app.notice, "It is old news the next time")
        await app.shutdown()
    }

    /// The answer stands where the settings are.
    func testANewQuestionPutsTheSettingsAway() async throws {
        let app = try app()
        app.isPanelOpen = true
        app.isShowingMore = true
        app.ask("Where is Save?")
        XCTAssertFalse(app.isShowingMore)
        try await eventually("it was answered") { app.lastReply == "From the API." }
        app.phase = .speaking
        app.isShowingMore = true
        app.phase = .thinking
        XCTAssertTrue(app.isShowingMore, "It is the same answer, which looks once more")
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
        XCTAssertFalse(app.isShowingMore, "The panel is open already, and the user closed it")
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

    func testChangingTheShortcutKeepsTheSettingsOpen() async throws {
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
